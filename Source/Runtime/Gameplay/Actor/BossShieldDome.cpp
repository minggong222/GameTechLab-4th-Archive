#include "EnginePCH.h"
#include "BossShieldDome.h"
#include "MechaBarrier.h"
#include "Components/StaticMeshComponent.h"
#include "Components/SkeletalMeshComponent.h"
#include "Components/TextRenderComponent.h"
#include "Components/ScriptComponent.h"
#include "Asset/AssetManager.h"
#include "Render/Mesh.h"
#include "Render/RenderCommand.h"
#include "Render/Material.h"
#include "Render/MaterialInstance.h"
#include "Text/Font.h"
#include <algorithm>
#include <cmath>
#include <format>

namespace
{
    // ---------- materials ----------

    UMaterial* NewGraphMaterial()
    {
        auto* M=NewObject<UMaterial>();M->CopySettingsFrom(*UAssetManager::GetAssetByPath<UMaterial>("DefaultMaterial"));
        M->SetBlendState(EBlendState::AlphaBlend);M->ExpressionNodes.Reset();M->ExpressionConnections.Reset();M->OutputNodeId=1;
        FMaterialExpressionNode Output;Output.Id=1;Output.Type=EMaterialExpressionType::MaterialOutput;M->ExpressionNodes.Add(Output);
        return M;
    }
    void MakeAdditive(UMaterial* M)
    {
        M->PSOType=EPSOType::StaticMesh_Additive;M->BlendState=EBlendState::ParticleAdditive;
        M->DepthStencilState=EDepthStencilState::ReadOnly;
    }
    // Vertex color (core bright, ribbon edges alpha 0) x ElectricTint. Additive: glows, never darkens.
    UMaterial* ElectricMaterial()
    {
        if(auto* Existing=UAssetManager::FindLoadedAsset("BossElectricMaterial"))return Cast<UMaterial>(Existing);
        auto* M=NewGraphMaterial();
        FMaterialExpressionNode Tint;Tint.Id=2;Tint.Type=EMaterialExpressionType::VectorParameter;Tint.ParameterName="ElectricTint";Tint.VectorValue=FVector4(1,1,1,1);M->ExpressionNodes.Add(Tint);
        FMaterialExpressionNode Color;Color.Id=3;Color.Type=EMaterialExpressionType::VertexColor;M->ExpressionNodes.Add(Color);
        FMaterialExpressionNode Mul;Mul.Id=4;Mul.Type=EMaterialExpressionType::Multiply;M->ExpressionNodes.Add(Mul);
        M->ExpressionConnections.Add({2,0,4,0});M->ExpressionConnections.Add({3,0,4,1});M->ExpressionConnections.Add({4,0,1,0});
        MakeAdditive(M);
        UAssetManager::Get().RegisterAsset("BossElectricMaterial",M);return M;
    }
    // ShellColor x Fresnel: faint in the middle of the body, bright where the silhouette turns away.
    UMaterial* ShellMaterial(bool bAdditive)
    {
        const char* Name=bAdditive?"BossShieldShellGlow":"BossShieldShellTint";
        if(auto* Existing=UAssetManager::FindLoadedAsset(Name))return Cast<UMaterial>(Existing);
        auto* M=NewGraphMaterial();
        FMaterialExpressionNode Color;Color.Id=2;Color.Type=EMaterialExpressionType::VectorParameter;Color.ParameterName="ShellColor";Color.VectorValue=FVector4(.45f,.05f,.9f,.6f);M->ExpressionNodes.Add(Color);
        FMaterialExpressionNode Normal;Normal.Id=3;Normal.Type=EMaterialExpressionType::VertexNormalWS;M->ExpressionNodes.Add(Normal);
        FMaterialExpressionNode Exponent;Exponent.Id=4;Exponent.Type=EMaterialExpressionType::Constant;Exponent.ScalarValue=bAdditive?2.6f:1.4f;M->ExpressionNodes.Add(Exponent);
        FMaterialExpressionNode Base;Base.Id=5;Base.Type=EMaterialExpressionType::Constant;Base.ScalarValue=bAdditive?0.0f:.4f;M->ExpressionNodes.Add(Base);
        FMaterialExpressionNode Fresnel;Fresnel.Id=6;Fresnel.Type=EMaterialExpressionType::Fresnel;M->ExpressionNodes.Add(Fresnel);
        FMaterialExpressionNode Mul;Mul.Id=7;Mul.Type=EMaterialExpressionType::Multiply;M->ExpressionNodes.Add(Mul);
        M->ExpressionConnections.Add({3,0,6,0});M->ExpressionConnections.Add({4,0,6,1});M->ExpressionConnections.Add({5,0,6,2});
        M->ExpressionConnections.Add({2,0,7,0});M->ExpressionConnections.Add({6,0,7,1});M->ExpressionConnections.Add({7,0,1,0});
        if(bAdditive)MakeAdditive(M);
        M->SetUsage(EMaterialUsage::SkeletalMesh,true); // drawn on the boss's skinned mesh copy
        UAssetManager::Get().RegisterAsset(Name,M);return M;
    }

