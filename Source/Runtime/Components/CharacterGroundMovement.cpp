#include "EnginePCH.h"
#include "Components/CharacterMovementComponent.h"

#include "Collision/HitResult.h"
#include "Components/CapsuleComponent.h"
#include "Engine/World.h"
#include "Math/EngineMath.h"
#include "Physics/PhysScene.h"
#include "Gameplay/Actor/MechaBarrier.h"
#include "UObject/Casts.h"

#include <algorithm>
#include <cmath>

namespace
{
    constexpr float SweepInset = 0.005f;
    constexpr float MoveStopDistance = 0.003f;
    constexpr float GroundClearance = 0.015f;
    constexpr float StepHeightTolerance = 0.003f;

    FVector HorizontalPart(const FVector& Value)
    {
        return FVector(Value.X, Value.Y, 0.0f);
    }

    FVector AlongFloor(const FVector& HorizontalDelta, const FVector& Normal)
    {
        return FVector(
            HorizontalDelta.X,
            HorizontalDelta.Y,
            -(Normal.X * HorizontalDelta.X + Normal.Y * HorizontalDelta.Y)
            / Normal.Z);
    }

    FVector KeepAscentOutsideRamp(const FVector& Move, const FVector& Normal)
    {
        const FVector HorizontalNormal = HorizontalPart(Normal);
        const float HorizontalLengthSq = HorizontalNormal.SizeSquared();
        const float IntoSurface = Move.Dot(Normal);
        // Leave a small separating component so a tangent takeoff does not
        // remain glued to the ramp as gravity and air input are applied.
        const float Separation = std::max(0.0f, Move.Z * Normal.Z * 0.1f);
        if (IntoSurface >= Separation || HorizontalLengthSq <= SMALL_NUMBER)
            return Move;
        // Keep jump height unchanged. Slow only the uphill horizontal component
        // when it would otherwise carry the capsule back into its takeoff ramp.
        return Move - HorizontalNormal * ((IntoSurface - Separation) / HorizontalLengthSq);
    }

    float FloorHeightAt(const FHitResult& Floor, const FVector& XY)
    {
        const FVector Offset = XY - Floor.ImpactPoint;
        return Floor.ImpactPoint.Z
            - (Floor.ImpactNormal.X * Offset.X + Floor.ImpactNormal.Y * Offset.Y)
            / Floor.ImpactNormal.Z;
    }
}

float UCharacterMovementComponent::GetWalkableFloorAngle() const
{
    return std::isfinite(WalkableFloorAngle)
        ? std::clamp(WalkableFloorAngle, 0.0f, 89.0f)
        : 45.0f;
}

bool UCharacterMovementComponent::IsWalkable(const FHitResult& Hit) const
{
    const float MinNormalZ = std::cos(
        FMath::DegreesToRadians(GetWalkableFloorAngle()));

    return Hit.bBlockingHit && !Hit.bStartPenetrating
        && Hit.ImpactNormal.Z > SMALL_NUMBER
        && Hit.ImpactNormal.Z + KINDA_SMALL_NUMBER >= MinNormalZ;
}

bool UCharacterMovementComponent::UsesPhysXGroundMovement() const
{
    return bUsePhysXGroundMovement && CanUseCapsuleGeometry();
}

bool UCharacterMovementComponent::CanUseCapsuleGeometry() const
{
    if (!CanUseFloor())
        return false;

    const auto* Capsule = Cast<UCapsuleComponent>(UpdatedComponent);
    const UWorld* World = GetWorld();
    const FPhysScene* Physics = World ? World->GetPhysicsScene() : nullptr;

    return Capsule && Capsule->GetScaledCapsuleRadius() > SweepInset
        && Physics && Physics->GetPxScene();
}

float UCharacterMovementComponent::GetStepHeightWorld() const
{
    return std::isfinite(MaxStepHeight)
        ? std::max(0.0f, MaxStepHeight * CmToWorld)
        : 0.0f;
}

