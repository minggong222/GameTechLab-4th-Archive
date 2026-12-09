#include "EnginePCH.h"
#include "MechaBarrier.h"
#include "MechaCharacter.h"
#include "Components/MechaDamageReceiverComponent.h"
#include "Components/CapsuleComponent.h"
#include "GameFramework/Character.h"
#include "Collision/HitResult.h"
#include "Physics/PhysScene.h"
#include "Components/StaticMeshComponent.h"
#include "Components/BillboardComponent.h"
#include "Components/TextRenderComponent.h"
#include "Asset/AssetManager.h"
#include "Render/Mesh.h"
#include "Render/RenderCommand.h"
#include "Render/Material.h"
#include "Render/MaterialInstance.h"
#include "Text/Font.h"
#include "Engine/World.h"
#include "Engine/Level.h"
#include <algorithm>
#include <cmath>
namespace
{
    bool IsEnemy(AActor* A) { return A&&A->GetWorld()&&!A->GetWorld()->IsPendingDestroy(A)&&
        !A->HasTag("Dead")&&(A->HasTag("Enemy")||A->HasTag("Boss")); }
    void BodySize(AActor* A,float& R,float& Spine)
    {
        R=.5f;Spine=0;
        if(auto* C=Cast<ACharacter>(A))if(auto* Capsule=C->GetCapsuleComponent())
        {R=Capsule->GetScaledCapsuleRadius();Spine=std::max(0.f,Capsule->GetScaledCapsuleHalfHeight()-R);}
    }
    UMaterial* HexMaterial(bool Seam)
    {
        const FString Name=Seam?"MechaHexSeamMaterial":"MechaHexPanelMaterial";
        if(auto* M=Cast<UMaterial>(UAssetManager::FindLoadedAsset(Name)))return M;
        auto* M=NewObject<UMaterial>();M->CopySettingsFrom(*UAssetManager::GetAssetByPath<UMaterial>("DefaultMaterial"));
        M->SetBlendState(EBlendState::AlphaBlend);M->ExpressionNodes.Reset();M->ExpressionConnections.Reset();M->OutputNodeId=1;
        FMaterialExpressionNode Out;Out.Id=1;Out.Type=EMaterialExpressionType::MaterialOutput;M->ExpressionNodes.Add(Out);
        FMaterialExpressionNode Color;Color.Id=2;Color.Type=EMaterialExpressionType::VectorParameter;Color.ParameterName="BarrierColor";
        Color.VectorValue=Seam?FVector4(.1f,.8f,1,.45f):FVector4(.05f,.35f,.8f,.09f);M->ExpressionNodes.Add(Color);
        M->ExpressionConnections.Add({2,0,1,0});M->ExpressionConnections.Add({2,0,1,3});
        FMaterialExpressionNode Glow;Glow.Id=3;Glow.Type=EMaterialExpressionType::Constant;Glow.ScalarValue=Seam?2.f:.25f;M->ExpressionNodes.Add(Glow);
        M->ExpressionConnections.Add({3,0,1,4});UAssetManager::Get().RegisterAsset(Name,M);return M;
    }
}
namespace BarrierVisual
{
    UStaticMesh* BarrierMesh()
    {
        if(auto* Existing=UAssetManager::FindLoadedAsset("MechaBarrierDome"))return Cast<UStaticMesh>(Existing);
        auto* Mesh=NewObject<UStaticMesh>();auto& D=Mesh->MeshData;
        constexpr int Rings=16,Sides=64;
        for(int R=0;R<=Rings;++R)for(int S=0;S<=Sides;++S)
        {
            const float A=1.570796327f*R/Rings,B=6.283185307f*S/Sides;
            FVertex V;V.Position=FVector(std::sin(A)*std::cos(B),std::sin(A)*std::sin(B),std::cos(A));
            V.Normal=V.Position;V.UV=FVector2(float(S)/Sides,float(R)/Rings);D.Vertices.Add(V);
        }
        auto Triangle=[&](uint32 A,uint32 B,uint32 C){D.Indices.Add(A);D.Indices.Add(B);D.Indices.Add(C);D.Indices.Add(C);D.Indices.Add(B);D.Indices.Add(A);};
        for(int R=0;R<Rings;++R)for(int S=0;S<Sides;++S)
        {
            const uint32 A=R*(Sides+1)+S,B=A+Sides+1;
            if(R>0)Triangle(A,B,A+1);Triangle(A+1,B,B+1);
        }
        D.AABB.Min=FVector(-1,-1,0);D.AABB.Max=FVector(1,1,1);
        FStaticMaterialSlot Slot;Slot.Name="Barrier";D.MaterialSlots.Add(Slot);
        D.Sections.Add({0,uint32(D.Indices.Num()),0});
        Mesh->VertexBuffer=RenderCommand::CreateStaticVertexBuffer(D.Vertices.GetData(),D.Vertices.Num()*sizeof(FVertex),sizeof(FVertex));
        Mesh->IndexBuffer=RenderCommand::CreateStaticIndexBuffer(D.Indices.GetData(),D.Indices.Num());
        Mesh->RebuildRenderData();UAssetManager::Get().RegisterAsset("MechaBarrierDome",Mesh);return Mesh;
    }
    UMaterial* BarrierMaterial()
    {
        if(auto* Existing=UAssetManager::FindLoadedAsset("MechaBarrierMaterial"))return Cast<UMaterial>(Existing);
        auto* M=NewObject<UMaterial>();M->CopySettingsFrom(*UAssetManager::GetAssetByPath<UMaterial>("DefaultMaterial"));
        M->SetBlendState(EBlendState::AlphaBlend);M->ExpressionNodes.Reset();M->ExpressionConnections.Reset();M->OutputNodeId=1;
        FMaterialExpressionNode Output;Output.Id=1;Output.Type=EMaterialExpressionType::MaterialOutput;M->ExpressionNodes.Add(Output);
        FMaterialExpressionNode Color;Color.Id=2;Color.Type=EMaterialExpressionType::VectorParameter;Color.ParameterName="BarrierColor";Color.VectorValue=FVector4(.12f,.65f,1,.12f);M->ExpressionNodes.Add(Color);
        M->ExpressionConnections.Add({2,0,1,0});
        UAssetManager::Get().RegisterAsset("MechaBarrierMaterial",M);return M;
    }
}
AMechaBarrier::AMechaBarrier()
{
    PrimaryActorTick.bCanEverTick=true;PrimaryActorTick.TickGroup=ETickingGroup::PostPhysics;
    Dome=CreateDefaultSubobject<UStaticMeshComponent>("BarrierDome");Dome->SetupAttachment(GetRootComponent());
    Dome->SetCollisionEnabled(ECollisionEnabled::NoCollision);
    Background=CreateDefaultSubobject<UBillboardComponent>("BarrierBarBackground");Background->SetupAttachment(GetRootComponent());
    Fill=CreateDefaultSubobject<UBillboardComponent>("BarrierBarFill");Fill->SetupAttachment(GetRootComponent());
    for(auto* Bar:{Background,Fill})
    {
        Bar->SetCollisionEnabled(ECollisionEnabled::NoCollision);
        auto* M=NewObject<UMaterial>();M->CopySettingsFrom(*UAssetManager::GetAssetByPath<UMaterial>("BillboardMaterial"));
        M->Textures.Reset();M->Textures.Add(UAssetManager::GetAssetByPath<UTexture2D>("WhiteTexture"));Bar->SetMaterial(0,M);
    }
    Background->SetBillboardTint(FVector4(.015f,.05f,.1f,.85f));Fill->SetBillboardTint(FVector4(.2f,.8f,1,1));
    Label=CreateDefaultSubobject<UTextRenderComponent>("BarrierLabel");Label->SetupAttachment(GetRootComponent());
    Label->SetFont(UAssetManager::GetAssetByPath<UFont>("Engine/Fonts/Pretendard.json"));Label->SetTextSize(.26f);
    SetActorEnableCollision(false);
}
bool AMechaBarrier::Initialize(AMechaCharacter* Owner,float InRadius,float Maximum,float Lifetime,bool bSphere)
{
    Deployer=Owner;Radius=InRadius;Health=MaxHealth=Maximum;Remaining=Lifetime;bFullSphere=bSphere;
    auto* Mesh=UAssetManager::GetAssetByPath<UStaticMesh>(bSphere?"Content/Meshes/MechaBarrier/HexSphere.obj":"Content/Meshes/MechaBarrier/HexDome.obj");
    if(!Mesh||!ClearInterior())return false;
    Dome->SetStaticMesh(Mesh);Dome->SetRelativeScale3D(FVector(Radius,Radius,Radius));Dome->SetCastShadow(false);
    DomeMaterial=UMaterial::CreateDynamicInstance(HexMaterial(false));
    SeamMaterial=UMaterial::CreateDynamicInstance(HexMaterial(true));
    for(int32 I=0;I<Mesh->MeshData.MaterialSlots.Num();++I)
        Dome->SetMaterial(I,Mesh->MeshData.MaterialSlots[I].Name=="Hex1"?SeamMaterial:DomeMaterial);
    bOperational=true;AddTag("MechaBarrier");
    Background->SetRelativeLocation(FVector(0,0,Radius+.55f));Background->SetRelativeScale3D(FVector(1,2.8f,.18f));
    Fill->SetRelativeLocation(FVector(0,0,Radius+.55f));Label->SetRelativeLocation(FVector(0,0,Radius+1.05f));UpdateDisplay();return true;
}
bool AMechaBarrier::Contains(const FVector& P) const
{
    const FVector D=P-GetActorLocation();return IsDeployed()&&(bFullSphere||D.Z>=-.001f)&&D.SizeSquared()<=Radius*Radius;
}
FVector AMechaBarrier::SurfacePoint(const FVector& From) const
{
    FVector D=From-GetActorLocation();if(!bFullSphere)D.Z=std::max(0.f,D.Z);
    if(D.SizeSquared()<1.e-8f)D=FVector(1,0,0);
    return GetActorLocation()+D.GetSafeNormal()*Radius;
}
float AMechaBarrier::BodyDistance(AActor* A,const FVector& P) const
{
    float R,Spine;BodySize(A,R,Spine);const FVector C=GetActorLocation();
    FVector Q(P.X-C.X,P.Y-C.Y,std::clamp(C.Z,P.Z-Spine,P.Z+Spine)-C.Z);
    if(bFullSphere||Q.Z>=0)return Q.Size()-Radius-R;
    const float XY=std::sqrt(Q.X*Q.X+Q.Y*Q.Y),Outside=std::max(0.f,XY-Radius);
    return std::sqrt(Outside*Outside+Q.Z*Q.Z)-R;
}
float AMechaBarrier::DistanceToBody(AActor* A) const {return std::max(0.f,BodyDistance(A,A->GetActorLocation()));}
FVector AMechaBarrier::ApproachPoint(AActor* Enemy,float Clearance) const
{
    float R,Spine;BodySize(Enemy,R,Spine);FVector P=Enemy->GetActorLocation(),C=GetActorLocation();
    const float Z=std::clamp(C.Z,P.Z-Spine,P.Z+Spine)-C.Z,Expanded=Radius+R+std::max(.03f,Clearance);
    FVector Away(P.X-C.X,P.Y-C.Y,0);if(Away.SizeSquared()<.001f)Away=FVector(1,0,0);
    const float Reach=std::sqrt(std::max(0.f,Expanded*Expanded-Z*Z));
    const FVector XY=C+Away.GetSafeNormal()*Reach;return FVector(XY.X,XY.Y,P.Z);
}
bool AMechaBarrier::OverlapsAttack(const FVector& P,float R,float H) const
{
    const FVector C=GetActorLocation();const float Z=std::clamp(C.Z,P.Z-H,P.Z+H)-C.Z;
    if(!bFullSphere&&P.Z+H<C.Z)return false;
    const float XY=std::max(0.f,std::sqrt((P.X-C.X)*(P.X-C.X)+(P.Y-C.Y)*(P.Y-C.Y))-R);
    return XY*XY+Z*Z<=Radius*Radius;
}
AMechaBarrier* AMechaBarrier::FindProtecting(AActor* Target,AActor* Attacker)
{
    if(!Target||!Attacker||Target==Attacker||!Target->GetWorld()||!Cast<AMechaCharacter>(Target))return nullptr;
    float Nearest=1;AMechaBarrier* Found=nullptr;
    for(auto* L:Target->GetWorld()->GetLevels())for(auto* A:L->GetActors())
        if(auto* B=Cast<AMechaBarrier>(A))if(!Target->GetWorld()->IsPendingDestroy(B)&&B->Deployer!=Attacker&&
            B->Contains(Target->GetActorLocation())&&!B->Contains(Attacker->GetActorLocation()))
        {float T;if(B->Intersect(Attacker->GetActorLocation(),Target->GetActorLocation(),T)&&T<=Nearest){Nearest=T;Found=B;}}
    return Found;
}
bool AMechaBarrier::SweepEnemy(AActor* Enemy,const FVector& Start,const FVector& End,FHitResult& Hit)
{
    if(!IsEnemy(Enemy)||(End-Start).SizeSquared()<1.e-12f)return false;
    const FVector Delta=End-Start;float Best=1;AMechaBarrier* Field=nullptr;
    float R,Spine;BodySize(Enemy,R,Spine);
    for(auto* L:Enemy->GetWorld()->GetLevels())for(auto* A:L->GetActors())
        if(auto* B=Cast<AMechaBarrier>(A))if(!Enemy->GetWorld()->IsPendingDestroy(B)&&B->IsDeployed())
        {
            const FVector C=B->GetActorLocation();const float XY=B->Radius+R+.01f,Z=XY+Spine;
            if(std::min(Start.X,End.X)>C.X+XY||std::max(Start.X,End.X)<C.X-XY||
               std::min(Start.Y,End.Y)>C.Y+XY||std::max(Start.Y,End.Y)<C.Y-XY||
               std::min(Start.Z,End.Z)>C.Z+Z||std::max(Start.Z,End.Z)<C.Z-Z)continue;
            const float Initial=B->BodyDistance(Enemy,Start);
            if(Initial<.001f)
            {
                if(B->BodyDistance(Enemy,End)>Initial+.00001f)continue; // Permit depenetration.
                Best=0;Field=B;break;
            }
            // Distance to this convex solid along a segment is convex. Find its minimum,
            // then bisect the first entry; also catches a dash with both endpoints outside.
            float Lo=0,Hi=Best;
            for(int I=0;I<32;++I){const float A0=(2*Lo+Hi)/3,B0=(Lo+2*Hi)/3;
                if(B->BodyDistance(Enemy,Start+Delta*A0)<B->BodyDistance(Enemy,Start+Delta*B0))Hi=B0;else Lo=A0;}
            float T=(Lo+Hi)*.5f;if(B->BodyDistance(Enemy,Start+Delta*T)>.002f)continue;
            Lo=0;Hi=T;for(int I=0;I<24;++I){const float Mid=(Lo+Hi)*.5f;
                if(B->BodyDistance(Enemy,Start+Delta*Mid)>.002f)Lo=Mid;else Hi=Mid;}
            if(Lo<Best){Best=Lo;Field=B;}
        }
    if(!Field)return false;
    Hit=FHitResult(Best);Hit.Init(Start,End);Hit.Time=Best;Hit.bBlockingHit=true;Hit.Location=Start+Delta*Best;
    Hit.ImpactPoint=Field->SurfacePoint(Hit.Location);Hit.Normal=(Hit.Location-Hit.ImpactPoint).GetSafeNormal();
    if(Hit.Normal.SizeSquared()<.01f)Hit.Normal=(Hit.Location-Field->GetActorLocation()).GetSafeNormal();
    Hit.ImpactNormal=Hit.Normal;Hit.Distance=Delta.Size()*Best;Hit.HitComponent=Field->Dome;return true;
}
FVector AMechaBarrier::ConstrainEnemyLocation(AActor* Enemy,const FVector& Start,const FVector& End)
{
    FHitResult Hit;if(SweepEnemy(Enemy,Start,End,Hit))return Hit.Location;return End;
}
bool AMechaBarrier::ClearInterior()
{
    struct FPlacement{AActor* Actor;FVector Position;};TArray<FPlacement> Planned;
    for(auto* L:GetWorld()->GetLevels())for(auto* A:L->GetActors())if(IsEnemy(A)&&BodyDistance(A,A->GetActorLocation())<-.001f)
    {
        float R,Spine;BodySize(A,R,Spine);const FVector Start=A->GetActorLocation();bool Found=false;
        const FVector Away=Start-GetActorLocation();const float Base=std::atan2(Away.Y,Away.X);
        for(int I=0;I<32&&!Found;++I)
        {
            const float Angle=Base+(I%2?-1.f:1.f)*((I+1)/2)*.19634954f;
            const float Z=std::clamp(GetActorLocation().Z,Start.Z-Spine,Start.Z+Spine)-GetActorLocation().Z;
            const float Expanded=Radius+R+.08f,Reach=std::sqrt(std::max(0.f,Expanded*Expanded-Z*Z));
            FVector P=GetActorLocation()+FVector(std::cos(Angle)*Reach,std::sin(Angle)*Reach,Start.Z-GetActorLocation().Z);
            if(BodyDistance(A,P)<.02f)continue;
            if((ConstrainEnemyLocation(A,Start,P)-P).SizeSquared()>.0001f)continue;
            FCollisionQueryParams Query(A);bool Blocked=false;
            // Endpoint spheres along the capsule spine avoid pushing into walls/ceilings.
            for(float Height=-Spine;Height<=Spine+.001f;Height+=std::max(.1f,R))
                if(GetWorld()->OverlapBlockingTest(P+FVector(0,0,Height),std::max(.01f,R-.02f),ECollisionChannel::Pawn,Query)){Blocked=true;break;}
            FHitResult Wall;
            if(!Blocked&&GetWorld()->GetPhysicsScene()&&GetWorld()->GetPhysicsScene()->SweepCharacterCapsule(
                Start,P-Start,std::max(.01f,R-.02f),R+Spine-.02f,A,Wall,Cast<UPrimitiveComponent>(A->GetRootComponent()),true))Blocked=true;
            for(const auto& Other:Planned){float OR,OS;BodySize(Other.Actor,OR,OS);
                const FVector D=P-Other.Position;const float DZ=std::max(0.f,std::abs(D.Z)-Spine-OS);
                if(D.X*D.X+D.Y*D.Y+DZ*DZ<(R+OR+.02f)*(R+OR+.02f))Blocked=true;}
            if(!Blocked){Planned.Add({A,P});Found=true;}
        }
        if(!Found)return false; // Nothing has moved yet; deployment is atomic.
    }
    for(const auto& P:Planned)P.Actor->GetRootComponent()->SetWorldLocation(P.Position,false);
    return true;
}
bool AMechaBarrier::Intersect(const FVector& Start,const FVector& End,float& Fraction) const
{
    if(!IsDeployed())return false;
    const FVector P=Start-GetActorLocation(),D=End-Start;
    const float A=D.SizeSquared(),B=P.Dot(D),C=P.SizeSquared()-Radius*Radius;
    if(!std::isfinite(A)||!std::isfinite(B)||!std::isfinite(C)||A<1.e-10f)return false;
    const float Disc=B*B-A*C;if(Disc<0)return false;
    const float Root=std::sqrt(Disc);const float T0=(-B-Root)/A,T1=(-B+Root)/A;
    for(float T:{T0,T1})if(T>=0 && T<=1 && (bFullSphere||P.Z+D.Z*T>=-.001f)){Fraction=T;return true;}
    return false;
}
AMechaBarrier* AMechaBarrier::Trace(UWorld* World,const FVector& Start,const FVector& End,AActor* Attacker,float& Fraction)
{
    Fraction=1;AMechaBarrier* Nearest=nullptr;if(!World)return nullptr;
    for(auto* L:World->GetLevels())for(auto* A:L->GetActors())
        if(auto* B=Cast<AMechaBarrier>(A))if(!World->IsPendingDestroy(B)&&B->Deployer!=Attacker)
        {
            float T;if(B->Intersect(Start,End,T)&&T<=Fraction){Fraction=T;Nearest=B;}
        }
    return Nearest;
}
bool AMechaBarrier::Absorb(const FMechaHit& Hit)
{
    if(!IsDeployed()||!std::isfinite(Hit.Damage)||Hit.Damage<=0)return false;
    if(Hit.AttackId)for(const auto& A:Absorbed)if(A.Attacker==Hit.Attacker&&A.Id==Hit.AttackId)return true;
    if(Hit.AttackId)Absorbed.Add({Hit.Attacker,Hit.AttackId});
    const float Multiplier=Hit.Attacker&&IsValid(Hit.Attacker)&&Hit.Attacker->HasTag("Boss")?3.0f:1.0f;
    Health=std::max(0.0f,Health-Hit.Damage*Multiplier);Flash=.15f;UpdateDisplay();
    // Even a breaking hit is fully absorbed; no excess damage reaches the robot.
    if(Health<=0)Collapse();return true;
}
int AMechaBarrier::DisruptInRadius(UWorld* World,const FVector& Center,float InRadius)
{
    if(!World||!std::isfinite(InRadius)||InRadius<0||
        !std::isfinite(Center.X)||!std::isfinite(Center.Y)||!std::isfinite(Center.Z))return 0;
    TArray<AMechaBarrier*> Affected;
    for(auto* L:World->GetLevels())for(auto* A:L->GetActors())
        if(auto* B=Cast<AMechaBarrier>(A))if(!World->IsPendingDestroy(B)&&B->IsDeployed())
        {
            // Closest point in the sphere, or upper hemisphere with its equatorial disk.
            // Testing the field extent also catches an EMP that only touches its edge.
            const FVector Offset=Center-B->GetActorLocation();
            FVector Closest=Offset;if(!B->bFullSphere)Closest.Z=std::max(0.0f,Closest.Z);
            const float Distance=Closest.Size();
            if(Distance>B->Radius)Closest*=B->Radius/Distance;
            if((Offset-Closest).SizeSquared()<=InRadius*InRadius)Affected.Add(B);
        }
    for(auto* B:Affected)B->Collapse();
    return Affected.Num();
}
void AMechaBarrier::UpdateDisplay()
{
    const float Fraction=MaxHealth>0?std::clamp(Health/MaxHealth,0.0f,1.0f):0;
    Fill->SetRelativeScale3D(FVector(1,2.8f*std::max(Fraction,.001f),.12f));
    Fill->SetBillboardTint(Flash>0?FVector4(1,1,1,1):FVector4(.2f,.8f,1,1));
    Label->SetText(std::format("BARRIER {:.0f} / {:.0f}   {:.1f}s",Health,MaxHealth,Remaining));
    if(DomeMaterial)DomeMaterial->SetVectorParameterValue("BarrierColor",Flash>0?FVector4(.65f,.9f,1,.32f):FVector4(.12f,.65f,1,.12f));
    if(SeamMaterial)SeamMaterial->SetVectorParameterValue("BarrierColor",Flash>0?FVector4(.85f,1,1,.85f):FVector4(.1f,.8f,1,.45f));
}
void AMechaBarrier::Tick(float DT)
{
    Super::Tick(DT);if(!std::isfinite(DT)||DT<=0)return;
    Remaining=std::max(0.0f,Remaining-DT);Flash=std::max(0.0f,Flash-DT);
    if(!IsDeployed()){Collapse();return;}
    // Also handle newly spawned enemies and capsule-size changes inside a deployed field.
    bOperational=false;const bool Clear=ClearInterior();bOperational=true;
    if(!Clear){Collapse();return;}UpdateDisplay();
}
void AMechaBarrier::Collapse()
{
    bOperational=false;Health=0;Remaining=0;GetRootComponent()->SetVisibility(false,true);
    if(Deployer&&IsValid(Deployer)){Deployer->NotifyBarrierEnded(this);Deployer=nullptr;}
    Destroy();
}
void AMechaBarrier::EndPlay()
{
    if(Deployer&&IsValid(Deployer)){Deployer->NotifyBarrierEnded(this);Deployer=nullptr;}Super::EndPlay();
}