    // ---------- procedural ribbon meshes ----------

    struct FRng
    {
        uint32 State;
        float Next(){State=State*1664525u+1013904223u;return float(State>>8)*(1.0f/16777216.0f);}
        float Range(float A,float B){return A+(B-A)*Next();}
    };

    struct FRibbonBuilder
    {
        FStaticMeshData D;
        FVector Min=FVector(1e9f,1e9f,1e9f),Max=FVector(-1e9f,-1e9f,-1e9f);
        void Grow(const FVector& P){Min=FVector(std::min(Min.X,P.X),std::min(Min.Y,P.Y),std::min(Min.Z,P.Z));Max=FVector(std::max(Max.X,P.X),std::max(Max.Y,P.Y),std::max(Max.Z,P.Z));}
        void Triangle(uint32 A,uint32 B,uint32 C){D.Indices.Add(A);D.Indices.Add(B);D.Indices.Add(C);D.Indices.Add(C);D.Indices.Add(B);D.Indices.Add(A);}
        uint32 Vertex(const FVector& P,const FVector4& Color)
        {
            FVertex V;V.Position=P;V.Normal=FVector(0,0,1);V.UV=FVector2(0,0);V.Color=Color;D.Vertices.Add(V);Grow(P);
            return uint32(D.Vertices.Num()-1);
        }
        // Two crossed ribbons along the polyline so it reads from below and from the side.
        // Edge vertices have alpha 0: the additive material fades each ribbon into a soft glow line.
        void Line(const TArray<FVector>& Points,float HalfWidth,const FVector4& Color)
        {
            if(Points.Num()<2)return;
            for(int Pass=0;Pass<2;++Pass)
            {
                const FVector4 Edge(Color.X,Color.Y,Color.Z,0);
                uint32 Prev=0;
                for(int I=0;I<Points.Num();++I)
                {
                    const FVector T=(Points[std::min(I+1,Points.Num()-1)]-Points[std::max(I-1,0)]).GetSafeNormal(SMALL_NUMBER,FVector(1,0,0));
                    const FVector Ref=std::abs(T.Z)>.9f?FVector(1,0,0):FVector(0,0,1);
                    FVector Side=FVector::Cross(T,Ref).GetSafeNormal(SMALL_NUMBER,FVector(0,1,0));
                    if(Pass==1)Side=FVector::Cross(T,Side).GetSafeNormal(SMALL_NUMBER,FVector(0,0,1));
                    // taper the ends so arcs don't look like cut sticks
                    const float Taper=Points.Num()>2&&(I==0||I==Points.Num()-1)?.35f:1.0f;
                    const uint32 A=Vertex(Points[I]-Side*(HalfWidth*Taper),Edge);
                    Vertex(Points[I],Color);
                    Vertex(Points[I]+Side*(HalfWidth*Taper),Edge);
                    if(I>0){Triangle(Prev,A,Prev+1);Triangle(Prev+1,A,A+1);Triangle(Prev+1,A+1,Prev+2);Triangle(Prev+2,A+1,A+2);}
                    Prev=A;
                }
            }
        }
        // Core + wide halo: bright thin filament inside a faint glow.
        void Bolt(const TArray<FVector>& Points,float Core,const FVector4& CoreColor,float Glow,const FVector4& GlowColor)
        {
            Line(Points,Glow,GlowColor);Line(Points,Core,CoreColor);
        }
        UStaticMesh* Build(const char* AssetName)
        {
            auto* Mesh=NewObject<UStaticMesh>();Mesh->MeshData=std::move(D);auto& M=Mesh->MeshData;
            M.AABB.Min=Min;M.AABB.Max=Max;
            FStaticMaterialSlot Slot;Slot.Name="Electric";M.MaterialSlots.Add(Slot);
            M.Sections.Add({0,uint32(M.Indices.Num()),0});
            Mesh->VertexBuffer=RenderCommand::CreateStaticVertexBuffer(M.Vertices.GetData(),M.Vertices.Num()*sizeof(FVertex),sizeof(FVertex));
            Mesh->IndexBuffer=RenderCommand::CreateStaticIndexBuffer(M.Indices.GetData(),M.Indices.Num());
            Mesh->RebuildRenderData();UAssetManager::Get().RegisterAsset(AssetName,Mesh);return Mesh;
        }
    };

