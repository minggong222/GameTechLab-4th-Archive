#pragma once
#include "GameFramework/Actor.h"
#include "MechaBarrier.generated.h"
class AMechaCharacter;
class UStaticMeshComponent;
class UBillboardComponent;
class UTextRenderComponent;
class UMaterialInstanceDynamic;
struct FMechaHit;
// Shared procedural geometry/material. Each actor owns its dynamic color instance.
class UStaticMesh;
class UMaterial;
namespace BarrierVisual { UStaticMesh* BarrierMesh(); UMaterial* BarrierMaterial(); }
UCLASS()
class AMechaBarrier : public AActor
{
    GENERATED_BODY()
public:
    AMechaBarrier();
    void Initialize(AMechaCharacter* Owner,float InRadius,float Maximum,float Lifetime);
    virtual void Tick(float DT) override;
    virtual void EndPlay() override;
    bool IsDeployed() const { return Health>0 && Remaining>0; }
    float GetHealth() const { return Health; }
    float GetMaximum() const { return MaxHealth; }
    float GetRemaining() const { return Remaining; }
    float GetRadius() const { return Radius; }
    void Collapse();
    bool Intersect(const FVector& Start,const FVector& End,float& Fraction) const;
    bool Absorb(const FMechaHit& Hit);
    // Query first, then absorb only the nearest surface. Friendly owner attacks pass through.
    static AMechaBarrier* Trace(UWorld* World,const FVector& Start,const FVector& End,AActor* Attacker,float& Fraction);
private:
    void UpdateDisplay();
    AMechaCharacter* Deployer=nullptr;
    UStaticMeshComponent* Dome=nullptr;
    UBillboardComponent* Background=nullptr;
    UBillboardComponent* Fill=nullptr;
    UTextRenderComponent* Label=nullptr;
    UMaterialInstanceDynamic* DomeMaterial=nullptr;
    float Radius=6,Health=600,MaxHealth=600,Remaining=8,Flash=0;
    struct FAbsorbedAttack { AActor* Attacker; uint64 Id; };
    TArray<FAbsorbedAttack> Absorbed;
};
