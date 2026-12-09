#pragma once
#include "ActorComponent.h"
#include "UI/MechaHUDSettings.h"
#include "MechaCombatComponent.generated.h"
class AMechaCharacter;
class UMechaDamageReceiverComponent;
class UStaticMeshComponent;
class FLineBatcher;
class UAudioComponent;
class UParticleSystemComponent;
struct FLinearColor;
struct FMechaBladeSegment { FVector Base,Tip; };
enum class EMechaFeedback { None,Blocked,Hit,StrongHit,Kill };
UCLASS()
class UMechaCombatComponent : public UActorComponent
{
    GENERATED_BODY()
public:
    virtual void BeginPlay() override;

    // Proposed defaults; designer-editable independently of melee tuning.
    UPROPERTY(EditAnywhere)
    float ChargeStage2Time=.8f;
    UPROPERTY(EditAnywhere)
    float ChargeStage3Time=1.8f;
    UPROPERTY(EditAnywhere)
    float ChargeMoveScale=.7f;
    UPROPERTY(EditAnywhere)
    float ChargeCooldown=4.f;
    UPROPERTY(EditAnywhere)
    float ChargeEvadeCooldown=.5f;
    UPROPERTY(EditAnywhere)
    float ChargeHitCooldown=1.f;
    UPROPERTY(EditAnywhere)
    float ChargeReleaseWindup=.15f;
    UPROPERTY(EditAnywhere)
    float ChargeRecovery=.3f;
    UPROPERTY(EditAnywhere)
    float ChargeDamage=25.f;
    UPROPERTY(EditAnywhere)
    float ChargeRange=12.f;
    UPROPERTY(EditAnywhere)
    float ChargeRadius=.65f;
    UPROPERTY(EditAnywhere)
    float ChargeWaveSpeed=24.f;
    UPROPERTY(EditAnywhere)
    float ChargeHoldTime=12.f/60.f;
    UPROPERTY(EditAnywhere)
    float ChargeSwayDegrees=.6f;
    UPROPERTY(EditAnywhere)
    float ChargeRangedHitWindow=.15f;
    UPROPERTY(EditAnywhere)
    FVector ChargeDamageScales=FVector(1,1.8f,3);
    UPROPERTY(EditAnywhere)
    FVector ChargeRangeScales=FVector(1,1.4f,1.8f);
    UPROPERTY(EditAnywhere)
    FVector ChargeSizeScales=FVector(1,1.5f,2.2f);
    // X/Y limit stages 1/2. Z is ignored: stage 3 always pierces unlimited enemies.
    UPROPERTY(EditAnywhere)
    FVector ChargeTargetLimits=FVector(1,3,0);
    UPROPERTY(EditAnywhere)
    float SwordTrailLifetime=.18f;
    UPROPERTY(EditAnywhere)
    float FullChargeTrailLifetime=.24f;
    UPROPERTY(EditAnywhere)
    float DashWindup=.35f;
    UPROPERTY(EditAnywhere)
    float DashDuration=.32f;
    UPROPERTY(EditAnywhere)
    float DashRecovery=.35f;
    UPROPERTY(EditAnywhere)
    float DashDistance=24;
    UPROPERTY(EditAnywhere)
    float DashWidth=7;
    UPROPERTY(EditAnywhere)
    float DashDamageScale=2;
    UPROPERTY(EditAnywhere)
    float DashCooldown=8;
    UPROPERTY(EditAnywhere)
    float DashSparkSpacing=.2f;
    UPROPERTY(EditAnywhere)
    int DashSparksPerSample=2;
    UPROPERTY(EditAnywhere)
    int DashEndSparkCount=18;
    bool RequestDashSlash();
    bool CanStartDashSlash() const;
    bool CanStartCharge() const;
    void RecordHitFeedback(EMechaFeedback Kind);
    // 보스 피격 데미지 숫자 (HUD가 월드 위치를 투영해 그린다)
    struct FDamagePopup { FVector Position; float Damage=0,Age=0,OffsetX=0; bool bStrong=false; };
    void AddDamagePopup(const FVector& Position,float Damage,bool bStrong);
    const TArray<FDamagePopup>& GetDamagePopups() const { return DamagePopups; }
    static constexpr float DamagePopupLife=.95f;
    // 타격 이펙트 (스파크 + 섬광 스프라이트). Stage 1~3이 크기를 정한다
    void PlayWaveImpact(const FVector& Position,int Stage,bool bBoss);
    void UpdateHitFeedback(float DT);
    void ClearHitFeedback();
    EMechaFeedback GetHitFeedback() const { return Feedback; }
    float GetHitFeedbackRemaining() const { return FeedbackRemaining; }
    float GetRingEmphasisRemaining() const { return RingEmphasisRemaining; }
    int GetHitSoundCount() const { return HitSoundCount; }
    int GetKillSoundCount() const { return KillSoundCount; }
    const FMechaHUDSettings& GetHUDSettings() const { return HUDSettings; }
    void AdvanceDash(float DT);
    bool IsDashSkill() const { return DashPhase!=0; }
    bool IsDashTravel() const { return DashPhase==2; }
    int GetDashPhase() const { return DashPhase; }
    float GetDashCooldown() const { return DashCooldownLeft; }
    FVector GetDashDirection() const { return DashDirection; }
    void DebugResetDashCooldown() { DashCooldownLeft=0; }
    void NotifyDashHit();
    FVector GetChargeAimDirection() const;
    FVector GetChargeAimPoint() const;
    FVector GetLastWaveDirection() const { return LastWaveDirection; }
    FVector GetLastWavePosition() const;
    int GetDashRibbonParticles() const;
    int GetSwordTrailParticles() const;
    int GetSwordTrailSamples() const { return SwordTrailSamples; }
    // 손(AR_RightHand) 로컬 공간에서 칼날이 뻗는 방향 (손잡이 → 칼끝). 스킬 동작이 칼 방향을 잡을 때 쓴다. 칼이 없으면 0
    FVector GetBladeAxisInHand() const;
    // 손 로컬 공간에서 칼날 폭 방향 (날이 서 있는 쪽). 이 방향으로 휘둘러야 옆면이 아니라 날로 벤다. 칼이 없으면 0
    FVector GetBladeEdgeInHand() const;
    // 스킬 동작이 베는 동안 칼을 따라 그리는 검 궤적의 수명 (초)
    float SkillTrailLifetime=.22f;
    FVector GetSwordTrailColor() const { return SwordTrailColor; }
    FVector GetDashSparkStats() const;
    float GetDashSparkMaxGap() const { return DashSparkMaxGap; }
    void SetChargeHeld(bool Held);
    void SetChargeHardwareHeld(bool Held) { if(!bScriptChargeInput)SetChargeHeld(Held); }
    void SetChargeScriptHeld(bool Held) { bScriptChargeInput=true;SetChargeHeld(Held); }
    void ClearChargeScriptInput() { bScriptChargeInput=false;SetChargeHeld(false); }
    void NotifyChargeHit(bool Ranged);
    bool IsCharging() const { return bCharging; }
    bool IsChargeSkill() const { return bCharging || bChargeSlash; }
    float GetChargeTime() const { return ChargeTime; }
    int GetChargeStage() const { return ChargeStage; }
    float GetChargeCooldown() const { return ChargeCooldownLeft; }
    float GetChargeProgress() const;
    FVector GetChargeColor() const;
    void DebugResetChargeCooldown() { ChargeCooldownLeft=0; }
    // 플레이어가 조종 중이고 퀵모드(DropZoneQuickMode)가 켜져 있으면 true. 스킬 재사용 대기시간을 없앤다.
    bool IsQuickModePlayer() const;
    void DebugChargeHit(bool Ranged) { NotifyChargeHit(Ranged); }
    bool RequestAttack();
    void SetTiming(float W, float A, float R);
    float MapAnimationTime(int Index, float Time) const;
    float GetChainTime() const;
    bool WillContinue() const { return !IsDashSkill() && !IsChargeSkill() && (bAttackHeld || (bQueued && Combo < 3)); }
    float GetRecoveryRate() const { return 1.0f / TimingScale.Z; }
    bool HasCalibratedGrip() const { return bCalibratedGrip; }
    void SetAttackHeld(bool Held);
    bool IsAttackHeld() const { return bAttackHeld; }
    bool HasWeapon() const { return Weapon!=nullptr; }
    FVector GetGripWorld() const;
    float GetGripError() const { return (GetGripWorld()-PreviousHand).Size(); }
    float GetTipError() const;
    float GetSampledBladeError() const { return SampledBladeError; }
    bool IsBladeActive() const { return !IsDashSkill() && IsAttacking() && Elapsed >= Windup && Elapsed < Windup + Active; }
    FVector GetBladeTipWorld() const { return LastTip; }
    void Update(float DT);
    void UpdateBlade(float DT);
    void Cancel(const FString& Reason,bool bClearSwordTrail=true);
    bool IsAttacking() const {return Combo>0;}
    bool CanEvade() const {return IsDashSkill()?(DashPhase==1||(DashPhase==3&&DashPhaseTime>=std::max(0.f,DashRecovery-.15f))):(bCharging || !IsAttacking() || Elapsed>=Windup+Active);}
    void DrawDebug(FLineBatcher& Batch) const;
    TArray<FString> GetDebugRows() const;
    void ResetTargets();
    void SpawnTargets(int Preset);
    void ToggleInvincible();
    void ToggleKnockback();
    TArray<UMechaDamageReceiverComponent*> Targets() const;
    float GetSwing() const;
    UPROPERTY(EditAnywhere)
    float Windup=15.0f/60.0f;
    UPROPERTY(EditAnywhere)
    float Active=9.0f/60.0f;
    UPROPERTY(EditAnywhere)
    float Recovery=35.0f/60.0f;
    UPROPERTY(EditAnywhere)
    float Damage=25;
    UPROPERTY(EditAnywhere)
    float ApproachDistance=2;
    UPROPERTY(EditAnywhere)
    float AssistAngle=18;
    UPROPERTY(EditAnywhere)
    float BladeRadius=.25f;
    UPROPERTY(EditAnywhere)
    float BladeLength=3;
    // 근접 공격이 닿는 거리 배율. 칼 메시는 BladeLength 그대로 두고, 판정과 검기(궤적 이펙트)만 칼날 길이의 이 배율까지 칼끝 너머로 늘린다
    // (보이는 검기 = 맞는 범위). 1이면 칼날만큼
    UPROPERTY(EditAnywhere, meta=(ClampMin=1.0, ClampMax=3.0, Delta=0.05))
    float SlashReachScale=2.1f;
    UPROPERTY(EditAnywhere)
    FVector GripOffset=FVector::ZeroVector;
    bool bDrawDebug=true;
    int Combo=0,HitCount=0,DuplicateCount=0;
    float Elapsed=0,AttackYaw=0,ApproachLeft=0;
    uint64 AttackId=0;
    bool bQueued=false;
    FString Message="대기";
private:
    FMechaHUDSettings HUDSettings;
    EMechaFeedback Feedback=EMechaFeedback::None,PendingSound=EMechaFeedback::None;
    float FeedbackRemaining=0,RingEmphasisRemaining=0,FeedbackMergeLeft=0,HitSoundLeft=0,KillSoundLeft=0;
    bool bFeedbackRefreshed=false,bRingRefreshed=false;
    int HitSoundCount=0,KillSoundCount=0;
    UAudioComponent* KillAudio=nullptr;
    void UpdateCharge(float DT);
    void EndDashTravel();
    void EmitDashSparks(const FVector& Start,const FVector& End);
    void SpawnDashSparksAt(const FVector& Position);
    void HitDashSegment(const FVector& Start,const FVector& End);
    int DashPhase=0;
    float DashPhaseTime=0,DashCooldownLeft=0;
    FVector DashDirection,LastWaveDirection;
    UParticleSystemComponent* DashRibbon=nullptr;
    UParticleSystemComponent* DashBladeRibbon=nullptr;
    UAudioComponent* DashAudio=nullptr;
    UParticleSystemComponent* DashSparks=nullptr;
    UParticleSystemComponent* DashEndSparks=nullptr;
    float DashSparkCarry=0,DashSparkMaxGap=0;
    FVector DashLastSparkPosition;
    int DashSparkSamples=0,DashEndSparksSpawned=0;
    void RefreshChargeEffect();
    void UpdateWaves(float DT);
    void FireChargeWave();
    TArray<UParticleSystemComponent*> ImpactFX;
    TArray<FDamagePopup> DamagePopups;
    uint32 DamagePopupSeed=1;
    int ImpactFXNext=0;
    void AddSwordTrailSample(const FVector& Base, const FVector& Tip, float Age, float Life,
        const FLinearColor& Color, bool bNewTrail);
    void StopCharge(const FString& Reason,float Cooldown);
    struct FChargeWave
    {
        FVector Position,Direction;
        float Remaining=0,Radius=0,Damage=0,Speed=0;
        FVector VisualRotation;
        // 두께용 레이어: 진행 방향 축(좌우)을 기준으로 살짝 기울인 판들
        FVector LayerRotations[5];
        float AfterimageDistance=0;
        int Limit=0;
        bool bUnlimitedPiercing=false;
        bool bStrongFeedback=false;
        bool bImpactPlayed=false;
        int Stage=1;
        uint64 Id=0;
        TArray<AActor*> Hit;
        UParticleSystemComponent* Effect=nullptr;
    };
    TArray<FChargeWave> Waves;
    UParticleSystemComponent* ChargeGlow=nullptr;
    UParticleSystemComponent* ChargeSparks=nullptr;
    UParticleSystemComponent* SwordTrail=nullptr;
    uint64 SwordTrailAttackId=0;
    int SwordTrailSamples=0;
    float SwordTrailLastTime=-1;
    FVector SwordTrailColor;
    TArray<FVector> BladeOutline;
    UAudioComponent* ChargeAudio=nullptr;
    UAudioComponent* ChargeStageAudio=nullptr;
    bool bScriptChargeInput=false;
    bool bCharging=false,bChargeSlash=false,bChargeHeld=false,bChargeNeedsRelease=true,bChargeFired=false;
    float ChargeReleaseStart=0,ChargeTime=0,ChargeCooldownLeft=0,ChargeHitWindowLeft=0;
    int ChargeStage=1,ChargeRangedHits=0;
    bool Start(int Index);
    float GetSwingAtTime(float Time) const;
    bool Visible(AActor* Target,const FVector& Point) const;
    AMechaCharacter* Robot() const;
    UStaticMeshComponent* Weapon=nullptr;
    UAudioComponent* SlashAudio=nullptr;
    UAudioComponent* ImpactAudio=nullptr;
    TArray<AActor*> HitActors;
    TArray<FMechaBladeSegment> Trail;
    FVector LastBase,LastTip,PreviousHand,WeaponBase,BladeLocalStart,BladeLocalTip;
    bool bAttackHeld=false,bRequireRelease=false;
    FQuat WeaponCorrection=FQuat::Identity();
    FQuat HandToBlade=FQuat::Identity();
    FTransform PreviousMeshWorld;
    float SampledBladeError=0;
    float WeaponNativeLength=1;
    FVector TimingScale=FVector(1,1,1);
    FVector GripPoint;
    float ClockCarry=0;
    bool bCalibratedGrip=false;
    float FrameStartTime=0;
    bool bHasHand=false;
    bool bHadBlade=false,bWasActive=false;
};
