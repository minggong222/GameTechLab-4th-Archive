#include "EnginePCH.h"
#include "MechaDamageReceiverComponent.h"
#include "Gameplay/Actor/MechaBarrier.h"
#include "Gameplay/Actor/MechaCharacter.h"
#include "MechaCombatComponent.h"
#include "GameFramework/Actor.h"
#include <algorithm>
#include <cmath>
std::function<bool(UMechaDamageReceiverComponent&,const FMechaHit&)> UMechaDamageReceiverComponent::ScriptHitHandler;
namespace
{
    void FeedbackFor(const FMechaHit& Hit,EMechaHitOutcome Outcome)
    {
        if(auto* M=Cast<AMechaCharacter>(Hit.Attacker))
        {
            const auto Kind=Outcome==EMechaHitOutcome::Kill?EMechaFeedback::Kill:
                Outcome==EMechaHitOutcome::Damage?(Hit.bStrongFeedback?EMechaFeedback::StrongHit:EMechaFeedback::Hit):
                Outcome==EMechaHitOutcome::Blocked?EMechaFeedback::Blocked:EMechaFeedback::None;
            M->GetMechaCombat()->RecordHitFeedback(Kind);
        }
    }
}
bool UMechaDamageReceiverComponent::ReceiveHit(const FMechaHit& Hit)
{
    LastHitOutcome=EMechaHitOutcome::None;
    if(Health<=0 || !std::isfinite(Hit.Damage) || Hit.Damage<=0)return false;
    if(Hit.bHasOrigin)
    {
        float T;if(auto* Barrier=AMechaBarrier::Trace(GetWorld(),Hit.Origin,Hit.Position,Hit.Attacker,T))
            if(Barrier->Absorb(Hit)){LastHitOutcome=EMechaHitOutcome::Blocked;FeedbackFor(Hit,LastHitOutcome);return false;}
    }
    if(bForwardToScript)
    {
        const bool Accepted=ScriptHitHandler&&ScriptHitHandler(*this,Hit);
        FeedbackFor(Hit,LastHitOutcome);
        if(!Accepted)return false;
        LastDamage=Hit.Damage;LastPosition=Hit.Position;LastDirection=Hit.Direction;Flash=.18f;++HitCount;
        return true;
    }
    LastDamage=Hit.Damage;LastPosition=Hit.Position;LastDirection=Hit.Direction;Flash=.18f;++HitCount;
    const float Before=Health;
    if(!bInvincible)Health=std::max(GetMinimumHealthAfterHit(),Health-Hit.Damage);
    if(Health<Before)LastHitOutcome=Health<=0?EMechaHitOutcome::Kill:EMechaHitOutcome::Damage;
    FeedbackFor(Hit,LastHitOutcome);
    if(bKnockback && GetOwner() && GetOwner()->GetRootComponent())
        GetOwner()->GetRootComponent()->SetWorldLocation(GetOwner()->GetActorLocation()+Hit.Direction*.25f,false);
    KRS_LOG(Info,"[MechaHit] id={} target={} damage={} health={} count={}",Hit.AttackId,GetOwner()->GetName(),Hit.Damage,Health,HitCount);
    return true;
}
