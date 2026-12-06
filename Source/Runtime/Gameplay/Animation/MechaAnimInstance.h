#pragma once
#include "Animation/AnimInstance.h"
#include "Containers/Map.h"
#include "Animation/BonePose.h"
class UAnimSequence;
#include "MechaAnimInstance.generated.h"

UCLASS()
class UMechaAnimInstance : public UAnimInstance
{
    GENERATED_BODY()
public:
    // Opt-in until the staged motion preview is approved. Legacy assets remain intact.
    bool SetAC6LocomotionEnabled(bool Enabled);
    bool IsAC6LocomotionEnabled() const { return bAC6Enabled; }
    int GetAC6ClipId() const { return AC6ClipId; }
    float GetAC6BlendWeight() const { return AC6Weight; }
    bool SetBoneOffset(const FString& Name, const FVector& Degrees);
    bool SetResponse(float Lean, float LandingBend, float Rate);
    bool SetDirectionalPose(float Side, float Yaw, float Back);
    float GetStanceYaw() const { return StanceYaw; }
    float GetSideLean() const { return SideLean; }
    bool HasAttackSequence() const { return AttackSequence && AttackSequence2 && AttackSequence3; }
    int GetAttackClipIndex() const { return AttackIndex; }
    int GetPreviousClipIndex() const { return PreviousIndex; }
    float GetAttackAnimationTime() const { return AttackTime; }
    float GetAttackBlendWeight() const { return AttackWeight; }
    // Component-space wrist transform, evaluated from the same pose as the visible mesh.
    bool SampleAttackAttachment(float CombatTime, FTransform& OutPalm) const;
    void RequestLanding() { LandingTime = 0.3f; }
    float GetLandingAlpha() const { return LandingAlpha; }
protected:
    virtual void NativeInitializeAnimation() override;
    virtual void NativeUpdateAnimation(float DeltaTime) override;
    virtual void NativeEvaluateAnimation(FPoseContext& Output) override;
private:
    void UpdateAC6Locomotion(float DeltaTime);
    void BlendAC6Locomotion(FCompactPose& Pose, const TArray<FBoneInfo>& Bones);
    UAnimSequence* AC6Sequence(int Id) const;
    UPROPERTY()
    TArray<UAnimSequence*> AC6Sequences;
    bool bAC6Enabled=false, bWasAC6Quick=false, bWasAC6Assault=false;
    int AC6ClipId=0, AC6PreviousClip=0, AC6Direction=0;
    float AC6Time=0, AC6StateTime=0, AC6Transition=0, AC6Weight=0, AC6AssaultTime=0, AC6ExitTime=0;
    FVector AC6Forward, AC6Right;
    FCompactPose AC6LastPose, AC6TransitionPose;
    UAnimSequence* Sequence(int Index) const;
    int AttackIndex=0, PreviousIndex=0;
    uint64 LastAttackId=0;
    float AttackCombatTime=0, PreviousTime=0, PreviousRate=1;
    float AttackEnvelope(float CombatTime) const;
    void BlendAttackPose(FCompactPose& Pose, const TArray<FBoneInfo>& Bones, float Time, float Weight, float CombatTime) const;
    void ApplyMovementPose(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const;
    UPROPERTY()
    UAnimSequence* AttackSequence = nullptr;
    UPROPERTY()
    UAnimSequence* AttackSequence2 = nullptr;
    UPROPERTY()
    UAnimSequence* AttackSequence3 = nullptr;
    TArray<uint8> UpperBodyMask;
    FCompactPose MovementPose;
    float AttackTime = 0.0f, AttackWeight = 0.0f;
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
