#pragma once
#include "GameFramework/Actor.h"
#include "MechaBarrier.generated.h"
class AMechaCharacter;
class UStaticMeshComponent;
class UBillboardComponent;
class UTextRenderComponent;
class UMaterialInstanceDynamic;
struct FMechaHit;
struct FHitResult;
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
    bool Initialize(AMechaCharacter* Owner,float InRadius,float Maximum,float Lifetime,bool bSphere=false);
    virtual void Tick(float DT) override;
    virtual void EndPlay() override;
    bool IsDeployed() const { return bOperational && Health>0 && Remaining>0; }
    bool IsSphere() const { return bFullSphere; }
    AMechaCharacter* GetDeployer() const { return Deployer; }
    bool Contains(const FVector& Point) const;
    FVector SurfacePoint(const FVector& From) const;
    FVector ApproachPoint(AActor* Enemy,float Clearance) const;
    float DistanceToBody(AActor* Actor) const;
    bool OverlapsAttack(const FVector& Center,float AttackRadius,float HalfHeight) const;
    static AMechaBarrier* FindProtecting(AActor* Target,AActor* Attacker);
    // Shared by swept character movement and scripted root-location changes.
    static bool SweepEnemy(AActor* Enemy,const FVector& Start,const FVector& End,FHitResult& Hit);
    static FVector ConstrainEnemyLocation(AActor* Enemy,const FVector& Start,const FVector& End);
    float GetHealth() const { return Health; }
    float GetMaximum() const { return MaxHealth; }
    float GetRemaining() const { return Remaining; }
    float GetRadius() const { return Radius; }
    void Collapse();
    bool Intersect(const FVector& Start,const FVector& End,float& Fraction) const;
    bool Absorb(const FMechaHit& Hit);
    // Query first, then absorb only the nearest surface. Friendly owner attacks pass through.
    static AMechaBarrier* Trace(UWorld* World,const FVector& Start,const FVector& End,AActor* Attacker,float& Fraction);
    // EMP affects deployed fields independently of their owner's location or immunity.
    static int DisruptInRadius(UWorld* World,const FVector& Center,float InRadius);
private:
    void UpdateDisplay();
    float BodyDistance(AActor* Actor,const FVector& Location) const;
    bool ClearInterior();
    AMechaCharacter* Deployer=nullptr;
    UStaticMeshComponent* Dome=nullptr;
    UBillboardComponent* Background=nullptr;
    UBillboardComponent* Fill=nullptr;
    UTextRenderComponent* Label=nullptr;
    UMaterialInstanceDynamic* DomeMaterial=nullptr;
    UMaterialInstanceDynamic* SeamMaterial=nullptr;
    bool bFullSphere=false,bOperational=false;
    float Radius=6,Health=600,MaxHealth=600,Remaining=8,Flash=0;
    struct FAbsorbedAttack { AActor* Attacker; uint64 Id; };
    TArray<FAbsorbedAttack> Absorbed;
};
