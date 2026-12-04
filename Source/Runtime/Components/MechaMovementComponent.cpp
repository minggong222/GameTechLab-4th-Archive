#include "EnginePCH.h"
#include "MechaMovementComponent.h"
#include "Gameplay/Actor/MechaCharacter.h"
#include "Collision/HitResult.h"
#include "Components/CapsuleComponent.h"
#include "Components/PrimitiveComponent.h"
#include "Engine/World.h"
#include "Physics/PhysScene.h"
#include <algorithm>
#include <cmath>

UMechaMovementComponent::UMechaMovementComponent()
{
    bOrientRotationToMovement = false;
    bUsePhysXGroundMovement = true;
    MaxAcceleration = 4800.0f;
    BrakingDecelerationWalking = 6000.0f;
    GroundFriction = 0.0f; // Preserve momentum when reversing; no instantaneous direction snap.
    AirControl = 0.2f;
}
void UMechaMovementComponent::SetMoveIntent(const FVector& Direction)
{
    if (!std::isfinite(Direction.X) || !std::isfinite(Direction.Y)) return;
    MoveIntent = FVector(Direction.X, Direction.Y, 0.0f).GetClampedToMaxSize(1.0f);
}
void UMechaMovementComponent::SetFacingIntent(float Yaw)
{
    if (std::isfinite(Yaw)) FacingYaw = Yaw;
}
float UMechaMovementComponent::GetPlanarSpeed() const
{
    return FVector(Velocity.X, Velocity.Y, 0.0f).Size();
}
void UMechaMovementComponent::UpdateFacingRotation(float DeltaTime)
{
    if (!UpdatedComponent) return;
    FRotator Rotation = UpdatedComponent->GetWorldRotation();
    const float Difference = std::remainder(FacingYaw - Rotation.Yaw, 360.0f);
    if (MoveIntent.SizeSquared() < 0.001f && std::abs(Difference) <= FacingDeadZone) return;
    Rotation.Yaw += std::clamp(Difference, -FacingRate * DeltaTime, FacingRate * DeltaTime);
    Rotation.Pitch = Rotation.Roll = 0.0f;
    FHitResult Hit;
    MoveUpdatedComponent(FVector::ZeroVector, Rotation, false, &Hit);
}
void UMechaMovementComponent::TickComponent(float DeltaTime)
{
    if (!std::isfinite(DeltaTime) || DeltaTime <= 0.0f) return;
    DiagnosticCooldown = std::max(0.0f, DiagnosticCooldown - DeltaTime);
    const FVector FrameStart = UpdatedComponent ? UpdatedComponent->GetWorldLocation() : FVector::ZeroVector;
    MoveIntent = FVector::ZeroVector; // Missing/broken scripts cannot leave a stale movement command.
    if (auto* Mecha = Cast<AMechaCharacter>(GetOwner())) Mecha->UpdateMoveIntent(DeltaTime);
    const FVector Before = Velocity;
    const float InputSize = MoveIntent.Size();
    MaxWalkSpeed = CruiseSpeed * InputSize; // Limit speed by movement intent magnitude.
    const int Steps = std::max(1, static_cast<int>(std::ceil(DeltaTime / (1.0f / 120.0f))));
    const float Step = DeltaTime / Steps;
    for (int Index = 0; Index < Steps; ++Index)
    {
        AddInputVector(MoveIntent);
        UpdateFacingRotation(Step);
        Super::TickComponent(Step);
    }
    if (UpdatedComponent && MoveIntent.SizeSquared() > 0.001f && DiagnosticCooldown <= 0.0f)
    {
        const FVector ActualMove = UpdatedComponent->GetWorldLocation() - FrameStart;
        if (ActualMove.X * ActualMove.X + ActualMove.Y * ActualMove.Y < 0.000001f)
        {
            DiagnosticCooldown = 0.5f;
            KRS_LOG(Warning, "[MechaMoveDiag] FrameStalled actor={} mode={} input=({:.3f},{:.3f}) velocity=({:.3f},{:.3f},{:.3f}) actualDelta=({:.6f},{:.6f},{:.6f})",
                GetOwner()->GetName(), static_cast<int>(GetMovementMode()), MoveIntent.X, MoveIntent.Y,
                Velocity.X, Velocity.Y, Velocity.Z, ActualMove.X, ActualMove.Y, ActualMove.Z);
        }
    }
    PlanarAcceleration = (Velocity - Before) / DeltaTime;
    PlanarAcceleration.Z = 0.0f;
}

