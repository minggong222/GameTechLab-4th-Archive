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
    void PopupFor(const UMechaDamageReceiverComponent& R,const FMechaHit& Hit,bool bScriptOwned)
    {
        auto* M=Cast<AMechaCharacter>(Hit.Attacker);
        if(!M||!R.GetOwner())return;
        // Lua(GAS) 적은 실제로 깎인 체력을 Combat.ApplyDamage가 띄운다. C++ 체력만 쓰는 대상은 여기서 띄운다
        if(!bScriptOwned)M->GetMechaCombat()->AddDamagePopup(Hit.Position,Hit.Damage,Hit.bStrongFeedback);
        // 근접·돌진베기 타격 이펙트 (검기는 UpdateWaves가 직접 재생)
        if(!Hit.bRanged)M->GetMechaCombat()->PlayWaveImpact(Hit.Position,Hit.bStrongFeedback?2:1,R.GetOwner()->HasTag("Boss"));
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
        LastDamage=Hit.Damage;LastPosition=Hit.Position;LastDirection=Hit.Direction;Flash=.18f;++HitCount;PopupFor(*this,Hit,true);
        return true;
    }
    LastDamage=Hit.Damage;LastPosition=Hit.Position;LastDirection=Hit.Direction;Flash=.18f;++HitCount;PopupFor(*this,Hit,false);
    const float Before=Health;
    if(!bInvincible)Health=std::max(GetMinimumHealthAfterHit(),Health-Hit.Damage);
    if(Health<Before)LastHitOutcome=Health<=0?EMechaHitOutcome::Kill:EMechaHitOutcome::Damage;
    FeedbackFor(Hit,LastHitOutcome);
    if(bKnockback && GetOwner() && GetOwner()->GetRootComponent())
        GetOwner()->GetRootComponent()->SetWorldLocation(GetOwner()->GetActorLocation()+Hit.Direction*.25f,false);
    KRS_LOG(Info,"[MechaHit] id={} target={} damage={} health={} count={}",Hit.AttackId,GetOwner()->GetName(),Hit.Damage,Health,HitCount);
    return true;
}