    constexpr float CableSpacing=8.0f,CableSag=.9f;
    constexpr int ArcVariants=8,StrikeVariants=4;

    // Cable k in direction Dir (0: runs along X, 1: along Y), at parameter S (m from its middle).
    FVector CablePoint(int Dir,float Offset,float S,float HalfLength)
    {
        const float U=HalfLength>0?S/HalfLength:0;
        const float Z=-CableSag*(1-U*U);
        return Dir==0?FVector(S,Offset,Z):FVector(Offset,S,Z);
    }
    float CableHalfLength(float Radius,float Offset){return std::sqrt(std::max(0.0f,Radius*Radius-Offset*Offset));}

    UStaticMesh* CableMesh(float Radius)
    {
        const std::string Name=std::format("BossCeilingCables_{:.0f}",Radius);
        if(auto* Existing=UAssetManager::FindLoadedAsset(Name))return Cast<UStaticMesh>(Existing);
        FRibbonBuilder B;
        const int Count=int(Radius/CableSpacing);
        for(int Dir=0;Dir<2;++Dir)for(int K=-Count;K<=Count;++K)
        {
            const float Offset=K*CableSpacing,Half=CableHalfLength(Radius,Offset);
            if(Half<4)continue;
            TArray<FVector> P;
            const int Steps=std::max(4,int(Half));
            for(int I=0;I<=Steps;++I)P.Add(CablePoint(Dir,Offset,-Half+2*Half*I/Steps,Half));
            B.Bolt(P,.07f,FVector4(.55f,.85f,1,.85f),.55f,FVector4(.2f,.45f,1,.22f));
        }
        // insulator nodes where cables cross: short vertical glints
        for(int X=-Count;X<=Count;++X)for(int Y=-Count;Y<=Count;++Y)
        {
            const FVector C(X*CableSpacing,Y*CableSpacing,0);
            if(std::sqrt(C.X*C.X+C.Y*C.Y)>Radius-4)continue;
            const float Z=std::min(CablePoint(0,C.Y,C.X,CableHalfLength(Radius,C.Y)).Z,CablePoint(1,C.X,C.Y,CableHalfLength(Radius,C.X)).Z);
            TArray<FVector> P;P.Add(FVector(C.X,C.Y,Z+.35f));P.Add(FVector(C.X,C.Y,Z-.35f));
            B.Bolt(P,.12f,FVector4(.8f,.9f,1,.9f),.6f,FVector4(.35f,.5f,1,.35f));
        }
        return B.Build(Name.c_str());
    }

    void JaggedPath(TArray<FVector>& Out,const FVector& From,const FVector& To,float Amplitude,float Step,FRng& R)
    {
        const FVector Delta=To-From;const float Length=Delta.Length();
        const FVector T=Delta.GetSafeNormal(SMALL_NUMBER,FVector(1,0,0));
        const FVector Ref=std::abs(T.Z)>.9f?FVector(1,0,0):FVector(0,0,1);
        const FVector A=FVector::Cross(T,Ref).GetSafeNormal(),Bv=FVector::Cross(T,A).GetSafeNormal();
        const int Steps=std::max(3,int(Length/Step));
        for(int I=0;I<=Steps;++I)
        {
            const float U=float(I)/Steps,Env=std::sin(3.14159265f*U);
            Out.Add(From+Delta*U+(A*R.Range(-1,1)+Bv*R.Range(-1,1))*(Amplitude*Env));
        }
    }

