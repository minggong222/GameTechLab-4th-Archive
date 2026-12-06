#pragma once
#include "GameFramework/Actor.h"
#include "BossShieldDome.generated.h"
class UStaticMeshComponent;
class UTextRenderComponent;
class UMaterialInstanceDynamic;
// Presentation only: BossGolem's ASC owns shield HP, invulnerability and duration.
UCLASS()
class ABossShieldDome : public AActor
{
    GENERATED_BODY()
public:
    ABossShieldDome();
    void UpdateShield(float Radius, float Fraction, float Seconds, bool bHit);
    void FlashShield() { Flash=.18f; }
    void ConfigureCeiling(float Radius);
    virtual void Tick(float DT) override;
private:
    UStaticMeshComponent* Dome=nullptr;
    UTextRenderComponent* Label=nullptr;
    UMaterialInstanceDynamic* Material=nullptr;
    float HealthFraction=1, Flash=0;
    bool bCeiling=false;
};