bool UCharacterMovementComponent::SweepGroundCapsule(
    const FVector& Start, const FVector& Delta, FHitResult& OutHit) const
{
    const auto* Capsule = Cast<UCapsuleComponent>(UpdatedComponent);
    bool Blocked=GetWorld()->GetPhysicsScene()->SweepCharacterCapsule(
        Start, Delta,
        Capsule->GetScaledCapsuleRadius() - SweepInset,
        Capsule->GetScaledCapsuleHalfHeight() - SweepInset,
        GetOwner(), OutHit, Capsule, true);
    FHitResult BarrierHit;
    if(AMechaBarrier::SweepEnemy(GetOwner(),Start,Start+Delta,BarrierHit)&&(!Blocked||BarrierHit.Time<OutHit.Time))
    {OutHit=BarrierHit;Blocked=true;}
    return Blocked;
}

bool UCharacterMovementComponent::ResolveGeometryPenetration(const FHitResult& InitialHit)
{
    if (!InitialHit.bStartPenetrating || !CanUseCapsuleGeometry())
        return false;

    // Solve shallow overlaps at seams before committing a position. Multiple
    // planes may overlap at a ramp edge; a single normal is not always enough.
    constexpr float MaxRecoveryDistance = 0.2f;
    constexpr int32 MaxRecoveryIterations = 6;
    const FVector Original = UpdatedComponent->GetWorldLocation();
    FVector Candidate = Original;
    FHitResult Hit = InitialHit;
    float TotalAdjustment = 0.0f;
    for (int32 Attempt = 0; Attempt < MaxRecoveryIterations; ++Attempt)
    {
        if (!std::isfinite(Hit.PenetrationDepth) || Hit.PenetrationDepth < 0.0f)
            return false;
        const FVector Normal = Hit.Normal.GetSafeNormal();
        if (!std::isfinite(Normal.X) || !std::isfinite(Normal.Y) || !std::isfinite(Normal.Z)
            || Normal.SizeSquared() <= SMALL_NUMBER)
            return false;
        const FVector Adjustment = ConstrainDirectionToPlane(
            Normal * (Hit.PenetrationDepth + MoveStopDistance));
        TotalAdjustment += Adjustment.Size();
        if (Adjustment.SizeSquared() <= SMALL_NUMBER || TotalAdjustment > MaxRecoveryDistance)
            return false;
        Candidate += Adjustment;

        FHitResult Check;
        const bool bBlocked = SweepGroundCapsule(Candidate, Normal * GroundClearance, Check);
        if (!bBlocked || !Check.bStartPenetrating)
        {
            // Only the resolved endpoint is committed; failed attempts leave
            // the character at its original position rather than teleporting it.
            return MoveUpdatedComponent(Candidate - Original,
                UpdatedComponent->GetWorldRotation(), false, nullptr);
        }
        Hit = Check;
    }
    return false;
}

bool UCharacterMovementComponent::FindGeometryFloor(
    const FVector& Center, float Distance, FHitResult& OutFloor) const
{
    return SweepGroundCapsule(
        Center, FVector(0.0f, 0.0f, -Distance), OutFloor)
        && IsWalkable(OutFloor);
}

std::optional<FVector> UCharacterMovementComponent::ProbeCapsuleWall(
    const FVector& Direction, float Distance) const
{
    if (!CanUseCapsuleGeometry() || !std::isfinite(Distance) || Distance <= 0.0f)
        return std::nullopt;
    const FVector Horizontal = FVector(Direction.X, Direction.Y, 0.0f).GetSafeNormal();
    if (Horizontal.SizeSquared() <= SMALL_NUMBER) return std::nullopt;
    FHitResult Hit;
    // Start slightly outside the contact surface so numerical touching is not
    // mistaken for penetration. Keep the same capsule and collision filter as movement.
    constexpr float ContactBackoff = 0.02f;
    const FVector Start = UpdatedComponent->GetWorldLocation() - Horizontal * ContactBackoff;
    if (!SweepGroundCapsule(Start, Horizontal * (Distance + ContactBackoff), Hit))
        return std::nullopt;
    return GetWallRunSurfaceNormal(Hit);
}

