#pragma once
#include "MechaDamageReceiverComponent.h"
#include "Core/Delegate/Delegate.h"
#include "MechaHealthComponent.generated.h"
DECLARE_DELEGATE(FOnMechaDestroyedSignature);
UCLASS()
class UMechaHealthComponent : public UMechaDamageReceiverComponent
{
    GENERATED_BODY()
public:
    UMechaHealthComponent();
    virtual bool ReceiveHit(const FMechaHit& Hit) override;
    bool Configure(float Maximum);
    bool Repair(float Amount);
    bool IsDestroyed() const { return Health<=0; }
    FOnMechaDestroyedSignature OnMechaDestroyed;
protected:
    float GetMinimumHealthAfterHit() const override;
};
