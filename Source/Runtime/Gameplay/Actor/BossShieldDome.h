#pragma once
#include "GameFramework/Actor.h"
#include "Script/LuaActorRef.h"
#include "BossShieldDome.generated.h"
class UStaticMeshComponent;
class USkeletalMeshComponent;
class UTextRenderComponent;
class UMaterialInstanceDynamic;
// Presentation only: BossGolem's ASC owns shield HP, invulnerability and duration.
// Shield mode: a purple shell that copies the boss's skeletal pose every frame (ConfigureShell).
// Ceiling mode: sagging electric cables + flickering arcs over the arena (ConfigureCeiling, Strike).
UCLASS()
class ABossShieldDome : public AActor
{
    GENERATED_BODY()
public:
    ABossShieldDome();
    void UpdateShield(float Radius, float Fraction, float Seconds, bool bHit);
    void FlashShield() { Flash=.18f; }
    void ConfigureShell(AActor* Boss, const FString& MeshComponentName);
    void ConfigureCeiling(float Radius);
    void Strike(const FVector& WorldTarget);
    virtual void Tick(float DT) override;
private:
    void TickShell(float DT);
    void TickCeiling(float DT);
    USkeletalMeshComponent* ResolveShellSource() const;

    UStaticMeshComponent* Dome=nullptr;
    UTextRenderComponent* Label=nullptr;
    UMaterialInstanceDynamic* Material=nullptr;
    // Shield shell: inner tint (alpha blend) + outer rim glow (additive)
    USkeletalMeshComponent* ShellInner=nullptr;
    USkeletalMeshComponent* ShellOuter=nullptr;
    UMaterialInstanceDynamic* InnerMaterial=nullptr;
    UMaterialInstanceDynamic* OuterMaterial=nullptr;
    FLuaActorRef ShellBoss;
    FString ShellMeshName;
    bool bShell=false;
    // Ceiling electric field
    UStaticMeshComponent* Cables=nullptr;
    UStaticMeshComponent* Arcs=nullptr;
    UStaticMeshComponent* StrikeBolt=nullptr;
    UMaterialInstanceDynamic* CableMaterial=nullptr;
    UMaterialInstanceDynamic* ArcMaterial=nullptr;
    UMaterialInstanceDynamic* StrikeMaterial=nullptr;
    float CeilingRadius=0, ArcClock=0, StrikeTime=0, StrikeLength=1;
    int32 ArcVariant=0;
    uint32 Seed=0x9E3779B9u;

    float HealthFraction=1, Flash=0, Time=0;
    bool bCeiling=false;
};