std::optional<FVector> UCharacterMovementComponent::ProbeMovementObstacle(
    const FVector& Direction, float Distance) const
{
    if (!CanUseCapsuleGeometry() || !std::isfinite(Distance) || Distance <= 0.0f)
        return std::nullopt;
    const FVector Horizontal = HorizontalPart(Direction).GetSafeNormal();
    if (Horizontal.SizeSquared() <= SMALL_NUMBER) return std::nullopt;

    const auto* Capsule = Cast<UCapsuleComponent>(UpdatedComponent);
    const float Radius = Capsule->GetScaledCapsuleRadius() - SweepInset;
    const float HalfHeight = Capsule->GetScaledCapsuleHalfHeight() - SweepInset;
    // Lift only the bottom of the probe so an otherwise valid step is not a wall.
    const float Lift = std::min(GetStepHeightWorld() + GroundClearance,
        std::max(0.0f, 2.0f * (HalfHeight - Radius)));
    const FVector Start = UpdatedComponent->GetWorldLocation() + FVector(0, 0, Lift * 0.5f);
    FHitResult Hit;
    bool bBlocked = GetWorld()->GetPhysicsScene()->SweepCharacterCapsule(
        Start, Horizontal * Distance, Radius, HalfHeight - Lift * 0.5f,
        GetOwner(), Hit, Capsule, true);
    FHitResult BarrierHit;
    if (AMechaBarrier::SweepEnemy(GetOwner(), Start, Start + Horizontal * Distance, BarrierHit)
        && (!bBlocked || BarrierHit.Time < Hit.Time))
    {
        Hit = BarrierHit;
        bBlocked = true;
    }
    if (!bBlocked || IsWalkable(Hit)) return std::nullopt;
    // Combat decides when to stop approaching the player. Reserving avoidance
    // clearance around the attack target would keep short-range enemies out of reach.
    const AActor* Obstacle = Hit.HitComponent ? Hit.HitComponent->GetOwner() : nullptr;
    if (Obstacle && Obstacle->HasTag("Player")) return std::nullopt;
    const FVector Normal = HorizontalPart(Hit.bStartPenetrating ? Hit.Normal : Hit.ImpactNormal).GetSafeNormal();
    return Normal.SizeSquared() > SMALL_NUMBER ? std::optional<FVector>{Normal} : std::nullopt;
}

bool UCharacterMovementComponent::MoveWithGeometrySweep(
    const FVector& Delta, const FRotator& Rotation, FHitResult& OutHit)
{
    const float Length = Delta.Size();
    if (Length <= SMALL_NUMBER)
    {
        OutHit = FHitResult(1.0f);
        return true;
    }

    FVector Start = UpdatedComponent->GetWorldLocation();
    bool bBlocked = SweepGroundCapsule(Start, Delta, OutHit);
    if (bBlocked && OutHit.bStartPenetrating && ResolveGeometryPenetration(OutHit))
    {
        Start = UpdatedComponent->GetWorldLocation();
        bBlocked = SweepGroundCapsule(Start, Delta, OutHit);
    }
    if (!bBlocked)
    {
        MoveUpdatedComponent(Delta, Rotation, false, nullptr);
        return true;
    }

    if (!OutHit.bStartPenetrating)
    {
        const float AllowedDistance =
            std::max(0.0f, OutHit.Distance - MoveStopDistance);

        if (AllowedDistance > SMALL_NUMBER)
        {
            MoveUpdatedComponent(
                Delta * (AllowedDistance / Length), Rotation, false, nullptr);
        }
    }

    RecordAirWallHit(OutHit, Delta);
    return false;
}

