#include "EnginePCH.h"
#include "MechaMovementComponent.h"
#include "MechaEnergyComponent.h"
#include "MechaCombatComponent.h"
#include "MechaDamageReceiverComponent.h"
#include "GameFramework/PlayerController.h"
#include "GameFramework/GameMode.h"
#include "GameFramework/Actor/StaticMeshActor.h"
#include "Gameplay/Actor/MechaCharacter.h"
#include "Gameplay/Actor/MechaTrainingDummy.h"
#include "Collision/HitResult.h"
#include "Components/CapsuleComponent.h"
#include "Components/PrimitiveComponent.h"
#include "Engine/World.h"
#include "Engine/Level.h"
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

void UMechaMovementComponent::BeginPlay()
{
    Super::BeginPlay();
    ArenaCeilingBounds.reset();
    ArenaCameraBounds.reset();
    const UWorld* World = GetWorld();
    const ULevel* Level = World ? World->GetPersistentLevel() : nullptr;
    if (!Level) return;

    for (AActor* Actor : Level->GetActors())
    {
        if (!Actor) continue;
        const auto* Box = Cast<AStaticMeshActor>(Actor);
        if (!Box || !Box->GetStaticMeshComponent()) continue;
        if (!ArenaCeilingBounds && Actor->HasTag("BossArenaCeiling")) ArenaCeilingBounds = Box->GetStaticMeshComponent()->CalcBounds();
        if (!ArenaCameraBounds && Actor->HasTag("BossArenaCameraBounds")) ArenaCameraBounds = Box->GetStaticMeshComponent()->CalcBounds();
    }
}

std::optional<float> UMechaMovementComponent::GetArenaCeilingHeight(const FVector& Position) const
{
    if (!ArenaCeilingBounds) return std::nullopt;
    const FBox& Bounds = *ArenaCeilingBounds;
    if (Position.X < Bounds.Min.X || Position.X > Bounds.Max.X ||
        Position.Y < Bounds.Min.Y || Position.Y > Bounds.Max.Y) return std::nullopt;
    return Bounds.Min.Z;
}

std::optional<FBox> UMechaMovementComponent::GetArenaCameraBounds(const FVector& Position) const
{
    if (!ArenaCameraBounds) return std::nullopt;
    const FBox& Bounds = *ArenaCameraBounds;
    if (Position.X < Bounds.Min.X || Position.X > Bounds.Max.X ||
        Position.Y < Bounds.Min.Y || Position.Y > Bounds.Max.Y) return std::nullopt;
    return Bounds;
}

