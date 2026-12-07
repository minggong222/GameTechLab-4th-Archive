#include "EnginePCH.h"
#include "MechaSpringArmComponent.h"
#include "Gameplay/Actor/MechaCharacter.h"
#include "Components/MechaMovementComponent.h"
#include "Components/MechaCombatComponent.h"
#include "Components/MechaLockOnComponent.h"
#include "Components/MechaDamageReceiverComponent.h"
#include "Components/SkeletalMeshComponent.h"
#include "Engine/World.h"
#include "Collision/HitResult.h"
#include <algorithm>
#include <cmath>

void UMechaSpringArmComponent::ResetCameraLag()
{
    LockFraming=0;
    AC6FramingAlpha=0;
    AssaultAlpha=AssaultStartRemaining=TargetCameraRoll=AppliedFollowRate=0;
    bWasAssaulting=false;
    CameraRoll = AirAlpha = 0.0f;
    bInitialized = false;
    BoostRemaining = ResponseAlpha = 0.0f;
    LagOffset = FVector::ZeroVector;
    USpringArmComponent::ResetCameraLag();
}
void UMechaSpringArmComponent::NotifyBoost(float Duration)
{
    if (std::isfinite(Duration)) BoostRemaining = std::max(BoostRemaining, std::clamp(Duration, 0.0f, 2.0f));
}
bool UMechaSpringArmComponent::ApplyResponseTuning(float Slow, float Fast, float Forward, float Side, float Back, float Vertical, float Blend)
{
    for (float Value : {Slow, Fast, Forward, Side, Back, Vertical, Blend})
        if (!std::isfinite(Value) || Value < 0.0f) return false;
    if (Slow <= 0 || Fast <= 0 || Fast > Slow || Blend <= 0) return false;
    SlowFollow = Slow; FastFollow = Fast;
    ForwardLimit = Forward; SideLimit = Side; BackLimit = Back; VerticalLimit = Vertical; BlendSpeed = Blend;
    return true;
}
void UMechaSpringArmComponent::TickComponent(float DeltaTime)
{
    if (!GetWorld() || !std::isfinite(DeltaTime) || DeltaTime < 0.0f) return;
    auto* Mecha = Cast<AMechaCharacter>(GetOwner());
    if (!Mecha) { Super::TickComponent(DeltaTime); return; }
    auto* Move = Mecha->GetMechaMovement();
    const auto Ceiling = Move->GetArenaCeilingHeight(Mecha->GetActorLocation());
    // 천장과 같은 방식으로 벽도: 메카가 아레나 안에 있으면 카메라를 벽 안쪽 면 박스 밖으로 내보내지 않는다
    const auto Walls = Move->GetArenaCameraBounds(Mecha->GetActorLocation());
    const auto KeepBelowCeiling = [Ceiling, Walls, this](FVector& Position)
    {
        if (Ceiling) Position.Z = std::min(Position.Z, *Ceiling - ProbeSize - 0.05f);
        if (Walls)
        {
            const float Inset = ProbeSize + 0.05f;
            Position.X = std::clamp(Position.X, Walls->Min.X + Inset, std::max(Walls->Min.X + Inset, Walls->Max.X - Inset));
            Position.Y = std::clamp(Position.Y, Walls->Min.Y + Inset, std::max(Walls->Min.Y + Inset, Walls->Max.Y - Inset));
        }
    };
    FVector BaseOrigin = GetWorldLocation() + TargetOffset;
    KeepBelowCeiling(BaseOrigin);
    const FVector Velocity = Mecha->GetVelocity();
    const float Speed = FVector(Velocity.X, Velocity.Y, 0).Size();
    const bool bAssaulting=Move->IsAssaultBoosting();
    const float FramingTarget=bAC6FramingEnabled && bAssaulting?1.f:0.f;
    AC6FramingAlpha+=(FramingTarget-AC6FramingAlpha)*(1-std::exp(-(FramingTarget>AC6FramingAlpha?AssaultEnter:AssaultExit)*DeltaTime));
    FVector Origin=BaseOrigin+FVector(0,0,AC6HeightOffset*AC6FramingAlpha);
    KeepBelowCeiling(Origin);
    const FVector Drive=Move->GetDriveDirection();
    const float DriveYaw=FMath::RadiansToDegrees(std::atan2(Drive.Y,Drive.X));
    APlayerController* Controller = Mecha->GetController();
    const bool bReset = !bInitialized || Controller != LastController ||
        (Origin - LastOrigin).Size() > std::max(2.0f, Velocity.Size() * DeltaTime * 3.0f + 0.5f);
    if (bReset)
    {
        AC6FramingAlpha=0;Origin=BaseOrigin;
        AssaultAlpha=AssaultStartRemaining=TargetCameraRoll=0;
        bWasAssaulting=false;LastDriveYaw=DriveYaw;
        CameraRoll = AirAlpha = 0.0f;
        FollowOrigin = Origin;
        ResponseAlpha = BoostRemaining = 0.0f;
        AllowedDistance = TargetArmLength;
        bInitialized = true;
    }
    LastController = Controller;
    LastOrigin = Origin;
    const float MaxSpeed = std::max(Mecha->GetMechaMovement()->CruiseSpeed * CmToWorld, 0.01f);
    const float SpeedRatio = std::clamp(Speed / MaxSpeed, 0.0f, 1.0f);
    const bool bBoosting = BoostRemaining > 0;
    const float TargetResponse = bBoosting ? 1.0f : SpeedRatio * SpeedRatio * (3.0f - 2.0f * SpeedRatio);
    ResponseAlpha += (TargetResponse - ResponseAlpha) * (1.0f - std::exp(-BlendSpeed * DeltaTime));
    BoostRemaining = std::max(0.0f, BoostRemaining - DeltaTime);
    if(bAssaulting && !bWasAssaulting) {AssaultStartRemaining=AssaultStartTime;LastDriveYaw=DriveYaw;}
    const float AssaultBlend=bAssaulting?AssaultEnter:AssaultExit;
    AssaultAlpha+=((bAssaulting?1.0f:0.0f)-AssaultAlpha)*(1.0f-std::exp(-AssaultBlend*DeltaTime));
    // The launch timer runs once per activation, independent of presentation boost notifications.
    const float LaunchWeight=AssaultStartTime>0?std::clamp(AssaultStartRemaining/AssaultStartTime,0.0f,1.0f):0;
    const float AssaultRate=AssaultFollow+(AssaultStartFollow-AssaultFollow)*LaunchWeight;
    const float NormalRate=SlowFollow+(FastFollow-SlowFollow)*ResponseAlpha;
    const float FollowSpeed=NormalRate+(AssaultRate-NormalRate)*(bAssaulting?1.0f:AssaultAlpha);
    AppliedFollowRate=FollowSpeed;
    AssaultStartRemaining=bAssaulting?std::max(0.0f,AssaultStartRemaining-DeltaTime):0.0f;
    AirAlpha += ((Mecha->IsFalling() ? 1.0f : 0.0f) - AirAlpha) * (1.0f - std::exp(-BlendSpeed * DeltaTime));
    const float PreviousZ = FollowOrigin.Z;
    FollowOrigin += (Origin - FollowOrigin) * (1.0f - std::exp(-FollowSpeed * DeltaTime));
    const float VerticalFollow = 18.0f + (AirVerticalFollow - 18.0f) * AirAlpha;
    FollowOrigin.Z = PreviousZ + (Origin.Z - PreviousZ) * (1.0f - std::exp(-VerticalFollow * DeltaTime));

    const FRotator Rotation = GetTargetRotation(); // Direct mouse input; no look-at recentering.
    const auto Yaw = FRotator(0, Rotation.Yaw, 0).Quaternion();
    const FVector Forward = Yaw.GetForwardVector();
    const FVector Right = Yaw.GetRightVector();
    const float LateralSpeed = Velocity.Dot(Right) / MaxSpeed;
    const float MaxAccel = std::max(Mecha->GetMechaMovement()->MaxAcceleration * CmToWorld, 0.01f);
    const float LateralAccel = Mecha->GetMechaMovement()->GetPlanarAcceleration().Dot(Right) / MaxAccel;
    const float NormalRoll=-std::clamp(LateralSpeed+0.2f*LateralAccel,-1.0f,1.0f)*(bBoosting?BoostRollLimit:RollLimit);
    const float TurnRate=bAssaulting && bWasAssaulting && DeltaTime>SMALL_NUMBER
        ?std::remainder(DriveYaw-LastDriveYaw,360.0f)/DeltaTime:0;
    const float AssaultRoll=-std::clamp(0.65f*LateralAccel+0.35f*TurnRate/90.0f,-1.0f,1.0f)*AssaultRollLimit;
    const float TargetRoll=NormalRoll+(AssaultRoll-NormalRoll)*AssaultAlpha;
    TargetCameraRoll=TargetRoll;
    LastDriveYaw=DriveYaw;bWasAssaulting=bAssaulting;
    const float RollRate = std::abs(TargetRoll) > std::abs(CameraRoll) || TargetRoll * CameraRoll < 0 ? RollEnter : RollExit;
    CameraRoll += (TargetRoll - CameraRoll) * (1.0f - std::exp(-RollRate * DeltaTime));
    const float UpLimit = VerticalLimit + (RiseLimit - VerticalLimit) * AirAlpha;
    const float DownLimit = VerticalLimit + (FallLimit - VerticalLimit) * AirAlpha;
    const FVector RawLag = FollowOrigin - Origin;
    const float LimitScale = 0.25f + 0.75f * ResponseAlpha;
    // Negative camera-forward lag = robot travels forward; positive lag = retreat toward camera.
    const float ForwardCap=ForwardLimit*LimitScale+(AssaultForwardLimit-ForwardLimit*LimitScale)*AssaultAlpha;
    const float SideCap=SideLimit*LimitScale+(AssaultSideLimit-SideLimit*LimitScale)*AssaultAlpha;
    const float X = std::clamp(RawLag.Dot(Forward), -ForwardCap,
        std::min(BackLimit * LimitScale, TargetArmLength * 0.2f));
    const float Y = std::clamp(RawLag.Dot(Right), -SideCap, SideCap);
    LagOffset = bEnableCameraLag ? Forward * X + Right * Y + FVector(0,0,std::clamp(RawLag.Z,-UpLimit,DownLimit)) : FVector::ZeroVector;
    FollowOrigin = Origin + LagOffset; // Bound internal state as well, avoiding a long recovery after a boost.
    const auto Q = Rotation.Quaternion();
    float LockExtra=0;
    if(auto* R=Mecha->GetMechaLockOn()->GetReceiver())
    {const float Distance=(R->GetOwner()->GetActorLocation()-Mecha->GetActorLocation()).Size();LockExtra=std::clamp(R->HurtRadius*1.5f-Distance*.08f,0.f,3.f);}
    LockFraming+=(LockExtra-LockFraming)*(1-std::exp(-5*DeltaTime));
    const float FramedLength=TargetArmLength+AC6ExtraDistance*AC6FramingAlpha+LockFraming;
    FVector Desired = FollowOrigin - Q.GetForwardVector() * FramedLength + Q.RotateVector(SocketOffset);
    KeepBelowCeiling(Desired);
    const FVector ToCamera = Desired - Origin;
    const float Length = ToCamera.Size();
    float SafeDistance = Length;
    bCameraBlocked = false;
    // Collision always sweeps from the real actor pivot, never the delayed pivot.
    if (bDoCollisionTest && Length > SMALL_NUMBER)
    {
        FHitResult Hit;
        const FRay Ray(Origin, ToCamera / Length);
        if (GetWorld()->SweepSingle(Ray, Length, ProbeSize, Hit, ECollisionChannel::Camera, FCollisionQueryParams(GetOwner())))
        {
            SafeDistance = std::max(0.0f, Hit.Distance - 0.01f);
            bCameraBlocked = true;
        }
    }
    // Retract immediately for safety; ease outward when the obstacle disappears.
    if (bReset || SafeDistance < AllowedDistance) AllowedDistance = SafeDistance;
    else AllowedDistance += (SafeDistance - AllowedDistance) * (1.0f - std::exp(-12.0f * DeltaTime));
    CameraPosition = Length > SMALL_NUMBER ? Origin + ToCamera * (std::min(AllowedDistance, SafeDistance) / Length) : Origin;
    // 벽을 등지고 밀리면 카메라가 메카 몸 안까지 당겨진다: 그동안은 메카 메시(무기 포함)를 숨겨 몸속이 보이지 않게 한다
    // 파괴되면 Lua(MechaGAS)가 잔해를 비추는 카메라로 바꾸므로 다시 보이게 한다
    const bool bInside = bDoCollisionTest && !Mecha->IsMechaDestroyed() && (CameraPosition - Origin).Size() < std::min(HideOwnerDistance, TargetArmLength * 0.5f);
    if (bInside != bOwnerHidden && Mecha->SkeletalMeshComponent)
    {
        bOwnerHidden = bInside;
        Mecha->SkeletalMeshComponent->SetHiddenInGame(bInside, true);
    }
    // Apply bank only to the final view: neither the orbit/collision ray nor movement yaw tilts.
    ViewRotation = Rotation;
    ViewRotation.Roll += CameraRoll;
    for (USceneComponent* Child : GetAttachChildren())
        if (Child) Child->SetWorldLocationAndRotation(CameraPosition, ViewRotation, false);
}

