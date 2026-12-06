#pragma once
#include "ActorComponent.h"
#include <functional>
#include "MechaDamageReceiverComponent.generated.h"
struct FMechaHit
{
    AActor* Attacker=nullptr;
    float Damage=0;
    FVector Position, Direction;
    FVector Origin;
    bool bHasOrigin=false;
    bool bRanged=false; // Melee is the default; projectiles explicitly opt in.
    bool bStrongFeedback=false; // Captured by the attack, including waves still in flight.
    uint64 AttackId=0;
};
enum class EMechaHitOutcome { None,Blocked,Damage,Kill };
UCLASS()
class UMechaDamageReceiverComponent : public UActorComponent
{
    GENERATED_BODY()
public:
    UPROPERTY(EditAnywhere)
    float MaxHealth=100;
    UPROPERTY(EditAnywhere)
    bool bLockOnTarget=true;
    UPROPERTY(EditAnywhere)
    FVector LockOnOffset=FVector(0,0,.5f);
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
    // true면 자체 Health를 깎지 않고 ScriptHitHandler로 넘긴다 (Lua GAS로 체력을 세는 적: 주인 스크립트의 OnMechaHit).
    // Health는 표적 여부로만 쓴다: MaxHealth면 맞을 수 있고, 0이면(주인이 죽음) 메카가 겨누지도 맞히지도 않는다.
    bool bForwardToScript=false;
    // Optional second OnMechaHit return describes actual health loss, independently of acceptance.
    EMechaHitOutcome LastHitOutcome=EMechaHitOutcome::None;
    // Lua 바인딩이 등록한다. 피해가 실제로 들어갔으면 true
    static std::function<bool(UMechaDamageReceiverComponent&,const FMechaHit&)> ScriptHitHandler;
    FVector LastPosition,LastDirection;
protected:
    virtual float GetMinimumHealthAfterHit() const { return 0.0f; }
};
