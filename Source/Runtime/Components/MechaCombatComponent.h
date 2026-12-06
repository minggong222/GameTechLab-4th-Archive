#pragma once
#include "ActorComponent.h"
#include "MechaCombatComponent.generated.h"
class AMechaCharacter;
class UMechaDamageReceiverComponent;
class UStaticMeshComponent;
class FLineBatcher;
class UAudioComponent;
class UParticleSystemComponent;
struct FMechaBladeSegment { FVector Base,Tip; };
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
    UPROPERTY(EditAnywhere)
    FVector ChargeTargetLimits=FVector(1,3,5);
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
    void DebugChargeHit(bool Ranged) { NotifyChargeHit(Ranged); }
    bool RequestAttack();
    void SetTiming(float W, float A, float R);
    float MapAnimationTime(int Index, float Time) const;
    float GetChainTime() const;
    bool WillContinue() const { return !IsChargeSkill() && (bAttackHeld || (bQueued && Combo < 3)); }
    float GetRecoveryRate() const { return 1.0f / TimingScale.Z; }
    bool HasCalibratedGrip() const { return bCalibratedGrip; }
    void SetAttackHeld(bool Held);
    bool IsAttackHeld() const { return bAttackHeld; }
    bool HasWeapon() const { return Weapon!=nullptr; }
    FVector GetGripWorld() const;
    float GetGripError() const { return (GetGripWorld()-PreviousHand).Size(); }
    float GetTipError() const;
    float GetSampledBladeError() const { return SampledBladeError; }
    bool IsBladeActive() const { return IsAttacking() && Elapsed >= Windup && Elapsed < Windup + Active; }
    FVector GetBladeTipWorld() const { return LastTip; }
    void Update(float DT);
    void UpdateBlade(float DT);
    void Cancel(const FString& Reason);
    bool IsAttacking() const {return Combo>0;}
    bool CanEvade() const {return bCharging || !IsAttacking() || Elapsed>=Windup+Active;}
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
    UPROPERTY(EditAnywhere)
    FVector GripOffset=FVector::ZeroVector;
    bool bDrawDebug=true;
    int Combo=0,HitCount=0,DuplicateCount=0;
    float Elapsed=0,AttackYaw=0,ApproachLeft=0;
    uint64 AttackId=0;
    bool bQueued=false;
    FString Message="대기";
private:
    void UpdateCharge(float DT);
    void RefreshChargeEffect();
    void UpdateWaves(float DT);
    void FireChargeWave();
    void StopCharge(const FString& Reason,float Cooldown);
    struct FChargeWave
    {
        FVector Position,Direction;
        float Remaining=0,Radius=0,Damage=0,Speed=0;
        int Limit=0;
        uint64 Id=0;
        TArray<AActor*> Hit;
        UParticleSystemComponent* Effect=nullptr;
    };
    TArray<FChargeWave> Waves;
    UParticleSystemComponent* ChargeGlow=nullptr;
    UParticleSystemComponent* ChargeSparks=nullptr;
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
