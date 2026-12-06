#include "EnginePCH.h"
#include "MechaHealthComponent.h"
#include "MechaCombatComponent.h"
#include "Gameplay/Actor/MechaCharacter.h"
#include "Engine/GameInstance.h"
#include "Engine/GameplayStatics.h"
#include "Engine/World.h"
#include "GameFramework/Pawn.h"
#include "GameFramework/PlayerController.h"
#include <algorithm>
#include <cmath>
UMechaHealthComponent::UMechaHealthComponent()
{
    MaxHealth=Health=1000;HurtRadius=.85f;HurtHalfHeight=2;
}
bool UMechaHealthComponent::Configure(float Maximum)
{
    if(!std::isfinite(Maximum)||Maximum<=0)return false;
    const float Ratio=MaxHealth>0?Health/MaxHealth:0;
    MaxHealth=Maximum;Health=std::clamp(Ratio,0.0f,1.0f)*Maximum;return true;
}
bool UMechaHealthComponent::Repair(float Amount)
{
    if(IsDestroyed()||!std::isfinite(Amount)||Amount<=0)return false;
    Health=std::min(MaxHealth,Health+Amount);return true;
}
bool UMechaHealthComponent::ReceiveHit(const FMechaHit& Hit)
{
    if(!Super::ReceiveHit(Hit))return false;
    UWorld* World = GetWorld();
    const UGameInstance* Game = UGameplayStatics::GetGameInstance(World);
    APlayerController* Controller = World ? World->GetPlayerController() : nullptr;
    if (Game && Controller && Controller->GetPawn() == GetOwner()
        && Game->GetValue("DropZoneQuickMode", 0.0) >= 1.0)
    {
        Health = std::max(1.0f, Health);
    }
    if(auto* M=Cast<AMechaCharacter>(GetOwner())){M->GetMechaCombat()->NotifyChargeHit(Hit.bRanged);M->GetMechaCombat()->NotifyDashHit();}
    if(IsDestroyed())
    {
        if(auto* M=Cast<AMechaCharacter>(GetOwner()))M->HandleMechaDestroyed();
        OnMechaDestroyed.Broadcast();
    }
    return true;
}