bool UCharacterMovementComponent::TryGeometryStepUp(
    const FVector& RemainingHorizontal,
    const FHitResult& OldFloor,
    const FRotator& Rotation)
{
    const float StepHeight = GetStepHeightWorld();
    if (StepHeight <= SMALL_NUMBER
        || RemainingHorizontal.SizeSquared() <= SMALL_NUMBER)
    {
        return false;
    }

    const FVector Start = UpdatedComponent->GetWorldLocation();
    const FVector Up(0.0f, 0.0f, StepHeight + GroundClearance);
    FHitResult Hit;

    // 1. 위쪽 공간 확인
    if (SweepGroundCapsule(Start, Up, Hit))
        return false;

    // 2. 높인 위치에서 남은 수평 이동 확인
    const FVector Raised = Start + Up;
    if (SweepGroundCapsule(Raised, RemainingHorizontal, Hit))
        return false;

    // 3. 앞으로 이동한 위치에서 내려설 바닥 확인
    const FVector Forward = Raised + RemainingHorizontal;
    FHitResult LandingFloor;
    if (!FindGeometryFloor(
        Forward, Up.Z + GroundClearance + StepHeightTolerance, LandingFloor))
    {
        return false;
    }

    const float Rise =
        FloorHeightAt(LandingFloor, Forward) - FloorHeightAt(OldFloor, Start);
    // A zero-height seam is also a valid crossing, not an invalid stair.
    if (Rise < -GroundClearance || Rise > StepHeight + StepHeightTolerance)
        return false;

    const float Down = std::max(0.0f, LandingFloor.Distance - GroundClearance);
    const FVector Destination = Forward - FVector(0.0f, 0.0f, Down);

    // 위·앞·아래 검사가 끝난 뒤 최종 위치만 반영
    return MoveUpdatedComponent(
        Destination - Start, Rotation, false, nullptr);
}

void UCharacterMovementComponent::MoveAlongGeometryFloor(
    const FVector& HorizontalDelta, const FRotator& Rotation)
{
    if (HorizontalDelta.SizeSquared() <= SMALL_NUMBER)
        return;

    FVector Start = UpdatedComponent->GetWorldLocation();
    FHitResult Floor;
    bool bHasFloor = FindGeometryFloor(
        Start, GetStepHeightWorld() + GroundClearance * 2.0f, Floor);
    if (!bHasFloor && Floor.bStartPenetrating && ResolveGeometryPenetration(Floor))
    {
        Start = UpdatedComponent->GetWorldLocation();
        bHasFloor = FindGeometryFloor(Start, GetStepHeightWorld() + GroundClearance * 2.0f, Floor);
    }

    bool bHasMovementFloor = bHasFloor;
    FVector MovementFloorNormal = bHasFloor ? Floor.ImpactNormal : FVector(0.0f, 0.0f, 1.0f);

    const FVector Delta = bHasFloor
        ? AlongFloor(HorizontalDelta, Floor.ImpactNormal)
        : HorizontalDelta;

    FHitResult Hit;
    if (MoveWithGeometrySweep(Delta, Rotation, Hit))
        return;

    if (Hit.bStartPenetrating)
        return;

    FVector Remaining = HorizontalDelta * (1.0f - Hit.Time);

    // Recompute against each new walkable plane, including ramp -> flat.
    // Keep this plane for the final slide instead of reusing the old ramp.
    for (int32 Attempt = 0; Attempt < 3 && IsWalkable(Hit)
        && Remaining.SizeSquared() > SMALL_NUMBER; ++Attempt)
    {
        MovementFloorNormal = Hit.ImpactNormal;
        bHasMovementFloor = true;
        const FVector RampDelta = AlongFloor(Remaining, MovementFloorNormal);
        if (MoveWithGeometrySweep(RampDelta, Rotation, Hit))
            return;

        if (Hit.bStartPenetrating)
            return;

        Remaining *= 1.0f - Hit.Time;
    }

    if (bHasFloor && TryGeometryStepUp(Remaining, Floor, Rotation))
        return;

    // 벽의 수평 노멀만 사용해, 미끄러지면서 가파른 면 위로 올라가는 것을 방지
    const FVector WallNormal = HorizontalPart(Hit.Normal).GetSafeNormal();
    const float InwardSpeed = Velocity.Dot(WallNormal);
    if (InwardSpeed < 0.0f)
        Velocity -= WallNormal * InwardSpeed;

    const float InwardDelta = Remaining.Dot(WallNormal);
    if (InwardDelta < 0.0f)
        Remaining -= WallNormal * InwardDelta;

    const FVector SlideDelta = bHasMovementFloor
        ? AlongFloor(Remaining, MovementFloorNormal)
        : Remaining;

    FHitResult SlideHit;
    MoveWithGeometrySweep(SlideDelta, Rotation, SlideHit);
}

