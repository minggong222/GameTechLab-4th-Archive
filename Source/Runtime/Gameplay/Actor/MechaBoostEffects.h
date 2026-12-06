#pragma once
// AC6 energy booster assets rebuilt as engine-native particles. No gameplay timing is changed.
#include "Components/ParticleSystemComponent.h"
#include "Components/PointLightComponent.h"
#include "Components/SkeletalMeshComponent.h"
#include "Components/MechaMovementComponent.h"
#include "Components/MechaCombatComponent.h"
#include "Components/MechaSpringArmComponent.h"
#include "Asset/AssetManager.h"
#include "Particles/ParticleEmitterInstance.h"
#include "Particles/ParticleSystem.h"
#include "Particles/ParticleEmitter.h"
#include "Particles/ParticleLODLevel.h"
#include "Particles/Module/ParticleModuleTypeDataMesh.h"
#include "Render/Material.h"
#include "Render/RenderResourceManager.h"
#include "Render/RenderCommand.h"
#include "Render/SkeletalMesh.h"
#include "MechaBoostAudio.h"
#include <array>

class FMechaBoostEffects
{
public:
    // 0=off, 1=ground/dash, 2=quick, 3=assault, 4=ascending.
    int Mode = 0;
    int QuickStarts = 0, AssaultStarts = 0;
    bool Ready = false;

    explicit FMechaBoostEffects(AMechaCharacter& InOwner) : Owner(InOwner), Audio(InOwner)
    {
        RegisterMaterial("AC6BoostGlow", "s10020_a", false, false);
        RegisterMaterial("AC6BoostSpark", "s31411_a", false, false);
        RegisterMaterial("AC6BoostDust", "s31421_a", false, false);
        RegisterMaterial("AC6BoostSmoke", "s21021_a", false, true);
        RegisterMaterial("AC6BoostMeshNoise", "s34010_a", true, false);
        RegisterMaterial("AC6BoostMeshFlame", "s33001_a", true, false);
        RegisterMaterial("AC6BoostMeshGrains", "s34071_a", true, false);
        Move = Load("Move"); Assault = Load("Assault"); Rise = Load("Rise");
        Quick = Load("Quick"); Start = Load("AssaultStart"); End = Load("End");
        const char* Bones[] = {"BD_Spine2","BD_Spine2","LG_LeftLeg","LG_RightLeg","BD_Hips","BD_Hips"};
        const FVector Offsets[] = {FVector(-.45f,-.23f,.40f),FVector(-.45f,.23f,.40f),
            FVector(-.16f,0,-.25f),FVector(-.16f,0,-.25f),FVector(.32f,-.50f,0),FVector(.32f,.50f,0)};
        auto* Skel = Owner.GetSkeletalMeshComponent();
        Ready = Move && Assault && Rise && Quick && Start && End && Skel && Skel->GetSkeletalMesh();
        for (int i=0;i<6;++i)
        {
            auto& N=Nozzles[i]; N.Bone=Skel&&Skel->GetSkeletalMesh()?Skel->GetSkeletalMesh()->FindBoneIndex(Bones[i]):-1;
            N.Offset=Offsets[i]; N.Scale=i<2?1.f:(i<4?.52f:.65f);
            N.Loop=Create(std::format("AC6BoostLoop{}",i));
            N.Burst=Create(std::format("AC6BoostBurst{}",i));
            N.Tail=Create(std::format("AC6BoostEnd{}",i));
            Ready=Ready && N.Bone>=0 && N.Loop && N.Burst && N.Tail;
        }
        for (int i=0;i<2;++i)
        {
            const FName Name(std::format("RiseNozzleLight{}", i));
            auto*& Light = RiseLights[i];
            Light = Cast<UPointLightComponent>(Owner.FindComponentByName(Name));
            if (!Light) Light = Cast<UPointLightComponent>(Owner.AddComponent(UPointLightComponent::StaticClass(), Name));
            if (!Light) continue;
            Light->SetCastShadows(false);
            Light->SetLightColor(FColor(44, 211, 255, 255));
            Light->SetIntensity(0.95f);
            Light->SetAttenuationRadius(3.4f);
            Light->SetVisibility(false);
        }
        KRS_LOG(Info,"[MechaBoostFX] ready={} nozzles=6 AC6 energy assets",Ready);
    }

    ~FMechaBoostEffects() { Stop(true); }

    int LiveParticles() const
    {
        int Count=0;
        for(const auto& N:Nozzles) for(auto* C:{N.Loop,N.Burst,N.Tail})
            if(C)for(auto* E:C->GetEmitterInstances())if(E)Count+=E->ActiveParticles;
        return Count;
    }
    int EmittingNozzles() const { return Emitting; }
    const FMechaBoostAudioState& GetAudioState() const { return Audio.GetState(); }