    UStaticMesh* ArcMesh(float Radius,int Variant)
    {
        const std::string Name=std::format("BossCeilingArcs_{:.0f}_{}",Radius,Variant);
        if(auto* Existing=UAssetManager::FindLoadedAsset(Name))return Cast<UStaticMesh>(Existing);
        FRng R{0xA5F00Du+uint32(Variant)*7919u};
        FRibbonBuilder B;
        const FVector4 Core(.9f,.85f,1,1),Glow(.55f,.35f,1,.4f);
        const int Count=int(Radius/CableSpacing);
        const int Arcs=int(Radius*.45f);
        for(int N=0;N<Arcs;++N)
        {
            const int Dir=R.Next()<.5f?0:1;
            const int K=int(R.Range(-float(Count),float(Count)+.999f));
            const float Offset=K*CableSpacing,Half=CableHalfLength(Radius,Offset);
            if(Half<6)continue;
            const float Kind=R.Next();
            TArray<FVector> P;
            if(Kind<.55f)
            {
                // crawl along a cable
                const float Len=R.Range(3,11),S0=R.Range(-Half,Half-Len);
                const int Steps=std::max(4,int(Len/.45f));
                for(int I=0;I<=Steps;++I)
                {
                    const float U=float(I)/Steps,Env=std::sin(3.14159265f*U);
                    FVector Pt=CablePoint(Dir,Offset,S0+Len*U,Half);
                    Pt=Pt+FVector(Dir==1?R.Range(-.4f,.4f):0,Dir==0?R.Range(-.4f,.4f):0,R.Range(-.4f,.4f))*Env;
                    P.Add(Pt);
                }
                B.Bolt(P,.05f,Core,.42f,Glow);
            }
            else if(Kind<.8f&&K<Count)
            {
                // jump to the neighbour cable
                const float S=R.Range(-Half*.8f,Half*.8f);
                const float Half2=CableHalfLength(Radius,Offset+CableSpacing);
                if(std::abs(S)>=Half2)continue;
                JaggedPath(P,CablePoint(Dir,Offset,S,Half),CablePoint(Dir,Offset+CableSpacing,S,Half2),1.1f,.6f,R);
                B.Bolt(P,.05f,Core,.45f,Glow);
            }
            else
            {
                // drip down from the cable with a small fork
                const FVector Top=CablePoint(Dir,Offset,R.Range(-Half*.85f,Half*.85f),Half);
                const FVector Bottom=Top+FVector(R.Range(-1.2f,1.2f),R.Range(-1.2f,1.2f),-R.Range(1.5f,4.0f));
                JaggedPath(P,Top,Bottom,.5f,.35f,R);
                B.Bolt(P,.045f,Core,.38f,Glow);
                if(P.Num()>4)
                {
                    TArray<FVector> F;const FVector Mid=P[P.Num()/2];
                    JaggedPath(F,Mid,Mid+FVector(R.Range(-1.5f,1.5f),R.Range(-1.5f,1.5f),-R.Range(.8f,1.8f)),.3f,.3f,R);
                    B.Bolt(F,.03f,Core,.28f,Glow);
                }
            }
        }
        return B.Build(Name.c_str());
    }

