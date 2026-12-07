#include "EnginePCH.h"
#include "MechaEnergyComponent.h"
#include "Engine/GameInstance.h"
#include "Engine/GameplayStatics.h"
#include "Engine/World.h"
#include "GameFramework/Pawn.h"
#include "GameFramework/PlayerController.h"
#include <algorithm>
#include <cmath>
bool UMechaEnergyComponent::Configure(float Max,float Quick,float Rise,float Assault,float Ground,float Air,float Delay)
{
    for (float V : {Max,Quick,Rise,Assault,Ground,Air,Delay}) if (!std::isfinite(V) || V<0) return false;
    if (Max<=0 || Quick>Max) return false;
    Maximum=Max;Current=std::min(Current,Maximum);QuickCost=Quick;RiseCost=Rise;AssaultCost=Assault;
    GroundRecovery=Ground;AirRecovery=Air;RecoveryDelay=Delay;return true;
}
bool UMechaEnergyComponent::ConfigureBoostCosts(float StartCost, float EmptyDelay)
{
    if (!std::isfinite(StartCost) || !std::isfinite(EmptyDelay) || StartCost < 0.0f || StartCost > Maximum || EmptyDelay < -1.0f)
        return false;
    AssaultStartCost = StartCost;
    EmptyRecoveryDelay = EmptyDelay;
    return true;
}

bool UMechaEnergyComponent::HasQuickModeEnergy() const
{
    UWorld* World = GetWorld();
    const APlayerController* Controller = World ? World->GetPlayerController() : nullptr;
    if (!Controller || Controller->GetPawn() != GetOwner()) return false;
    const UGameInstance* Game = UGameplayStatics::GetGameInstance(World);
    return Game && Game->GetValue("DropZoneQuickMode", 0.0) >= 1.0;
}

bool UMechaEnergyComponent::CanConsume(float Amount) const
{
    return HasQuickModeEnergy() || (!bEmpDisabled && (bInfinite || Current >= Amount));
}

void UMechaEnergyComponent::Drain()
{
    if (HasQuickModeEnergy()) return;
    Current = 0.0f;
    RechargeWait = RecoveryDelay;
    bSpent = true;
}

bool UMechaEnergyComponent::TryConsume(float Amount)
{
    if (!std::isfinite(Amount) || Amount < 0.0f) return false;
    if (HasQuickModeEnergy()) return true;
    if (bEmpDisabled || (!bInfinite && Current < Amount)) return false;
    if (Amount > 0.0f)
    {
        if (!bInfinite) Current = std::max(0.0f, Current - Amount);
        bSpent = true;
        RechargeWait = Current <= 0.0f && EmptyRecoveryDelay >= 0.0f ? EmptyRecoveryDelay : RecoveryDelay;
    }
    return true;
}
void UMechaEnergyComponent::UpdateEnergy(float DT,bool Ground)
{
    if (DT<=0 || !std::isfinite(DT)) return;
    if (HasQuickModeEnergy())
    {
        Refill();
        bSpent = false;
        return;
    }
    if (bEmpDisabled) { Current=0; return; }
    if (bSpent) { bSpent=false;return; }
    const float RecoveryTime=std::max(0.0f,DT-RechargeWait);
    RechargeWait=std::max(0.0f,RechargeWait-DT);
    Current=std::min(Maximum,Current+RecoveryTime*(Ground?GroundRecovery:AirRecovery));
}