    void Stop(bool Clear)
    {
        Audio.Stop();
        Mode=0;Emitting=0;
        for(auto& N:Nozzles)N.LoopOn=false;
        for (auto* Light : RiseLights) if (Light) Light->SetVisibility(false);
        for(auto& N:Nozzles)for(auto* C:{N.Loop,N.Burst,N.Tail})if(C)
        {
            C->DeactivateSystem();
            if(Clear)C->ResetParticles();
        }
    }

    void Update(float DT)
    {
        if(!Ready||DT<=0)return;
        auto* M=Owner.GetMechaMovement();auto* Mesh=Owner.GetSkeletalMeshComponent();
        const bool Drop=Owner.IsDropBoostPresentationActive();
        const bool Allowed=(Drop||Owner.CanOperate())&&!Owner.IsMechaDestroyed()&&!Owner.IsMechaStunned();
        int Next=0;
        const float GroundThreshold=M->CruiseSpeed*CmToWorld*(Mode==1?.35f:.45f);
        if(Allowed)
        {
            if(Drop)Next=3;
            else if(M->IsQuickBoosting())Next=2;
            else if(M->IsAssaultBoosting())Next=3;
            else if(M->IsAscending())Next=4;
            else if(Owner.GetMechaCombat()->IsDashTravel() || (M->IsMovingOnGround()&&M->GetMoveIntent().SizeSquared()>.01f&&M->GetPlanarSpeed()>GroundThreshold))Next=1;
        }
        const bool Enter=Next!=Mode;
        const bool QuickEntry=Next==2&&Mode!=2;
        const bool AssaultEntry=Next==3&&Mode!=3;
        const bool Exhaust=Allowed&&((Mode==3&&Next!=3&&Next!=2)||(Mode!=0&&Next==0));
        if(AssaultEntry){AssaultTime=0;++AssaultStarts;}
        if(Next==3)AssaultTime+=DT;
        if(QuickEntry)++QuickStarts;
        if(Enter)KRS_LOG(Info,"[MechaBoostFX] {} -> {} quick={} assault={}",Mode,Next,QuickStarts,AssaultStarts);
        Mode=Next;Emitting=0;
        const float Launch=std::max(Owner.GetMechaCameraArm()->GetAssaultStartDuration(),.001f);
        const float LaunchAlpha=std::clamp(AssaultTime/Launch,0.f,1.f);
        Audio.Update(DT,Mode,QuickEntry,AssaultEntry,LaunchAlpha,Allowed);
        FVector Drive=Drop?Owner.GetDropBoostDirection():M->GetDriveDirection();
        if(!Drop&&Owner.GetMechaCombat()->IsDashTravel())Drive=Owner.GetMechaCombat()->GetDashDirection();
        if(Mode==4)Drive=FVector(0,0,1);
        if(Drive.SizeSquared()<.001f)Drive=LastDrive;
        else LastDrive=Drive.GetSafeNormal();
        const FVector ExhaustDir=-Drive.GetSafeNormal();
        const FVector LocalDrive=Owner.GetActorQuat().Inverse().RotateVector(Drive.GetSafeNormal());
        FRotator Rotation;Rotation.LookDirection(ExhaustDir);
        for(int i=0;i<6;++i)
        {
            auto& N=Nozzles[i];
            const FMatrix Bone=Mesh->GetBoneWorldMatrix(N.Bone);
            if(!N.Bound)
            {
                const FVector Anchor=Bone.TransformPosition(FVector::ZeroVector);
                N.Local=Bone.Inverse().TransformPosition(Anchor+Owner.GetActorQuat().RotateVector(N.Offset));N.Bound=true;
            }
            const FVector Location=Bone.TransformPosition(N.Local);
            if (i<2 && RiseLights[i])
            {
                if (Mode==4) RiseLights[i]->SetWorldLocation(Location + ExhaustDir * 1.10f, false);
                if (Enter) RiseLights[i]->SetVisibility(Mode==4);
            }
            float Size=N.Scale;
            if(Mode==3)
            {
                Size*=.45f+.55f*LaunchAlpha;
            }
            for(auto* C:{N.Loop,N.Burst,N.Tail})
            {
                C->SetWorldLocationAndRotation(Location,C==N.Burst?N.BurstRotation:C==N.Tail?N.TailRotation:Rotation,false);
                // World-space debris must keep its spawn size after the visual launch ramp.
                const float S=C==N.Loop?Size:N.Scale;
                C->SetWorldScale3D(FVector(S,S,S));
            }
            bool Selected=Mode==4 ? i<2 : i<4;
            if(Mode==2)
            {
                if(LocalDrive.X<-.45f)Selected=i>=4;
                else if(std::abs(LocalDrive.Y)>.65f)Selected=(i==2||i==3||i==(LocalDrive.Y>0?4:5));
            }
            const bool LoopOn=Selected&&(Mode==1||Mode==3||Mode==4);
            if(LoopOn)
            {
                auto* Template=Mode==3?Assault:Mode==4?Rise:Move;
                if(N.Loop->GetTemplate()!=Template){N.Loop->SetTemplate(Template);N.Loop->Activate(true);}
                else if(!N.LoopOn)N.Loop->Activate(true);
                ++Emitting;
            }
            else N.Loop->DeactivateSystem();
            N.LoopOn=LoopOn;
            if(Selected&&(QuickEntry||AssaultEntry))
            {
                N.BurstRotation=Rotation;N.Burst->SetWorldLocationAndRotation(Location,Rotation,false);
                N.Burst->SetTemplate(QuickEntry?Quick:Start);N.Burst->Activate(true);++Emitting;
            }
            if(Exhaust&&i<4){N.TailRotation=Rotation;N.Tail->SetWorldLocationAndRotation(Location,Rotation,false);N.Tail->SetTemplate(End);N.Tail->Activate(true);}
            if(!Allowed)
            {
                N.Burst->DeactivateSystem();N.Tail->DeactivateSystem();
            }
            // Actor is PostPhysics, after movement and animation: mounts and world-space spawn positions
            // are updated before simulation, with no stale component tick or double ticking.
            for(auto* C:{N.Loop,N.Burst,N.Tail})C->TickComponent(DT);
        }
    }

private:
    struct FNozzle
    {
        int Bone=-1;FVector Offset,Local;FRotator BurstRotation,TailRotation;float Scale=1;bool Bound=false,LoopOn=false;
        UParticleSystemComponent *Loop=nullptr,*Burst=nullptr,*Tail=nullptr;
    };
    std::array<FNozzle,6> Nozzles;
    std::array<UPointLightComponent*,2> RiseLights{};
    AMechaCharacter& Owner;
    FMechaBoostAudio Audio;
    UParticleSystem *Move=nullptr,*Assault=nullptr,*Rise=nullptr,*Quick=nullptr,*Start=nullptr,*End=nullptr;
    float AssaultTime=0;int Emitting=0;FVector LastDrive=FVector(1,0,0);