void UCharacterMovementComponent::MaintainGeometryFloor()
{
    FVector Center = UpdatedComponent->GetWorldLocation();
    FHitResult Floor;

    bool bHasFloor = FindGeometryFloor(Center, GetStepHeightWorld() + GroundClearance * 2.0f, Floor);
    if (!bHasFloor && Floor.bStartPenetrating && ResolveGeometryPenetration(Floor))
    {
        Center = UpdatedComponent->GetWorldLocation();
        bHasFloor = FindGeometryFloor(Center, GetStepHeightWorld() + GroundClearance * 2.0f, Floor);
    }
    if (!bHasFloor)
    {
        if (GravityScale > 0.0f)
        {
            Velocity.Z = 0.0f;
            SetMovementMode(ECharacterMovementMode::Falling);
        }
        return;
    }

    const float Correction = GroundClearance - Floor.Distance;
    if (std::abs(Correction) > KINDA_SMALL_NUMBER)
    {
        FHitResult CorrectionHit;
        MoveWithGeometrySweep(
            FVector(0.0f, 0.0f, Correction),
            UpdatedComponent->GetWorldRotation(), CorrectionHit);
    }
}

void UCharacterMovementComponent::MoveInAirWithGeometry(
    const FVector& Delta, const FRotator& Rotation)
{
    FVector Remaining = Delta;
    // A takeoff ramp can be followed immediately by a second floor plane.
    // Consume the remaining movement after each collision, not just the first.
    constexpr int32 MaxAirMoveIterations = 4;
    for (int32 Attempt = 0; Attempt < MaxAirMoveIterations
        && Remaining.SizeSquared() > SMALL_NUMBER; ++Attempt)
    {
        FHitResult Hit;
        if (MoveWithGeometrySweep(Remaining, Rotation, Hit))
            return;
        // MoveWithGeometrySweep already attempts bounded MTD recovery.
        if (Hit.bStartPenetrating)
            return;

        if (Remaining.Z < 0.0f && Hit.Normal.Z > SMALL_NUMBER && IsWalkable(Hit))
        {
            ProcessLanded(Hit);
            return;
        }

        const FVector Normal = Hit.Normal.GetSafeNormal();
        if (Normal.SizeSquared() <= SMALL_NUMBER)
            return;
        const float RemainingTime = std::clamp(1.0f - Hit.Time, 0.0f, 1.0f);
        if (Remaining.Z > 0.0f && Velocity.Z > 0.0f && IsWalkable(Hit))
        {
            Velocity = KeepAscentOutsideRamp(Velocity, Normal);
            Remaining = KeepAscentOutsideRamp(Remaining * RemainingTime, Normal);
        }
        else
        {
            // Walls and ceilings still block their normal velocity component.
            const float InwardSpeed = Velocity.Dot(Normal);
            if (InwardSpeed < 0.0f)
                Velocity -= Normal * InwardSpeed;
            Remaining = ComputeSlideVector(Remaining, RemainingTime, Normal, Hit);
            if (Delta.Z <= 0.0f)
                Remaining.Z = std::min(0.0f, Remaining.Z);
        }
    }
}