    // Vertical bolt from z=0 to z=-1: scaled on Z to the target distance, jitter stays in metres.
    UStaticMesh* StrikeMesh(int Variant)
    {
        const std::string Name=std::format("BossCeilingStrike_{}",Variant);
        if(auto* Existing=UAssetManager::FindLoadedAsset(Name))return Cast<UStaticMesh>(Existing);
        FRng R{0x51A7Eu+uint32(Variant)*104729u};
        FRibbonBuilder B;
        TArray<FVector> P;
        constexpr int Steps=16;
        for(int I=0;I<=Steps;++I)
        {
            const float U=float(I)/Steps,Env=I==Steps?0:std::sin(3.14159265f*std::min(1.0f,U*1.3f));
            P.Add(FVector(R.Range(-.7f,.7f)*Env,R.Range(-.7f,.7f)*Env,-U));
        }
        B.Bolt(P,.09f,FVector4(1,.95f,1,1),.8f,FVector4(.6f,.4f,1,.55f));
        for(int Fork=0;Fork<2;++Fork)
        {
            const FVector Start=P[3+Fork*5];TArray<FVector> F;F.Add(Start);
            FVector Cur=Start;
            for(int I=0;I<4;++I){Cur=Cur+FVector(R.Range(-.6f,.6f),R.Range(-.6f,.6f),-.05f);F.Add(Cur);}
            B.Bolt(F,.05f,FVector4(1,.95f,1,.9f),.45f,FVector4(.6f,.4f,1,.35f));
        }
        return B.Build(Name.c_str());
    }
}