    static UParticleSystem* Load(const char* Name)
    {
        auto* P=UAssetManager::LoadParticleSystem(std::format("Particles/AC6Boost/{}.particle",Name));
        if(P)for(auto* E:P->GetEmitters())
            if(auto* L=E->GetLODLevel(0))
                if(auto* T=Cast<UParticleModuleTypeDataMesh>(L->GetTypeDataModule()))
                    if(!T->GetMesh()||!T->GetMesh()->GetVertexBuffer()||T->GetMesh()->GetMeshData().Sections.IsEmpty())
                    {KRS_LOG(Error,"[MechaBoostFX] missing mesh in {}",Name);return nullptr;}
        return P;
    }
    UParticleSystemComponent* Create(const FString& Name)
    {
        auto* C=Cast<UParticleSystemComponent>(Owner.FindComponentByName(FName(Name)));
        if(!C)C=Cast<UParticleSystemComponent>(Owner.AddComponent(UParticleSystemComponent::StaticClass(),FName(Name)));
        if(C)
        {
            // These owner-simulated components must stay outside the world tick even after Activate().
            C->PrimaryComponentTick.SetTickFunctionEnable(false);C->PrimaryComponentTick.UnRegisterTickFunction();
            C->PrimaryComponentTick.bCanEverTick=false;
            C->DetachFromParent(EAttachmentRule::KeepWorld);C->DeactivateSystem();
        }
        return C;
    }
    static void RegisterMaterial(const char* Name,const char* Texture,bool Mesh,bool Alpha)
    {
        if(UAssetManager::FindLoadedAsset(Name))return;
        auto* T=UAssetManager::GetAssetByPath<UTexture2D>(std::format("Textures/AC6Boost/{}.dds",Texture));
        if(!T){KRS_LOG(Error,"[MechaBoostFX] missing {}",Texture);return;}
        auto* M=NewObject<UMaterial>();
        M->PSOType=Mesh?EPSOType::StaticMesh_Additive:Alpha?EPSOType::Particle_AlphaBlend:EPSOType::Particle_Additive;
        M->Shader=FRenderResourceManager::GetShaderProgram(Mesh?"EngineResources/Shaders/StaticMeshTranslucentShader.hlsl":"EngineResources/Shaders/ParticleSpriteShader.hlsl");
        M->Textures.Add(T);M->BlendState=Alpha?EBlendState::AlphaBlend:EBlendState::ParticleAdditive;
        M->DepthStencilState=EDepthStencilState::ReadOnly;M->SamplerState=Mesh?ESamplerState::LinearWrap:ESamplerState::LinearClamp;
        if(Mesh){M->UVScrollSpeed=FVector2(0,-1.7f);M->ParamLayout=EMaterialParamLayout::StaticMesh;M->ParamBuffer=RenderCommand::CreateConstantBuffer(sizeof(FStaticMeshMaterialParams));}
        UAssetManager::Get().RegisterAsset(Name,M);
    }
};
