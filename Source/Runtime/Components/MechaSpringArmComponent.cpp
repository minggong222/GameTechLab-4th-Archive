#include "EnginePCH.h"
#include "MechaSpringArmComponent.h"
#include "Gameplay/Actor/MechaCharacter.h"
#include "Components/MechaMovementComponent.h"
#include "Engine/World.h"
#include "Collision/HitResult.h"
#include <algorithm>
#include <cmath>

void UMechaSpringArmComponent::ResetCameraLag()
{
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
    const FVector Origin = GetWorldLocation() + TargetOffset;
    const FVector Velocity = Mecha->GetVelocity();
    const float Speed = FVector(Velocity.X, Velocity.Y, 0).Size();
    APlayerController* Controller = Mecha->GetController();
    const bool bReset = !bInitialized || Controller != LastController ||
        (Origin - LastOrigin).Size() > std::max(2.0f, Speed * DeltaTime * 3.0f + 0.5f);
    if (bReset)
    {
        FollowOrigin = Origin;
        ResponseAlpha = BoostRemaining = 0.0f;
        AllowedDistance = TargetArmLength;
        bInitialized = true;
    }
    LastController = Controller;
    LastOrigin = Origin;
    const float MaxSpeed = std::max(Mecha->GetMechaMovement()->CruiseSpeed * CmToWorld, 0.01f);
    const float SpeedRatio = std::clamp(Speed / MaxSpeed, 0.0f, 1.0f);
    const float TargetResponse = BoostRemaining > 0 ? 1.0f : SpeedRatio * SpeedRatio * (3.0f - 2.0f * SpeedRatio);
    ResponseAlpha += (TargetResponse - ResponseAlpha) * (1.0f - std::exp(-BlendSpeed * DeltaTime));
    BoostRemaining = std::max(0.0f, BoostRemaining - DeltaTime);
    const float FollowSpeed = SlowFollow + (FastFollow - SlowFollow) * ResponseAlpha;
    FollowOrigin += (Origin - FollowOrigin) * (1.0f - std::exp(-FollowSpeed * DeltaTime));

    const FRotator Rotation = GetTargetRotation(); // Direct mouse input; no look-at recentering.
    const auto Yaw = FRotator(0, Rotation.Yaw, 0).Quaternion();
    const FVector Forward = Yaw.GetForwardVector();
    const FVector Right = Yaw.GetRightVector();
    const FVector RawLag = FollowOrigin - Origin;
    const float LimitScale = 0.25f + 0.75f * ResponseAlpha;
    // Negative camera-forward lag = robot travels forward; positive lag = retreat toward camera.
    const float X = std::clamp(RawLag.Dot(Forward), -ForwardLimit * LimitScale,
        std::min(BackLimit * LimitScale, TargetArmLength * 0.2f));
    const float Y = std::clamp(RawLag.Dot(Right), -SideLimit * LimitScale, SideLimit * LimitScale);
    LagOffset = bEnableCameraLag ? Forward * X + Right * Y + FVector(0,0,std::clamp(RawLag.Z,-VerticalLimit,VerticalLimit)) : FVector::ZeroVector;
    FollowOrigin = Origin + LagOffset; // Bound internal state as well, avoiding a long recovery after a boost.
    const auto Q = Rotation.Quaternion();
    const FVector Desired = FollowOrigin - Q.GetForwardVector() * TargetArmLength + Q.RotateVector(SocketOffset);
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
    for (USceneComponent* Child : GetAttachChildren())
        if (Child) Child->SetWorldLocationAndRotation(CameraPosition, Rotation, false);
}
