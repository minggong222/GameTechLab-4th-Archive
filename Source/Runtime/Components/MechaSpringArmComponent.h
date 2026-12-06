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
    bool ApplyAssaultTuning(float StartFollow, float Follow, float StartTime, float Forward, float Side, float Roll, float Enter, float Exit);
    bool ApplyAC6Framing(bool Enabled, float HeightOffset, float ExtraDistance);
    float GetAC6FramingAlpha() const { return AC6FramingAlpha; }
    float GetAssaultAlpha() const { return AssaultAlpha; }
    float GetAssaultStartRemaining() const { return AssaultStartRemaining; }
    float GetAssaultStartDuration() const { return AssaultStartTime; }
    float GetTargetCameraRoll() const { return TargetCameraRoll; }
    float GetAppliedFollowRate() const { return AppliedFollowRate; }
    float GetCameraRoll() const { return CameraRoll; }
    float GetAirAlpha() const { return AirAlpha; }
    FRotator GetViewRotation() const { return ViewRotation; }
    FVector GetLagOffset() const { return LagOffset; }
    FVector GetCameraPosition() const { return CameraPosition; }
    float GetResponseAlpha() const { return ResponseAlpha; }
    bool IsCameraBlocked() const { return bCameraBlocked; }
private:
    float LockFraming=0;
    bool bAC6FramingEnabled=false;
    float AC6HeightOffset=-1.2f, AC6ExtraDistance=.6f, AC6FramingAlpha=0;
    float AssaultStartFollow=1.8f, AssaultFollow=4.5f, AssaultStartTime=0.22f;
    float AssaultForwardLimit=2.0f, AssaultSideLimit=1.5f, AssaultRollLimit=5.0f;
    float AssaultEnter=10.0f, AssaultExit=4.0f;
    float AssaultAlpha=0, AssaultStartRemaining=0, LastDriveYaw=0;
    float TargetCameraRoll=0, AppliedFollowRate=0;
    bool bWasAssaulting=false;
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
    // 카메라가 피벗에서 이보다(또는 팔 길이의 절반보다) 가까우면 메카 몸 안이라고 보고 메시를 숨긴다 (m)
    float HideOwnerDistance = 1.6f;
    bool bOwnerHidden = false;
    FVector FollowOrigin;
    FVector LastOrigin;
    FVector LagOffset;
    FVector CameraPosition;
    APlayerController* LastController = nullptr;
};
