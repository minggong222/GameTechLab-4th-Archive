#pragma once
#include "Animation/AnimInstance.h"
#include "Containers/Map.h"
#include "Animation/BonePose.h"
#include <algorithm>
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
    // 착지 굽힘. 높은 곳에서 떨어지면 길고 깊게 (Duration초, 굽힘 배율 Scale)
    void RequestLanding(float Duration = 0.3f, float Scale = 1.0f) { LandingDuration = LandingTime = std::max(Duration, 0.05f); LandingScale = Scale; }
    float GetLandingAlpha() const { return LandingAlpha; }
    // 피격 반응 (0~1, 반동 중엔 음수로 살짝 넘어간다) / 파괴되어 주저앉은 정도
    float GetHitAlpha() const { return HitAlpha; }
    float GetDownAlpha() const { return DownAlpha; }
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
    void UpdateHitReaction(float DeltaTime);
    // 피격(맞은 방향으로 상체가 젖혀졌다 스프링처럼 돌아옴)과 파괴(앞으로 고꾸라져 주저앉음)를 마지막에 얹는다
    void ApplyHitReaction(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const;
    int LastHitCount = 0;
    float HitTime = 10.0f, HitDuration = 0.5f, HitStrength = 0.0f, HitAlpha = 0.0f, DownAlpha = 0.0f;
    FVector HitDirection = FVector::ZeroVector; // 컴포넌트 공간, 수평, 밀려나는 방향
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
    float LandingTime = 0.0f, LandingDuration = 0.3f, LandingScale = 1.0f;
    float LandingAlpha = 0.0f;
    float ForwardLean = 0.0f;
    float SideLean = 0.0f;
    float SideLeanLimit = 1.0f, StanceYawLimit = 25.0f, BackBend = 5.0f;
    float StanceYaw = 0.0f, DirectionBend = 0.0f;
    float QuickBoostAlpha = 0.0f;
    float LastDelta = 0.0f;
};
