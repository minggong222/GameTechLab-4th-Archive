#pragma once
#include "ActorComponent.h"
#include "MechaDamageReceiverComponent.generated.h"
struct FMechaHit
{
    AActor* Attacker=nullptr;
    float Damage=0;
    FVector Position, Direction;
    FVector Origin;
    bool bHasOrigin=false;
    bool bRanged=false; // Melee is the default; projectiles explicitly opt in.
    uint64 AttackId=0;
};
UCLASS()
class UMechaDamageReceiverComponent : public UActorComponent
{
    GENERATED_BODY()
public:
    UPROPERTY(EditAnywhere)
    float MaxHealth=100;
    UPROPERTY(EditAnywhere)
    float HurtRadius=0.6f;
    UPROPERTY(EditAnywhere)
    float HurtHalfHeight=1.2f;
    virtual bool ReceiveHit(const FMechaHit& Hit);
    virtual void BeginPlay() override { Reset(); }
    void Reset() { Health=MaxHealth; HitCount=0; LastDamage=0; Flash=0; }
    float Health=100,LastDamage=0,Flash=0;
    int HitCount=0;
    bool bInvincible=false;
    bool bKnockback=false;
    FVector LastPosition,LastDirection;
};
