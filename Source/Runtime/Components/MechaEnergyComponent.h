#pragma once
#include "ActorComponent.h"
#include "MechaEnergyComponent.generated.h"
UCLASS()
class UMechaEnergyComponent : public UActorComponent
{
    GENERATED_BODY()
public:
    bool Configure(float Max, float Quick, float Rise, float Assault, float Ground, float Air, float Delay);
    bool TryConsume(float Amount);
    bool ConfigureBoostCosts(float StartCost, float EmptyDelay);
    bool CanConsume(float Amount) const { return !bEmpDisabled && (bInfinite || Current >= Amount); }
    void SetEmpDisabled(bool Value) { bEmpDisabled=Value; }
    void Drain() { Current=0; RechargeWait=RecoveryDelay; bSpent=true; }
    void UpdateEnergy(float DeltaTime, bool bGrounded);
    void Refill() { Current=Maximum; RechargeWait=0; }
    void SetInfinite(bool Value) { bInfinite=Value; }
    bool IsInfinite() const { return bInfinite; }
    float GetCurrent() const { return Current; }
    float GetMaximum() const { return Maximum; }
    float GetRechargeWait() const { return RechargeWait; }
    float QuickCost=18, RiseCost=18, AssaultCost=24, AssaultStartCost=0;
private:
    float Maximum=100, Current=100;
    float GroundRecovery=40, AirRecovery=8, RecoveryDelay=1.0f, RechargeWait=0;
    float EmptyRecoveryDelay = -1.0f;
    bool bInfinite=false, bSpent=false, bEmpDisabled=false;
};