ABossShieldDome::ABossShieldDome()
{
    PrimaryActorTick.bCanEverTick=true;
    PrimaryActorTick.TickGroup=ETickingGroup::PostPhysics;
    Dome=CreateDefaultSubobject<UStaticMeshComponent>("BossShieldDome");
    Dome->SetupAttachment(GetRootComponent());
    Dome->SetCollisionEnabled(ECollisionEnabled::NoCollision);
    Dome->SetStaticMesh(BarrierVisual::BarrierMesh());
    Material=UMaterial::CreateDynamicInstance(BarrierVisual::BarrierMaterial());
    Dome->SetMaterial(0,Material);
    Label=CreateDefaultSubobject<UTextRenderComponent>("BossShieldReadout");
    Label->SetupAttachment(GetRootComponent());
    Label->SetFont(UAssetManager::GetAssetByPath<UFont>("Engine/Fonts/Pretendard.json"));
    Label->SetTextSize(.48f);

    auto MakeShell=[this](const char* Name)
    {
        auto* Shell=CreateDefaultSubobject<USkeletalMeshComponent>(Name);
        Shell->SetupAttachment(GetRootComponent());
        Shell->SetCollisionEnabled(ECollisionEnabled::NoCollision);
        Shell->SetCastShadow(false);
        Shell->SetPreferGPUSkinning(true);
        Shell->SetVisibility(false);
        return Shell;
    };
    ShellInner=MakeShell("BossShieldShellInner");
    ShellOuter=MakeShell("BossShieldShellOuter");
    InnerMaterial=UMaterial::CreateDynamicInstance(ShellMaterial(false));
    OuterMaterial=UMaterial::CreateDynamicInstance(ShellMaterial(true));

    auto MakeElectric=[this](const char* Name,UMaterialInstanceDynamic*& OutMaterial)
    {
        auto* C=CreateDefaultSubobject<UStaticMeshComponent>(Name);
        C->SetupAttachment(GetRootComponent());
        C->SetCollisionEnabled(ECollisionEnabled::NoCollision);
        C->SetCastShadow(false);
        C->SetVisibility(false);
        OutMaterial=UMaterial::CreateDynamicInstance(ElectricMaterial());
        return C;
    };
    Cables=MakeElectric("BossCeilingCables",CableMaterial);
    Arcs=MakeElectric("BossCeilingArcs",ArcMaterial);
    StrikeBolt=MakeElectric("BossCeilingStrike",StrikeMaterial);

    SetActorEnableCollision(false);
    auto* Script=CreateDefaultSubobject<UScriptComponent>("BossShieldGAS");
    Script->SetScriptPath("Content/Scripts/Enemy/BossShield.lua");
    UpdateShield(6,1,0,false);
}
void ABossShieldDome::UpdateShield(float Radius,float Fraction,float Seconds,bool bHit)
{
    if(!std::isfinite(Radius)||!std::isfinite(Fraction)||!std::isfinite(Seconds))return;
    Radius=std::clamp(Radius,.1f,100.0f);HealthFraction=std::clamp(Fraction,0.0f,1.0f);
    Dome->SetRelativeScale3D(FVector(Radius,Radius,Radius));
    if(!bShell)Label->SetRelativeLocation(FVector(0,0,Radius+.7f));
    Label->SetText(std::format("SWORD WAVE  {:.0f}%   {:.1f}s",HealthFraction*100,std::max(0.0f,Seconds)));
    if(bHit)Flash=.18f;
}
void ABossShieldDome::ConfigureShell(AActor* Boss,const FString& MeshComponentName)
{
    if(!Boss)return;
    auto* Source=Cast<USkeletalMeshComponent>(Boss->FindComponentByName(FName(MeshComponentName)));
    if(!Source||!Source->GetSkeletalMesh())return;
    ShellBoss=FLuaActorRef::Make(Boss);
    ShellMeshName=MeshComponentName;
    bShell=true;
    Dome->SetVisibility(false);
    for(USkeletalMeshComponent* Shell:{ShellInner,ShellOuter})
    {
        Shell->SetSkeletalMesh(Source->GetSkeletalMesh());
        UMaterialInterface* M=Shell==ShellInner?static_cast<UMaterialInterface*>(InnerMaterial):OuterMaterial;
        for(int32 Slot=0;Slot<Shell->GetNumMaterials();++Slot)Shell->SetMaterial(Slot,M);
        Shell->SetVisibility(true);
    }
    TickShell(0);
}
USkeletalMeshComponent* ABossShieldDome::ResolveShellSource() const
{
    AActor* Boss=ShellBoss.Get();
    return Boss?Cast<USkeletalMeshComponent>(Boss->FindComponentByName(FName(ShellMeshName))):nullptr;
}
void ABossShieldDome::TickShell(float DT)
{
    USkeletalMeshComponent* Source=ResolveShellSource();
    if(!Source||Source->GetSkeletalMesh()!=ShellInner->GetSkeletalMesh())
    {
        ShellInner->SetVisibility(false);ShellOuter->SetVisibility(false);return;
    }
    // Inflate around the body centre so the shell hugs the silhouette instead of growing from the feet.
    const FBox Bounds=Source->CalcBounds();
    const FVector Pivot=(Bounds.Min+Bounds.Max)*.5f;
    const FVector Location=Source->GetWorldLocation();
    const FRotator Rotation=Source->GetWorldRotation();
    const FVector Scale=Source->GetWorldScale3D();
    const TArray<FTransform>& Pose=Source->GetBoneSpaceTransforms();
    const float Pulse=.5f+.5f*std::sin(Time*(HealthFraction>.33f?4.0f:9.0f));
    struct { USkeletalMeshComponent* Shell; float Inflate; } Layers[]={{ShellInner,1.025f},{ShellOuter,1.06f+.01f*Pulse}};
    for(const auto& Layer:Layers)
    {
        USkeletalMeshComponent* Shell=Layer.Shell;
        if(Shell->GetBoneSpaceTransforms().Num()==Pose.Num())
            for(int32 I=0;I<Pose.Num();++I)Shell->SetBoneLocalTransform(I,Pose[I]);
        Shell->SetWorldLocationAndRotation(Pivot+(Location-Pivot)*Layer.Inflate,Rotation,false);
        Shell->SetWorldScale3D(Scale*Layer.Inflate);
        Shell->RefreshBoneTransformsNow();
    }
    Label->SetWorldLocation(FVector(Pivot.X,Pivot.Y,Bounds.Max.Z+.8f),false);

    // Deep purple; weakening shield drifts toward magenta and pulses faster. Hits flash pale lilac.
    FVector4 Tint,Glow;
    if(Flash>0){Tint=FVector4(.95f,.8f,1,.75f);Glow=FVector4(1,.85f,1,1);}
    else
    {
        const float W=1-HealthFraction;
        Tint=FVector4(.32f+.45f*W,.03f,.72f-.25f*W,.5f+.12f*Pulse);
        Glow=FVector4(.55f+.4f*W,.12f,1-.35f*W,.65f+.35f*Pulse);
    }
    if(InnerMaterial)InnerMaterial->SetVectorParameterValue("ShellColor",Tint);
    if(OuterMaterial)OuterMaterial->SetVectorParameterValue("ShellColor",FVector4(Glow.X*2.2f,Glow.Y*2.2f,Glow.Z*2.2f,Glow.W));
}
void ABossShieldDome::Tick(float DT)
{
    Super::Tick(DT);
    if(!std::isfinite(DT)||DT<=0)return;
    Time+=DT;
    Flash=std::max(0.0f,Flash-DT);
    if(bCeiling){TickCeiling(DT);return;}
    if(bShell){TickShell(DT);return;}
    const FVector4 Color=Flash>0?FVector4(1,.95f,.7f,.5f):
        (HealthFraction>.66f?FVector4(.2f,.7f,1,.17f):
         HealthFraction>.33f?FVector4(.65f,.3f,1,.22f):FVector4(1,.15f,.1f,.27f));
    if(Material)Material->SetVectorParameterValue("BarrierColor",Color);
}
void ABossShieldDome::ConfigureCeiling(float Radius)
{
    if(!std::isfinite(Radius)||Radius<=0)return;
    bCeiling=true;CeilingRadius=Radius;
    Dome->SetVisibility(false);
    Label->SetVisibility(false); // HUD shows "DANGER: DESCEND"; the cables themselves are the warning
    Cables->SetStaticMesh(CableMesh(Radius));Cables->SetMaterial(0,CableMaterial);Cables->SetVisibility(true);
    for(int I=0;I<ArcVariants;++I)ArcMesh(Radius,I);
    Arcs->SetStaticMesh(ArcMesh(Radius,0));Arcs->SetMaterial(0,ArcMaterial);Arcs->SetVisibility(true);
    for(int I=0;I<StrikeVariants;++I)StrikeMesh(I);
    StrikeBolt->SetStaticMesh(StrikeMesh(0));StrikeBolt->SetMaterial(0,StrikeMaterial);
}
void ABossShieldDome::Strike(const FVector& WorldTarget)
{
    if(!bCeiling)return;
    const FVector Origin=GetActorLocation();
    StrikeLength=std::max(.5f,Origin.Z-CableSag-WorldTarget.Z);
    StrikeBolt->SetWorldLocation(FVector(WorldTarget.X,WorldTarget.Y,Origin.Z-CableSag),false);
    StrikeBolt->SetRelativeScale3D(FVector(1,1,StrikeLength));
    StrikeBolt->SetVisibility(true);
    StrikeTime=.32f;
}
void ABossShieldDome::TickCeiling(float DT)
{
    FRng R{Seed};
    // Arcs crackle: jump to another layout every few frames, with a random brightness and the odd dark blink.
    ArcClock-=DT;
    if(ArcClock<=0)
    {
        ArcClock=R.Range(.045f,.1f);
        ArcVariant=(ArcVariant+1+int(R.Range(0,ArcVariants-1.001f)))%ArcVariants;
        Arcs->SetStaticMesh(ArcMesh(CeilingRadius,ArcVariant));Arcs->SetMaterial(0,ArcMaterial);
        const float Blink=R.Next()<.12f?.15f:R.Range(.7f,1.4f);
        if(ArcMaterial)ArcMaterial->SetVectorParameterValue("ElectricTint",FVector4(1.6f*Blink,1.5f*Blink,2.2f*Blink,1));
    }
    // Cables hum: a slow pulse plus jitter so they never sit perfectly still.
    const float Hum=.85f+.15f*std::sin(Time*7.0f)+R.Range(-.08f,.08f);
    if(CableMaterial)CableMaterial->SetVectorParameterValue("ElectricTint",FVector4(1.3f*Hum,1.4f*Hum,1.9f*Hum,1));
    if(StrikeTime>0)
    {
        StrikeTime-=DT;
        if(StrikeTime<=0){StrikeBolt->SetVisibility(false);}
        else
        {
            if(R.Next()<.5f){StrikeBolt->SetStaticMesh(StrikeMesh(int(R.Range(0,StrikeVariants-.001f))));StrikeBolt->SetMaterial(0,StrikeMaterial);}
            const float I=std::min(1.0f,StrikeTime/.2f)*R.Range(.8f,1.5f);
            if(StrikeMaterial)StrikeMaterial->SetVectorParameterValue("ElectricTint",FVector4(2.5f*I,2.3f*I,3*I,1));
        }
    }
    Seed=R.State;
}