// A wide capsule can hit a step edge before its center is above the tread.
// Retain support only while a walkable tread remains inside its forward footprint.
bool UMechaMovementComponent::FindGeometryFloor(const FVector& Center, float Distance, FHitResult& OutFloor) const
{
    auto* Capsule = Cast<UCapsuleComponent>(UpdatedComponent);
    if (!Capsule) return Super::FindGeometryFloor(Center, Distance, OutFloor);
    const float Half = Capsule->GetScaledCapsuleHalfHeight();
    if (bStepSupport)
    {
        const FVector Probe = Center + StepDirection * (Capsule->GetScaledCapsuleRadius() * 0.95f);
        FHitResult Tread;
        const FRay Ray(FVector(Probe.X, Probe.Y, StepTop + 0.05f), FVector(0,0,-1));
        if (MoveIntent.Dot(StepDirection) >= 0.0f &&
            GetWorld()->RaycastSingle(Ray, Tread, 0.1f, ECollisionChannel::WorldStatic, FCollisionQueryParams(GetOwner())) &&
            IsWalkable(Tread) && Tread.ImpactNormal.Z > 0.99f && std::abs(Tread.ImpactPoint.Z - StepTop) < 0.02f)
        {
            OutFloor = Tread;
            OutFloor.Distance = std::max(0.0f, Center.Z - Half - StepTop + 0.005f);
            return true;
        }
        bStepSupport = false;
    }
    if (Super::FindGeometryFloor(Center, Distance, OutFloor)) return true;
    // The nearest swept contact can be a vertical step face. Check the ground under the center too.
    FHitResult Ground;
    const FRay Ray(Center, FVector(0,0,-1));
    if (GetWorld()->RaycastSingle(Ray, Ground, Half + Distance, ECollisionChannel::WorldStatic, FCollisionQueryParams(GetOwner())) && IsWalkable(Ground))
    {
        OutFloor = Ground;
        // Plane contact height of an upright capsule: cylindrical half length + radius / normal.Z.
        // A center ray minus HalfHeight is only valid on a horizontal surface.
        const float Radius = Capsule->GetScaledCapsuleRadius();
        const float ContactHeight = Half - Radius + (Radius - 0.005f) / Ground.ImpactNormal.Z;
        OutFloor.Distance = std::max(0.0f, Ground.Distance - ContactHeight);
        return true;
    }
    return false;
}
bool UMechaMovementComponent::TryGeometryStepUp(const FVector& Remaining, const FHitResult& OldFloor, const FRotator& Rotation)
{
    if (Super::TryGeometryStepUp(Remaining, OldFloor, Rotation)) return true;
    const auto* Capsule = Cast<UCapsuleComponent>(UpdatedComponent);
    if (!Capsule || Remaining.SizeSquared() <= SMALL_NUMBER) return false;
    const FVector Start = UpdatedComponent->GetWorldLocation();
    const FVector Direction = Remaining.GetSafeNormal();
    const float Half = Capsule->GetScaledCapsuleHalfHeight();
    const float StepHeight = GetStepHeightWorld();
    const FVector Toe = Start + Direction * (Capsule->GetScaledCapsuleRadius() * 0.95f);
    FHitResult Top;
    const FRay Ray(FVector(Toe.X, Toe.Y, Start.Z - Half + StepHeight + 0.03f), FVector(0,0,-1));
    if (!GetWorld()->RaycastSingle(Ray, Top, StepHeight + 0.06f, ECollisionChannel::WorldStatic, FCollisionQueryParams(GetOwner())) || !IsWalkable(Top)) return false;
    // Toe support assumes a horizontal tread; slopes use the geometry sweep path.
    if (Top.ImpactNormal.Z < 0.99f) return false;
    const float Rise = Top.ImpactPoint.Z - OldFloor.ImpactPoint.Z;
    if (Rise < 0.01f || Rise > StepHeight + 0.003f) return false;
    const FVector Up(0,0,Top.ImpactPoint.Z + Half + 0.01f - Start.Z);
    FHitResult Hit;
    if (Up.Z <= 0.0f || SweepGroundCapsule(Start, Up, Hit) || SweepGroundCapsule(Start + Up, Remaining, Hit)) return false;
    if (!MoveUpdatedComponent(Up + Remaining, Rotation, false, nullptr)) return false;
    StepTop = Top.ImpactPoint.Z;
    StepDirection = Direction;
    bStepSupport = true;
    return true;
}