void UMechaMovementComponent::EnforceArenaCeiling()
{
    const auto* Capsule = Cast<UCapsuleComponent>(UpdatedComponent);
    if (!Capsule) return;
    FVector Position = Capsule->GetWorldLocation();
    const auto Ceiling = GetArenaCeilingHeight(Position);
    if (!Ceiling) return;

    const float HeightLimit = *Ceiling - Capsule->GetScaledCapsuleHalfHeight() - 0.05f;
    if (Position.Z <= HeightLimit) return;
    Position.Z = HeightLimit;
    Velocity.Z = std::min(0.0f, Velocity.Z);
    UpdatedComponent->SetWorldLocation(Position, false);
    UpdateComponentVelocity();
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
    const float TargetYaw=bAssaultBoosting?FMath::RadiansToDegrees(std::atan2(AssaultDirection.Y,AssaultDirection.X)):FacingYaw;
    const float Difference = std::remainder(TargetYaw - Rotation.Yaw, 360.0f);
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
    bAscendHeld=false;
    bAssaultDescentHeld=false;
    MoveIntent = FVector::ZeroVector; // Missing/broken scripts cannot leave a stale movement command.
    if (auto* Mecha = Cast<AMechaCharacter>(GetOwner()))
    {
        Mecha->UpdateMoveIntent(DeltaTime);
        const auto* Controller = Mecha->GetController();
        if (Mecha->IsMechaDestroyed() ||
            (Controller && Controller->GetPawn() == Mecha && Controller->IsSequenceGameplayLocked()))
        {
            StopMovementImmediately();
            bAscending = false;
            return;
        }
    }
    const FVector Before = Velocity;
    const float InputSize = MoveIntent.Size();
    MaxWalkSpeed = CruiseSpeed * InputSize; // Limit speed by movement intent magnitude.
    const int Steps = std::max(1, static_cast<int>(std::ceil(DeltaTime / (1.0f / 120.0f))));
    const float Step = DeltaTime / Steps;
    for (int Index = 0; Index < Steps; ++Index)
    {
        QuickBoostCooldown=std::max(0.0f,QuickBoostCooldown-Step);
        MessageTime=std::max(0.0f,MessageTime-Step);
        ContactTime=std::max(0.0f,ContactTime-Step);
        auto* DashOwner=Cast<AMechaCharacter>(GetOwner());
        if(DashOwner&&DashOwner->GetMechaCombat()->IsDashSkill())
        {
            DashOwner->GetMechaCombat()->AdvanceDash(Step);
            EnforceArenaCeiling();
            if (auto* E = Energy()) E->UpdateEnergy(Step, IsMovingOnGround());
            continue;
        }
        UpdateFacingRotation(Step);
        auto* Mecha=Cast<AMechaCharacter>(GetOwner());
        if (!PawnOwner || !PawnOwner->GetController() || (Mecha && Mecha->IsDebugControlsOpen()) ||
            (GetWorld()->GetGameMode() && !GetWorld()->GetGameMode()->AllowsPlayerControllerInput()))
        {
            if (bAssaultBoosting) StopAssaultBoost("조작 중단");
            FinishQuickBoost();bAttackGliding=false;bAscendHeld=false;
        }
        bAscending=false;
        if (bQuickBoosting) UpdateQuickBoost(Step);
        else if (bAssaultBoosting) UpdateAssault(Step);
        else if (bAttackGliding) UpdateAttackGlide(Step);
        else if (bBraking) UpdateBraking(Step);
        else UpdateFlight(Step);
        EnforceArenaCeiling();
        if (auto* E=Energy()) E->UpdateEnergy(Step,IsMovingOnGround());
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
    FHitResult Floor;
    bDebugFloor=Super::FindGeometryFloor(UpdatedComponent->GetWorldLocation(),GetStepHeightWorld()+0.03f,Floor);
    if (bDebugFloor) DebugFloorAngle=FMath::RadiansToDegrees(std::acos(std::clamp(Floor.ImpactNormal.Z,-1.0f,1.0f)));
    const FString Label=GetDriveLabel();
    if (Label!=PreviousDriveLabel)
    {
        const FString Event=PreviousDriveLabel+" → "+Label;
        History.Add(Event);if (History.Num()>8) History.RemoveAt(0);PreviousDriveLabel=Label;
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
            GetWorld()->RaycastSingle(Ray, Tread, 0.1f, ECollisionChannel::WorldStatic, bDashMoving?DashQuery:FCollisionQueryParams(GetOwner())) &&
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
    if (GetWorld()->RaycastSingle(Ray, Ground, Half + Distance, ECollisionChannel::WorldStatic, bDashMoving?DashQuery:FCollisionQueryParams(GetOwner())) && IsWalkable(Ground))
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
        GetOwner(), OutHit, Capsule, true,bDashMoving?&DashQuery:nullptr);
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
        LastContactNormal=OutHit.Normal;LastContactPoint=OutHit.ImpactPoint;ContactTime=0.5f;
        if (bAssaultBoosting && !OutHit.bStartPenetrating && AssaultDirection.Dot(OutHit.Normal)<-0.65f && !IsWalkable(OutHit)) bAssaultBlocked=true;
        if (!OutHit.bStartPenetrating) break;
        if (!std::isfinite(OutHit.PenetrationDepth) || OutHit.PenetrationDepth < 0.0f ||
            OutHit.Normal.SizeSquared() <= SMALL_NUMBER)
        {
            LogDiagnostic("InitialOverlapWithoutUsableMTD");
            return false;
        }
        ++RecoveryCount;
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

bool UMechaMovementComponent::ApplyQuickBoostTuning(float Multiplier, float Duration, float Cooldown)
{
    if (!std::isfinite(Multiplier) || !std::isfinite(Duration) || !std::isfinite(Cooldown) ||
        Multiplier < 1 || Multiplier > 4 || Duration < 0.05f || Duration > 1 || Cooldown < Duration || Cooldown > 10) return false;
    if (bQuickBoosting) return false;
    QuickBoostMultiplier=Multiplier; QuickBoostDuration=Duration; QuickBoostInterval=Cooldown; return true;
}
bool UMechaMovementComponent::TryQuickBoost(const FVector& Direction)
{
    if (!PawnOwner || !UpdatedComponent) return Reject("이동 준비 중");
    if (bQuickBoosting) return Reject("퀵부스트 실행 중");
    if (QuickBoostCooldown>0.00001f) return Reject("퀵부스트 재사용 대기 중");
    if (!std::isfinite(Direction.X) || !std::isfinite(Direction.Y) || !std::isfinite(Direction.Z)) return false;
    FHitResult Floor;
    if (IsMovingOnGround() && !FindGeometryFloor(UpdatedComponent->GetWorldLocation(),GetStepHeightWorld()+0.03f,Floor)) return Reject("발판이 없습니다");
    FVector Flat(Direction.X,Direction.Y,0);
    if (Flat.SizeSquared() < SMALL_NUMBER) return Reject("이동 방향을 입력해주세요");
    Flat.Z=0;
    QuickBoostDirection=Flat.GetSafeNormal();
    if (QuickBoostDirection.SizeSquared() < SMALL_NUMBER) return false;
    if (!Energy() || !Energy()->TryConsume(Energy()->QuickCost)) return Reject("에너지가 부족합니다");
    if (bAssaultBoosting) StopAssaultBoost("퀵부스트로 전환");
    bAttackGliding=false;bBraking=false;bLaunchActive=false;
    Record("퀵부스트 발동");
    QuickBoostStartSpeed=std::clamp(Velocity.Dot(QuickBoostDirection),0.0f,CruiseSpeed*CmToWorld);
    QuickBoostElapsed=0; QuickBoostCooldown=QuickBoostInterval; bQuickBoosting=true;
    return true;
}
void UMechaMovementComponent::FinishQuickBoost() { bQuickBoosting=false; }
void UMechaMovementComponent::InterruptBoostsForEmp()
{
    if (const auto* Battery = Energy(); Battery && Battery->HasQuickModeEnergy()) return;
    FinishQuickBoost();
    StopAssaultBoost("EMP");
    bAttackGliding=bBraking=bAscending=bAscendHeld=false;
    bRiseExhausted=true;
    if(IsFalling()) Velocity.Z=std::min(Velocity.Z,-8.0f);
}
void UMechaMovementComponent::StopMovementImmediately()
{
    FinishQuickBoost();bAttackGliding=false;bAssaultBoosting=bBraking=bAscending=bAscendHeld=false;
    Super::StopMovementImmediately();
}
void UMechaMovementComponent::UpdateQuickBoost(float DeltaTime)
{
    // Split at the end of the action so the duration is independent of frame rate.
    const float BoostStep=std::min(DeltaTime,QuickBoostDuration-QuickBoostElapsed);
    QuickBoostElapsed += BoostStep;
    const float Phase=std::clamp(QuickBoostElapsed/QuickBoostDuration,0.0f,1.0f);
    const float Peak=CruiseSpeed*CmToWorld*QuickBoostMultiplier;
    auto Smooth=[](float V) { V=std::clamp(V,0.0f,1.0f); return V*V*(3-2*V); };
    float Speed=Peak;
    if (Phase < 0.15f) Speed=QuickBoostStartSpeed+(Peak-QuickBoostStartSpeed)*Smooth(Phase/0.15f);
    else if (Phase > 0.65f) Speed=Peak+(CruiseSpeed*CmToWorld*MoveIntent.Size()-Peak)*Smooth((Phase-0.65f)/0.35f);
    Velocity.X=QuickBoostDirection.X*Speed;
    Velocity.Y=QuickBoostDirection.Y*Speed;
    Acceleration=FVector::ZeroVector;
    // Consume any queued movement; normal steering cannot overwrite the locked boost direction.
    ConsumeInputVector();
    const float OldFriction=GroundFriction, OldBraking=BrakingDecelerationWalking;
    GroundFriction=BrakingDecelerationWalking=0;
    PerformMovement(BoostStep,std::nullopt); // Same capsule sweep, slope, step and penetration recovery.
    GroundFriction=OldFriction; BrakingDecelerationWalking=OldBraking;
    if (Phase >= 1) FinishQuickBoost();
    if (DeltaTime>BoostStep)
    {
        AddInputVector(MoveIntent);
        Super::TickComponent(DeltaTime-BoostStep);
    }
}

UMechaEnergyComponent* UMechaMovementComponent::Energy() const
{
    auto* Mecha=Cast<AMechaCharacter>(GetOwner());return Mecha?Mecha->GetMechaEnergy():nullptr;
}
void UMechaMovementComponent::Record(const FString& Message,bool Error)
{
    if (LastMessage!=Message) {History.Add(Message);if(History.Num()>8)History.RemoveAt(0);}
    LastMessage=Message;bMessageError=Error;MessageTime=2.5f;
}
bool UMechaMovementComponent::Reject(const FString& Reason) {Record("거부: "+Reason,true);return false;}
FString UMechaMovementComponent::GetDriveLabel() const
{
    if(bQuickBoosting)return "퀵부스트";
    if(bAssaultBoosting)return "어설트 부스트";
    if(bAttackGliding)return "돌진 베기 감속";
    if(bBraking)return "제동";
    if(bAscending)return "상승 추진";
    return IsFalling()?"공중 이동 / 낙하":"일반 이동";
}
bool UMechaMovementComponent::ApplyFlightTuning(float Jump,float Thrust,float MaxRise,float Air,float Assault,float Accel,float Turn,float Brake)
{
    for(float V:{Jump,Thrust,MaxRise,Air,Assault,Accel,Turn,Brake})if(!std::isfinite(V)||V<0)return false;
    if(Jump<=0||MaxRise<=0||Air>1||Assault<=0||Accel<=0||Turn<=0||Brake<=0)return false;
    JumpZVelocity=Jump*WorldToCm;RiseAcceleration=Thrust;MaxRiseSpeed=MaxRise;AirControl=Air;
    AssaultSpeed=Assault;AssaultAcceleration=Accel;AssaultTurnRate=Turn;BrakeAcceleration=Brake;return true;
}
bool UMechaMovementComponent::TryJump()
{
    if(!IsMovingOnGround()||bQuickBoosting)return Reject("지상에서 점프할 수 있습니다");
    FHitResult Floor;if(!FindGeometryFloor(UpdatedComponent->GetWorldLocation(),GetStepHeightWorld()+0.03f,Floor))return Reject("발판이 없습니다");
    if(bAssaultBoosting)StopAssaultBoost("점프로 전환");
    bBraking=false;
    if(!DoJump())return Reject("점프할 수 없습니다");
    Record("점프");return true;
}
void UMechaMovementComponent::UpdateFlight(float DT)
{
    MaxWalkSpeed=CruiseSpeed*MoveIntent.Size();
    ApplyRiseThrust(DT);
    AddInputVector(MoveIntent);Super::TickComponent(DT);
}
void UMechaMovementComponent::ApplyRiseThrust(float DT)
{
    if(bAscendHeld && IsFalling() && !bRiseExhausted)
    {
        if(Energy()&&Energy()->TryConsume(Energy()->RiseCost*DT))
        {
            bAscending=true;
            Velocity.Z=std::min(Velocity.Z+RiseAcceleration*DT,MaxRiseSpeed+Gravity*GravityScale*DT);
        }
        else {if(Energy())Energy()->TryConsume(Energy()->GetCurrent());bRiseExhausted=true;Reject("에너지가 부족해 상승 추진 중단");}
    }
}
void UMechaMovementComponent::BeginAttackGlide()
{
    if(!bAssaultBoosting)return;
    bAssaultBoosting=false;bBraking=false;bAttackGliding=true;AttackGlideElapsed=0;
    AttackGlideEntrySpeed=GetPlanarSpeed();AttackGlideDirection=FVector(Velocity.X,Velocity.Y,0).GetSafeNormal();
    Record("돌진 속도를 유지하며 베기 / 점진 감속");
}
void UMechaMovementComponent::UpdateAttackGlide(float DT)
{
    AttackGlideElapsed+=DT;
    const float T=std::clamp(AttackGlideElapsed/std::max(AttackGlideDuration,.05f),0.0f,1.0f);
    const float Smooth=T*T*(3-2*T);
    const float EndSpeed=std::min(AttackGlideEntrySpeed,CruiseSpeed*CmToWorld*MoveIntent.Size());
    const float Speed=AttackGlideEntrySpeed+(EndSpeed-AttackGlideEntrySpeed)*Smooth;
    Velocity.X=AttackGlideDirection.X*Speed;Velocity.Y=AttackGlideDirection.Y*Speed;
    ApplyRiseThrust(DT);Acceleration=FVector::ZeroVector;ConsumeInputVector();
    const FVector Before=UpdatedComponent->GetWorldLocation();
    const float F=GroundFriction,B=BrakingDecelerationWalking;GroundFriction=BrakingDecelerationWalking=0;
    PerformMovement(DT,std::nullopt);GroundFriction=F;BrakingDecelerationWalking=B;
    const FVector Moved=UpdatedComponent->GetWorldLocation()-Before;
    const float Actual=FVector(Moved.X,Moved.Y,0).Size();
    if(Speed>1&&Actual<Speed*DT*.25f){bAttackGliding=false;Velocity.X=Moved.X/DT;Velocity.Y=Moved.Y/DT;Record("돌진 베기: 벽 충돌로 감속 종료");}
    else if(T>=1){bAttackGliding=false;Record("돌진 베기 감속 완료");}
}
bool UMechaMovementComponent::ConfigureAssaultFlight(bool Enabled, float Clearance, float VerticalSpeed, float VerticalAcceleration)
{
    for (float Value : {Clearance, VerticalSpeed, VerticalAcceleration})
        if (!std::isfinite(Value) || Value <= 0.0f) return false;
    if (bAssaultBoosting && Enabled != bIndependentAssaultFlight)
        StopAssaultBoost("비행 설정 변경");
    bIndependentAssaultFlight = Enabled;
    AssaultGroundClearance = Clearance;
    AssaultVerticalSpeed = VerticalSpeed;
    AssaultVerticalAcceleration = VerticalAcceleration;
    return true;
}

bool UMechaMovementComponent::TryAssaultBoost()
{
    if(bQuickBoosting)return Reject("퀵부스트 실행 중");
    auto* Mecha=Cast<AMechaCharacter>(GetOwner());auto* PC=Mecha?Mecha->GetController():nullptr;
    if(!PC)return Reject("조작권이 없습니다");
    if (bAssaultBoosting) return false;
    auto* Battery = Energy();
    if (!Battery || !Battery->CanConsume(Battery->AssaultStartCost + Battery->AssaultCost * 0.05f)
        || !Battery->TryConsume(Battery->AssaultStartCost))
        return Reject("에너지가 부족합니다");
    const auto Rotation = PC->ControlRotation;
    AssaultDirection = (bIndependentAssaultFlight ? FRotator(0, Rotation.Yaw, 0) : Rotation)
        .Quaternion().GetForwardVector().GetSafeNormal();
    AssaultCurrentSpeed=std::clamp(Velocity.Dot(AssaultDirection),0.0f,AssaultSpeed);
    bAttackGliding=false;bAssaultBoosting=true;bBraking=false;bLaunchActive=false;Record("어설트 부스트 시작");return true;
}
void UMechaMovementComponent::StopAssaultBoost(const FString& Reason)
{
    if(!bAssaultBoosting)return;
    bAssaultBoosting=false;bBraking=true;Record(Reason,Reason.find("충돌")!=FString::npos||Reason.find("에너지")!=FString::npos);
}
void UMechaMovementComponent::UpdateAssault(float DT)
{
    if(!Energy()||!Energy()->TryConsume(Energy()->AssaultCost*DT)) {if(Energy())Energy()->TryConsume(Energy()->GetCurrent());StopAssaultBoost("에너지 부족으로 돌진 중단");UpdateBraking(DT);return;}
    auto* PC=PawnOwner?PawnOwner->GetController():nullptr;
    if(!PC){StopAssaultBoost("조작권 변경");UpdateBraking(DT);return;}
    const auto View = PC->ControlRotation;
    const FVector Target = (bIndependentAssaultFlight ? FRotator(0, View.Yaw, 0) : View)
        .Quaternion().GetForwardVector().GetSafeNormal();
    const float Angle=std::acos(std::clamp(AssaultDirection.Dot(Target),-1.0f,1.0f));
    if(Angle>0.0001f)
    {
        FVector Axis=AssaultDirection.Cross(Target).GetSafeNormal();
        if(Axis.SizeSquared()<SMALL_NUMBER)Axis=AssaultDirection.Cross(FVector(0,0,1)).GetSafeNormal();
        if(Axis.SizeSquared()<SMALL_NUMBER)Axis=FVector(0,1,0);
        AssaultDirection=FQuat::MakeFromAxisAngle(Axis,std::min(Angle,FMath::DegreesToRadians(AssaultTurnRate)*DT)).RotateVector(AssaultDirection).GetSafeNormal();
    }
    AssaultCurrentSpeed=std::min(AssaultSpeed,AssaultCurrentSpeed+AssaultAcceleration*DT);
    const FVector Right=FRotator(0,PC->ControlRotation.Yaw,0).Quaternion().GetRightVector();
    const FVector DriveVelocity = (AssaultDirection * AssaultCurrentSpeed + Right * (MoveIntent.Dot(Right) * 8.0f))
        .GetClampedToMaxSize(AssaultSpeed);
    float NextVerticalSpeed = DriveVelocity.Z;
    if (bIndependentAssaultFlight)
    {
        float DesiredVerticalSpeed = 0.0f;
        if (bAssaultDescentHeld)
            DesiredVerticalSpeed = -AssaultVerticalSpeed;
        else if (bAscendHeld)
            DesiredVerticalSpeed = AssaultVerticalSpeed;
        else
        {
            // Only assist near walkable terrain. Once clear of a ledge, keep altitude.
            FHitResult Floor;
            if (FindGeometryFloor(UpdatedComponent->GetWorldLocation(), AssaultGroundClearance, Floor))
                DesiredVerticalSpeed = std::clamp((AssaultGroundClearance - Floor.Distance) * 5.0f, 0.0f, AssaultVerticalSpeed);
        }
        const float VerticalStep = AssaultVerticalAcceleration * DT;
        NextVerticalSpeed = Velocity.Z + std::clamp(DesiredVerticalSpeed - Velocity.Z, -VerticalStep, VerticalStep);
        // Ground movement clears Z until takeoff. Accumulate enough speed to enter air movement.
        if (IsMovingOnGround() && DesiredVerticalSpeed > 0.0f)
        {
            SetMovementMode(ECharacterMovementMode::Falling);
            bStepSupport = false;
        }
    }
    Velocity = FVector(DriveVelocity.X, DriveVelocity.Y, NextVerticalSpeed);
    if(IsMovingOnGround() && Velocity.Z>0.5f){SetMovementMode(ECharacterMovementMode::Falling);bStepSupport=false;}
    const bool WasAir=IsFalling();
    bAssaultBlocked=false;ConsumeInputVector();
    const FRotator Rotation=UpdatedComponent->GetWorldRotation();
    if(WasAir) MoveInAirWithGeometry(Velocity*DT,Rotation);
    else {Velocity.Z=0;MoveAlongGeometryFloor(Velocity*DT,Rotation);MaintainGeometryFloor();}
    UpdateComponentVelocity();
    if(bAssaultBlocked)StopAssaultBoost("정면 충돌로 돌진 중단");
    else if(WasAir&&IsMovingOnGround())StopAssaultBoost("착지 후 제동");
}
void UMechaMovementComponent::UpdateBraking(float DT)
{
    FVector Horizontal(Velocity.X,Velocity.Y,0);
    const float Speed=Horizontal.Size();
    const float NewSpeed=std::max(0.0f,Speed-BrakeAcceleration*DT);
    Horizontal=Speed>SMALL_NUMBER?Horizontal*(NewSpeed/Speed):FVector::ZeroVector;
    Velocity.X=Horizontal.X;Velocity.Y=Horizontal.Y;Acceleration=FVector::ZeroVector;ConsumeInputVector();
    if (bIndependentAssaultFlight) ApplyRiseThrust(DT);
    const float OldF=GroundFriction,OldB=BrakingDecelerationWalking;
    GroundFriction=BrakingDecelerationWalking=0;PerformMovement(DT,std::nullopt);GroundFriction=OldF;BrakingDecelerationWalking=OldB;
    if(NewSpeed<=CruiseSpeed*CmToWorld*MoveIntent.Size()+0.01f)bBraking=false;
}

// Called only by the dash action's 120 Hz clock. Never disable enemy collision globally.
bool UMechaMovementComponent::MoveDash(const FVector& Direction,float Distance,float DT)
{
    if(!UpdatedComponent||Distance<=0)return true;
    const auto* Capsule=Cast<UCapsuleComponent>(UpdatedComponent);
    if(!Capsule)return false;
    const FVector Start=UpdatedComponent->GetWorldLocation();
    DashQuery=FCollisionQueryParams(GetOwner());
    auto* M=Cast<AMechaCharacter>(GetOwner());
    for(auto* R:M->GetMechaCombat()->Targets())
        if(!R->GetOwner()->HasTag("Boss")&&(R->GetOwner()->HasTag("Enemy")||Cast<AMechaTrainingDummy>(R->GetOwner())))
            for(auto* C:R->GetOwner()->GetComponents())if(auto* P=Cast<UPrimitiveComponent>(C))DashQuery.AddIgnoredComponent(P);
    bDashMoving=true;
    FHitResult Support;
    const FVector Ahead=Start+Direction*(Distance+Capsule->GetScaledCapsuleRadius()*.9f);
    if(!FindGeometryFloor(Ahead,GetStepHeightWorld()+.05f,Support)||!IsWalkable(Support)){bDashMoving=false;return false;}
    Velocity=Direction*(Distance/std::max(.000001f,DT));Acceleration=FVector::ZeroVector;ConsumeInputVector();
    const float OldFriction=GroundFriction,OldBraking=BrakingDecelerationWalking;
    GroundFriction=BrakingDecelerationWalking=0;bDashMoving=true;
    PerformMovement(DT,std::nullopt);
    bDashMoving=false;GroundFriction=OldFriction;BrakingDecelerationWalking=OldBraking;
    const FVector Moved=UpdatedComponent->GetWorldLocation()-Start;
    return IsMovingOnGround()&&Moved.Dot(Direction)>=Distance*.95f;
}
