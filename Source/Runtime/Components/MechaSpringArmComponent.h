#pragma once
#include "GameFramework/SpringArmComponent.h"
#include "MechaSpringArmComponent.generated.h"
class APlayerController;

// Robot-only position lag. Look rotation is never delayed.
UCLASS()
class UMechaSpringArmComponent : public USpringArmComponent
{
    GENERATED_BODY()
public:
    virtual void TickComponent(float DeltaTime) override;
    void ResetCameraLag();
    void NotifyBoost(float Duration);
    bool ApplyResponseTuning(float Slow, float Fast, float Forward, float Side, float Back, float Vertical, float Blend);
    bool ApplyMotionTuning(float Roll, float BoostRoll, float Enter, float Exit, float AirFollow, float Rise, float Fall);
    float GetCameraRoll() const { return CameraRoll; }
    float GetAirAlpha() const { return AirAlpha; }
    FRotator GetViewRotation() const { return ViewRotation; }
    FVector GetLagOffset() const { return LagOffset; }
    FVector GetCameraPosition() const { return CameraPosition; }
    float GetResponseAlpha() const { return ResponseAlpha; }
    bool IsCameraBlocked() const { return bCameraBlocked; }
private:
    float RollLimit = 2.0f, BoostRollLimit = 4.0f;
    float RollEnter = 10.0f, RollExit = 6.0f;
    float AirVerticalFollow = 6.0f, RiseLimit = 0.8f, FallLimit = 0.5f;
    float CameraRoll = 0.0f, AirAlpha = 0.0f;
    FRotator ViewRotation;
    float SlowFollow = 14.0f;
    float FastFollow = 4.0f;
    float ForwardLimit = 1.6f;
    float SideLimit = 1.1f;
    float BackLimit = 0.45f;
    float VerticalLimit = 0.18f;
    float BlendSpeed = 6.0f;
    float ResponseAlpha = 0.0f;
    float BoostRemaining = 0.0f;
    float AllowedDistance = 0.0f;
    bool bInitialized = false;
    bool bCameraBlocked = false;
    FVector FollowOrigin;
    FVector LastOrigin;
    FVector LagOffset;
    FVector CameraPosition;
    APlayerController* LastController = nullptr;
};