bool UMechaMovementComponent::SweepGroundCapsule(const FVector& Start, const FVector& Delta, FHitResult& OutHit) const
{
    const auto* Capsule = Cast<UCapsuleComponent>(UpdatedComponent);
    return Capsule && GetWorld()->GetPhysicsScene()->SweepCharacterCapsule(Start, Delta,
        Capsule->GetScaledCapsuleRadius() - 0.005f, Capsule->GetScaledCapsuleHalfHeight() - 0.005f,
        GetOwner(), OutHit, true);
}
bool UMechaMovementComponent::MoveWithGeometrySweep(
    const FVector& Delta, const FRotator& Rotation, FHitResult& OutHit)
{
    const float Length = Delta.Size();
    if (Length <= SMALL_NUMBER)
    {
        OutHit = FHitResult(1.0f);
        return true;
    }

    // TEMP: observe collision decisions without changing the solver's behavior.
    const FVector DiagnosticStart = UpdatedComponent->GetWorldLocation();
    const bool bCaptureTrace = DiagnosticCooldown <= 0.0f;
    FString RecoveryTrace;
    int DiagnosticAttempts = 0;
    auto LogDiagnostic = [&](const char* Reason)
    {
        if (DiagnosticCooldown > 0.0f) return;
        DiagnosticCooldown = 0.5f;
        const FVector End = UpdatedComponent->GetWorldLocation();
        AActor* HitActor = OutHit.HitComponent ? OutHit.HitComponent->GetOwner() : nullptr;
        KRS_LOG(Warning, "[MechaMoveDiag] reason={} actor={} mode={} hitActor={} hitComponent={} blocking={} initialOverlap={} depth={:.8f} time={:.8f} distance={:.8f} attempts={}",
            Reason, GetOwner()->GetName(), static_cast<int>(GetMovementMode()),
            HitActor ? HitActor->GetName() : FString("none"),
            OutHit.HitComponent ? OutHit.HitComponent->GetName() : FString("none"),
            OutHit.bBlockingHit, OutHit.bStartPenetrating, OutHit.PenetrationDepth, OutHit.Time, OutHit.Distance, DiagnosticAttempts);
        KRS_LOG(Warning, "[MechaMoveDiag] input=({:.3f},{:.3f}) requested=({:.6f},{:.6f},{:.6f}) normal=({:.5f},{:.5f},{:.5f}) impactNormal=({:.5f},{:.5f},{:.5f}) start=({:.5f},{:.5f},{:.5f}) end=({:.5f},{:.5f},{:.5f}) velocity=({:.4f},{:.4f},{:.4f}) stepSupport={}",
            MoveIntent.X, MoveIntent.Y, Delta.X, Delta.Y, Delta.Z,
            OutHit.Normal.X, OutHit.Normal.Y, OutHit.Normal.Z,
            OutHit.ImpactNormal.X, OutHit.ImpactNormal.Y, OutHit.ImpactNormal.Z,
            DiagnosticStart.X, DiagnosticStart.Y, DiagnosticStart.Z, End.X, End.Y, End.Z,
            Velocity.X, Velocity.Y, Velocity.Z, bStepSupport);
        if (!RecoveryTrace.empty()) KRS_LOG(Warning, "[MechaMoveDiag] recoveryTrace={}", RecoveryTrace);
    };

    // Resolve initial capsule overlap using PhysX MTD, then retry the intended motion.
    // Several iterations allow separation from intersecting floor/wall planes.
    bool bBlocked = false;
    for (int Attempt = 0; Attempt < 8; ++Attempt)
    {
        DiagnosticAttempts = Attempt + 1;
        bBlocked = SweepGroundCapsule(UpdatedComponent->GetWorldLocation(), Delta, OutHit);
        if (bCaptureTrace && bBlocked && OutHit.bStartPenetrating)
        {
            const FVector P = UpdatedComponent->GetWorldLocation();
            RecoveryTrace += std::format(" #{} pos=({:.5f},{:.5f},{:.5f}) depth={:.8f} n=({:.5f},{:.5f},{:.5f});",
                Attempt, P.X, P.Y, P.Z, OutHit.PenetrationDepth, OutHit.Normal.X, OutHit.Normal.Y, OutHit.Normal.Z);
        }
        if (!bBlocked)
        {
            MoveUpdatedComponent(Delta, Rotation, false, nullptr);
            if (DiagnosticAttempts > 1) LogDiagnostic("RecoveredAndMoved");
            return true;
        }
        if (!OutHit.bStartPenetrating) break;
        if (!std::isfinite(OutHit.PenetrationDepth) || OutHit.PenetrationDepth < 0.0f ||
            OutHit.Normal.SizeSquared() <= SMALL_NUMBER)
        {
            LogDiagnostic("InitialOverlapWithoutUsableMTD");
            return false;
        }
        const FVector Separation = OutHit.Normal * (OutHit.PenetrationDepth + 0.003f);
        MoveUpdatedComponent(Separation, Rotation, false, nullptr);
    }

    if (!OutHit.bStartPenetrating)
    {
        const float AllowedDistance =
            std::max(0.0f, OutHit.Distance - 0.003f);

        if (AllowedDistance > SMALL_NUMBER)
        {
            MoveUpdatedComponent(
                Delta * (AllowedDistance / Length), Rotation, false, nullptr);
        }
    }

    LogDiagnostic(OutHit.bStartPenetrating ? "RecoveryIterationLimit" : "SweepBlocked");
    return false;
}
