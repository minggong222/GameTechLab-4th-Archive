#pragma once
#include "ActorComponent.h"
#include "MechaCombatComponent.generated.h"
class AMechaCharacter;
class UMechaDamageReceiverComponent;
class UStaticMeshComponent;
class FLineBatcher;
class UAudioComponent;
struct FMechaBladeSegment { FVector Base,Tip; };
UCLASS()
class UMechaCombatComponent : public UActorComponent
{
    GENERATED_BODY()
public:
    virtual void BeginPlay() override;
    bool RequestAttack();
    void SetAttackHeld(bool Held);
    bool IsAttackHeld() const { return bAttackHeld; }
    bool HasWeapon() const { return Weapon!=nullptr; }
    FVector GetGripWorld() const;
    float GetGripError() const { return (GetGripWorld()-PreviousHand).Size(); }
    float GetTipError() const;
    FVector GetBladeTipWorld() const { return LastTip; }
    void Update(float DT);
    void UpdateBlade(float DT);
    void Cancel(const FString& Reason);
    bool IsAttacking() const {return Combo>0;}
    bool CanEvade() const {return !IsAttacking() || Elapsed>=Windup+Active;}
    void DrawDebug(FLineBatcher& Batch) const;
    TArray<FString> GetDebugRows() const;
    void ResetTargets();
    void SpawnTargets(int Preset);
    void ToggleInvincible();
    void ToggleKnockback();
    TArray<UMechaDamageReceiverComponent*> Targets() const;
    float GetSwing() const;
    UPROPERTY(EditAnywhere)
    float Windup=.20f;
    UPROPERTY(EditAnywhere)
    float Active=.22f;
    UPROPERTY(EditAnywhere)
    float Recovery=.30f;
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
    bool Start(int Index);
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
    float WeaponNativeLength=1;
    float FrameStartTime=0;
    bool bHasHand=false;
    bool bHadBlade=false,bWasActive=false;
};
