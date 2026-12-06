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
    // 하늘 강하 자세 (MechaDrop.lua): Fall = 낙하 중 웅크림·팔 벌림, Hero = 착지 직후 넓은 스쿼트로 한 주먹을 땅에 짚는 자세. 0~1 목표값으로 부드럽게 따라간다
    void SetDropFistsEnabled(bool Enabled) { bDropFistsEnabled=Enabled; }
    void SetDropPose(float Fall, float Hero) { DropFallTarget = std::clamp(Fall, 0.0f, 1.0f); DropHeroTarget = std::clamp(Hero, 0.0f, 1.0f); }
    // 기절 (보스 강공격, MechaGAS.lua → AMechaCharacter::SetMechaStunned): Seconds초 동안 휘청인다.
    // 이미 기절 중이면 길이만 늘리고 다시 움찔한다. 0 이하면 남은 시간을 털고 일어나는 마무리로 줄인다
    void StartStun(float Seconds);
    // 스킬 동작 (Mecha/MechaGAS.lua 1·2·3번 키): 1 회전 베기, 2 대지 강타, 3 검풍 난무. Duration초 동안 절차적 자세를 돈다.
    // 도는 동안은 이동·근접·차지·돌진 베기 입력이 막힌다 (MechaController.lua, UMechaCombatComponent). 기절하면 끊긴다
    void PlaySkill(int Skill, float Duration) { SkillId = Skill; SkillTime = 0.0f; SkillDuration = std::max(Duration, 0.05f); ++SkillPlayCount; }
    // 스킬 동작이 지금 베는 중이면 그 한 번의 베기를 가리키는 0 아닌 값 (베기마다 바뀐다), 아니면 0. 검 궤적이 이걸로 새 줄을 시작한다
    uint32 GetSkillTrailKey() const;
    void StopSkill() { SkillId = 0; }
    bool IsSkillPlaying() const { return SkillId > 0 && SkillTime < SkillDuration; }
    // 지금 재생 중인 스킬 번호(1~3)와 남은 시간. 없으면 0
    int GetPlayingSkill() const { return IsSkillPlaying() ? SkillId : 0; }
    float GetSkillRemaining() const { return IsSkillPlaying() ? SkillDuration - SkillTime : 0.0f; }
    bool IsStunPlaying() const { return StunTime < StunDuration; }
    float GetStunAlpha() const;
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
    // 하늘 강하 자세 (DropFall: V자 팔·한 무릎 든 낙하 / DropHero: 넓게 딛고 주먹으로 땅 짚은 착지). 다른 자세를 다 얹은 뒤 마지막에 덮는다
    void ApplyDropPose(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const;
    // 손가락을 말아 주먹을 쥔다. 모든 자세(이동·공격·피격·기절·강하)를 얹은 뒤 맨 마지막에 늘 적용한다
    void ApplyDropFists(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const;
    bool bDropFistsEnabled=false; // 예전 강하 연출용 스위치. 지금은 주먹을 늘 쥐므로 값과 상관없다
    // Idle: 땅에 서서 멈춰 있으면 숨쉬기(상체·무릎이 오르내림)·좌우 무게 옮기기·고개 둘러보기를 얹는다
    void ApplyIdleLook(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const;
    float IdleTime = 0.0f, IdleAlpha = 0.0f;
    // 공중(점프·낙하, 부스트·강하 연출 제외): 다리를 벌리고 한쪽 무릎을 조금 앞으로 들어 균형 잡는 자세
    void ApplyReadyStance(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const;
    float AirAlpha = 0.0f;
    void ApplySkillPose(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const;
    int SkillId = 0;
    float SkillTime = 0.0f, SkillDuration = 1.0f;
    uint32 SkillPlayCount = 0;
    // 기절: 맞은 순간 젖혀졌다가 무릎이 꺾여 주저앉듯 숙이고, 골반이 좌우로 흔들리며 고개가 돌고 팔은 축 늘어진다.
    // 끝에서 고개를 털며 일어선다. 발은 IK로 땅에 붙인다. 피격 반응 뒤, 강하 자세 앞에 얹는다
    void ApplyStunPose(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const;
    void UpdateHitReaction(float DeltaTime);
    // 피격(맞은 방향으로 상체가 젖혀졌다 스프링처럼 돌아옴)과 파괴(앞으로 고꾸라져 주저앉음)를 마지막에 얹는다
    void ApplyHitReaction(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const;
    // 피격 변형: 맞을 때마다 하나를 고른다 (같은 변형이 연달아 나오지 않게)
    enum EHitVariant : int { HitRecoil = 0, HitTwist = 1, HitBuckle = 2, HitStagger = 3 };
    float HitCurve(float Time) const;   // 0.07초 만에 젖히고 버텼다가 감쇠 스프링으로 돌아오는 곡선
    float HitLegBend() const;           // 피격 변형별 무릎 굽힘 (도)
    uint32 NextRandom();
    int LastHitCount = 0;
    float HitTime = 10.0f, HitDuration = 0.5f, HitStrength = 0.0f, HitAlpha = 0.0f, DownAlpha = 0.0f;
    float HeadHitAlpha = 0.0f;          // 머리는 몸보다 조금 늦게 꺾인다 (채찍질)
    float HitAmplitude = 1.0f;          // 피격마다 0.85~1.15 랜덤 배율
    float HitSide = 1.0f;               // 맞은 쪽 (+1: 오른쪽에서 밀림, -1: 왼쪽)
    int HitVariant = HitRecoil, LastHitVariant = -1;
    uint32 HitSeed = 0x9E3779B9u;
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
    float DropFall = 0.0f, DropHero = 0.0f, DropFallTarget = 0.0f, DropHeroTarget = 0.0f, HeroTime = 10.0f;
    float StunTime = 0.0f, StunDuration = 0.0f, StunRecover = 0.45f, StunJoltTime = 10.0f, StunSide = 1.0f;
};
