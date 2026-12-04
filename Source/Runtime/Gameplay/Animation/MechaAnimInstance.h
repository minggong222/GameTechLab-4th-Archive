#pragma once
#include "Animation/AnimInstance.h"
#include "Containers/Map.h"
#include "MechaAnimInstance.generated.h"

UCLASS()
class UMechaAnimInstance : public UAnimInstance
{
    GENERATED_BODY()
public:
    bool SetBoneOffset(const FString& Name, const FVector& Degrees);
    bool SetResponse(float Lean, float LandingBend, float Rate);
    bool SetDirectionalPose(float Side, float Yaw, float Back);
    float GetStanceYaw() const { return StanceYaw; }
    float GetSideLean() const { return SideLean; }
    void RequestLanding() { LandingTime = 0.3f; }
    float GetLandingAlpha() const { return LandingAlpha; }
protected:
    virtual void NativeInitializeAnimation() override;
    virtual void NativeUpdateAnimation(float DeltaTime) override;
    virtual void NativeEvaluateAnimation(FPoseContext& Output) override;
private:
    TMap<FString, FVector> Offsets;
    TMap<FString, FQuat> CurrentOffsets;
    float MoveLean = 6.0f;
    float LandingBend = 14.0f;
    float ResponseRate = 10.0f;
    float LandingTime = 0.0f;
    float LandingAlpha = 0.0f;
    float ForwardLean = 0.0f;
    float SideLean = 0.0f;
    float SideLeanLimit = 1.0f, StanceYawLimit = 25.0f, BackBend = 5.0f;
    float StanceYaw = 0.0f, DirectionBend = 0.0f;
    float QuickBoostAlpha = 0.0f;
    float LastDelta = 0.0f;
};
