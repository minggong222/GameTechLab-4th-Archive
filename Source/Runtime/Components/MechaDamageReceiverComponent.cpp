#include "EnginePCH.h"
#include "MechaDamageReceiverComponent.h"
#include "GameFramework/Actor.h"
#include <algorithm>
#include <cmath>
bool UMechaDamageReceiverComponent::ReceiveHit(const FMechaHit& Hit)
{
    if(Health<=0 || !std::isfinite(Hit.Damage) || Hit.Damage<=0)return false;
    LastDamage=Hit.Damage;LastPosition=Hit.Position;LastDirection=Hit.Direction;Flash=.18f;++HitCount;
    if(!bInvincible)Health=std::max(0.0f,Health-Hit.Damage);
    if(bKnockback && GetOwner() && GetOwner()->GetRootComponent())
        GetOwner()->GetRootComponent()->SetWorldLocation(GetOwner()->GetActorLocation()+Hit.Direction*.25f,false);
    KRS_LOG(Info,"[MechaHit] id={} target={} damage={} health={} count={}",Hit.AttackId,GetOwner()->GetName(),Hit.Damage,Health,HitCount);
    return true;
}