bool UMechaSpringArmComponent::ApplyAC6Framing(bool Enabled,float HeightOffset,float ExtraDistance)
{
    if(!std::isfinite(HeightOffset)||!std::isfinite(ExtraDistance)||HeightOffset<-2||HeightOffset>1||ExtraDistance<0||ExtraDistance>2)return false;
    bAC6FramingEnabled=Enabled;AC6HeightOffset=HeightOffset;AC6ExtraDistance=ExtraDistance;return true;
}

bool UMechaSpringArmComponent::ApplyMotionTuning(float Roll, float BoostRoll, float Enter, float Exit, float AirFollow, float Rise, float Fall)
{
    for (float V : {Roll,BoostRoll,Enter,Exit,AirFollow,Rise,Fall}) if (!std::isfinite(V) || V < 0) return false;
    if (Roll > 10 || BoostRoll > 10 || Enter <= 0 || Exit <= 0 || AirFollow <= 0) return false;
    RollLimit=Roll; BoostRollLimit=BoostRoll; RollEnter=Enter; RollExit=Exit;
    AirVerticalFollow=AirFollow; RiseLimit=Rise; FallLimit=Fall; return true;
}

// Rates are 1/s, distances are metres, and the launch duration is in seconds.
bool UMechaSpringArmComponent::ApplyAssaultTuning(float StartFollow,float Follow,float StartTime,float Forward,float Side,float Roll,float Enter,float Exit)
{
    for(float V:{StartFollow,Follow,StartTime,Forward,Side,Roll,Enter,Exit})if(!std::isfinite(V)||V<0)return false;
    if(StartFollow<=0||Follow<=0||StartFollow>Follow||StartTime>1||Forward>5||Side>3||Roll>10||Enter<=0||Exit<=0)return false;
    AssaultStartFollow=StartFollow;AssaultFollow=Follow;AssaultStartTime=StartTime;
    AssaultForwardLimit=Forward;AssaultSideLimit=Side;AssaultRollLimit=Roll;AssaultEnter=Enter;AssaultExit=Exit;return true;
}
