#include "EnginePCH.h"
#include "MechaBarrier.h"
#include "MechaCharacter.h"
#include "Components/MechaDamageReceiverComponent.h"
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
void AMechaBarrier::Initialize(AMechaCharacter* Owner,float InRadius,float Maximum,float Lifetime)
{
    Deployer=Owner;Radius=InRadius;Health=MaxHealth=Maximum;Remaining=Lifetime;
    Dome->SetStaticMesh(BarrierVisual::BarrierMesh());Dome->SetRelativeScale3D(FVector(Radius,Radius,Radius));
    DomeMaterial=UMaterial::CreateDynamicInstance(BarrierVisual::BarrierMaterial());Dome->SetMaterial(0,DomeMaterial);
    Background->SetRelativeLocation(FVector(0,0,Radius+.55f));Background->SetRelativeScale3D(FVector(1,2.8f,.18f));
    Fill->SetRelativeLocation(FVector(0,0,Radius+.55f));Label->SetRelativeLocation(FVector(0,0,Radius+1.05f));UpdateDisplay();
}
bool AMechaBarrier::Intersect(const FVector& Start,const FVector& End,float& Fraction) const
{
    if(!IsDeployed())return false;
    const FVector P=Start-GetActorLocation(),D=End-Start;
    const float A=D.SizeSquared(),B=P.Dot(D),C=P.SizeSquared()-Radius*Radius;
    if(!std::isfinite(A)||!std::isfinite(B)||!std::isfinite(C)||A<1.e-10f)return false;
    const float Disc=B*B-A*C;if(Disc<0)return false;
    const float Root=std::sqrt(Disc);const float T0=(-B-Root)/A,T1=(-B+Root)/A;
    for(float T:{T0,T1})if(T>=0 && T<=1 && P.Z+D.Z*T>=-.001f){Fraction=T;return true;}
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
    Health=std::max(0.0f,Health-Hit.Damage);Flash=.15f;UpdateDisplay();
    if(Health<=0)Collapse();return true;
}
void AMechaBarrier::UpdateDisplay()
{
    const float Fraction=MaxHealth>0?std::clamp(Health/MaxHealth,0.0f,1.0f):0;
    Fill->SetRelativeScale3D(FVector(1,2.8f*std::max(Fraction,.001f),.12f));
    Fill->SetBillboardTint(Flash>0?FVector4(1,1,1,1):FVector4(.2f,.8f,1,1));
    Label->SetText(std::format("BARRIER {:.0f} / {:.0f}   {:.1f}s",Health,MaxHealth,Remaining));
    if(DomeMaterial)DomeMaterial->SetVectorParameterValue("BarrierColor",Flash>0?FVector4(.65f,.9f,1,.32f):FVector4(.12f,.65f,1,.12f));
}
void AMechaBarrier::Tick(float DT)
{
    Super::Tick(DT);if(!std::isfinite(DT)||DT<=0)return;
    Remaining=std::max(0.0f,Remaining-DT);Flash=std::max(0.0f,Flash-DT);
    if(!IsDeployed()){Collapse();return;}UpdateDisplay();
}
void AMechaBarrier::Collapse()
{
    Health=0;Remaining=0;GetRootComponent()->SetVisibility(false,true);
    if(Deployer&&IsValid(Deployer)){Deployer->NotifyBarrierEnded(this);Deployer=nullptr;}
    Destroy();
}
void AMechaBarrier::EndPlay()
{
    if(Deployer&&IsValid(Deployer)){Deployer->NotifyBarrierEnded(this);Deployer=nullptr;}Super::EndPlay();
}
