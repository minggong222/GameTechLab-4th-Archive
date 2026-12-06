#pragma once
// AC6 energy booster assets rebuilt as engine-native particles. No gameplay timing is changed.
#include "Components/ParticleSystemComponent.h"
#include "Components/PointLightComponent.h"
#include "Components/SkeletalMeshComponent.h"
#include "Components/MechaMovementComponent.h"
#include "Components/MechaCombatComponent.h"
#include "Components/MechaSpringArmComponent.h"
#include "Collision/CollisionQueryParams.h"
#include "Collision/HitResult.h"
#include "Collision/Ray.h"
#include "Engine/World.h"
#include "Math/RandomStream.h"
#include "Asset/AssetManager.h"
#include "Particles/ParticleEmitterInstance.h"
#include "Particles/ParticleHelper.h"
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
#include <cmath>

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
        RegisterMaterial("MechaPlasmaAtlas", "PlasmaAtlas", true, false, true);
        RegisterSoftPlumeMaterial();
        Plume = Load("PlasmaPlume"); ContactGlow = Load("PlasmaContactGlow");
        Quick = Load("Quick"); Start = Load("AssaultStart"); End = Load("End");
        const char* Bones[] = {"BD_Spine2","BD_Spine2","LG_LeftLeg","LG_RightLeg","BD_Hips","BD_Hips"};
        const FVector Offsets[] = {FVector(-.45f,-.23f,.40f),FVector(-.45f,.23f,.40f),
            FVector(-.16f,0,-.25f),FVector(-.16f,0,-.25f),FVector(.32f,-.50f,0),FVector(.32f,.50f,0)};
        auto* Skel = Owner.GetSkeletalMeshComponent();
        Ready = Plume && Quick && Start && End && Skel && Skel->GetSkeletalMesh();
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
            if (ContactGlow) FloorGlow[i] = Create(std::format("PlasmaFloorGlow{}", i));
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
        for (auto* Glow : FloorGlow)
            if (Glow && !Glow->GetEmitterInstances().IsEmpty()) Glow->ResetParticles();
        for(auto& N:Nozzles)
        {
            N.JetAlpha = 0;
            if (N.Loop && !N.Loop->GetEmitterInstances().IsEmpty()) N.Loop->ResetParticles();
            for (auto* C : {N.Burst, N.Tail}) if (C)
            {
                C->DeactivateSystem();
                if (Clear) C->ResetParticles();
            }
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
        const bool Exhaust=Allowed&&((Mode==3&&Next!=3&&Next!=2)||((Mode==1||Mode==2)&&Next==0));
        if(AssaultEntry){AssaultTime=0;++AssaultStarts;}
        if(Next==3)AssaultTime+=DT;
        if(QuickEntry)++QuickStarts;
        if(Enter)KRS_LOG(Info,"[MechaBoostFX] {} -> {} quick={} assault={}",Mode,Next,QuickStarts,AssaultStarts);
        Mode=Next;Emitting=0;
        PlasmaTime += DT;
        const float Launch=std::max(Owner.GetMechaCameraArm()->GetAssaultStartDuration(),.001f);
        const float LaunchAlpha=std::clamp(AssaultTime/Launch,0.f,1.f);
        Audio.Update(DT,Mode,QuickEntry,AssaultEntry,LaunchAlpha,Allowed);
        FVector Drive=Drop?Owner.GetDropBoostDirection():M->GetDriveDirection();
        if(!Drop&&Owner.GetMechaCombat()->IsDashTravel())Drive=Owner.GetMechaCombat()->GetDashDirection();
        if(Mode==4)Drive=FVector(0,0,1);
        if(Drive.SizeSquared()<.001f)Drive=LastDrive;
        else LastDrive=Drive.GetSafeNormal();
        const FVector LocalDrive=Owner.GetActorQuat().Inverse().RotateVector(Drive.GetSafeNormal());
        const bool ReverseThrust = Mode != 4 && LocalDrive.X < -0.45f;
        FVector ExhaustDir = -Drive.GetSafeNormal();
        if (ReverseThrust) ExhaustDir = (ExhaustDir + FVector(0, 0, -0.62f)).GetSafeNormal();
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
            if (Enter && Mode == 4)
            {
                for (auto* C : {N.Burst, N.Tail})
                    if (!C->GetEmitterInstances().IsEmpty()) C->ResetParticles();
                if (i >= 2) N.JetAlpha = 0.0f;
            }
            for(auto* C:{N.Burst,N.Tail})
            {
                C->SetWorldLocationAndRotation(Location,C==N.Burst?N.BurstRotation:N.TailRotation,false);
                C->SetWorldScale3D(FVector(N.Scale,N.Scale,N.Scale));
            }
            bool Selected=Mode==4 ? i<2 : i<4;
            if (ReverseThrust)
            {
                Selected = i >= 4;
            }
            else if(Mode==2)
            {
                if(std::abs(LocalDrive.Y)>.65f)Selected=(i==2||i==3||i==(LocalDrive.Y>0?4:5));
            }
            const bool PlumeOn = Selected && Mode != 0;
            UpdatePlume(i, Location, ExhaustDir, PlumeOn, LaunchAlpha, DT);
            if (PlumeOn) ++Emitting;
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
            for(auto* C:{N.Burst,N.Tail})C->TickComponent(DT);
        }
    }

private:
    struct FNozzle
    {
        int Bone=-1;FVector Offset,Local;FRotator BurstRotation,TailRotation;float Scale=1;bool Bound=false;
        FVector JetDir=FVector::ZeroVector;
        float JetLength=0, JetWidth=0, JetAlpha=0;
        float TailLengthScale = 1.0f;
        bool bLastRising = false;
        UParticleSystemComponent *Loop=nullptr,*Burst=nullptr,*Tail=nullptr;
    };
    std::array<FNozzle,6> Nozzles;
    std::array<UPointLightComponent*,2> RiseLights{};
    std::array<UParticleSystemComponent*,2> FloorGlow{};
    AMechaCharacter& Owner;
    FMechaBoostAudio Audio;
    UParticleSystem *Plume=nullptr,*ContactGlow=nullptr,*Quick=nullptr,*Start=nullptr,*End=nullptr;
    float AssaultTime=0;int Emitting=0;FVector LastDrive=FVector(1,0,0);
    float PlasmaTime=0;

    static float SampleTailLength(float Time, int32 Nozzle)
    {
        const float SampleTime = Time * (7.0f + 0.59f * Nozzle);
        const uint32 Step = static_cast<uint32>(SampleTime);
        const float Alpha = SampleTime - static_cast<float>(Step);
        const auto Sample = [Nozzle](uint32 Index)
        {
            const uint32 Seed = (Index * 747796405u) ^ (static_cast<uint32>(Nozzle + 1) * 2891336453u);
            return FRandomStream(static_cast<int32>(Seed)).FRandRange(0.72f, 1.0f);
        };
        return FMath::Lerp(Sample(Step), Sample(Step + 1), Alpha * Alpha * (3.0f - 2.0f * Alpha));
    }

    static void SetLayer(FParticleEmitterInstance& Emitter, const FVector& Origin,
        const FLinearColor& Color, float AxialOffset=0.0f, float AxialScale=1.0f)
    {
        if (Emitter.ActiveParticles == 0) Emitter.ForceSpawn(1, Origin, FVector::ZeroVector);
        ParticleHelper::ForEachParticle(Emitter, [&](FBaseParticle& Particle, uint8*)
        {
            Particle.RelativeTime = 0.0f;
            Particle.Location = Particle.OldLocation = FVector(AxialOffset, 0, 0);
            Particle.Color = Particle.BaseColor = Color;
            Particle.Size.X = Particle.BaseSize.X = AxialScale;
        });
    }

    void UpdatePlume(int Index, const FVector& Location, const FVector& ExhaustDir, bool Active,
        float LaunchAlpha, float DT)
    {
        auto& N = Nozzles[Index];
        const bool Rising = Mode == 4 && Index < 2;
        const float Blend = 1.0f - std::exp(-20.0f * DT);
        if (Active)
        {
            N.bLastRising = Rising;
            N.TailLengthScale = SampleTailLength(PlasmaTime, Index);
            FVector Direction = ExhaustDir;
            float Length = 1.24f;
            float Width = 0.62f;
            if (Rising)
            {
                Direction = (FVector(0,0,-1) - Owner.GetActorQuat().GetForwardVector() * 0.16f).GetSafeNormal();
                Width = 0.70f;
            }
            else if (Mode == 1 && Index < 2)
            {
                Direction = (Direction + FVector(0,0,-0.66f)).GetSafeNormal();
            }
            else if (Mode == 2)
            {
                Length = 2.15f;
                Width = 0.92f;
            }
            else if (Mode == 3)
            {
                Length = 1.55f + 1.05f * LaunchAlpha;
                Width = 0.84f;
            }
            if (N.JetAlpha < 0.02f || N.JetDir.Dot(Direction) < -0.6f) N.JetDir = Direction;
            else N.JetDir = FMath::Lerp(N.JetDir, Direction, Blend).GetSafeNormal();

            if (Rising)
            {
                const FVector Knee = Owner.GetSkeletalMeshComponent()->GetBoneWorldMatrix(Nozzles[Index+2].Bone)
                    .TransformPosition(FVector::ZeroVector);
                const float Drop = std::max(0.0f, Location.Z - Knee.Z - 0.05f);
                Length = Drop / std::max(0.25f, -N.JetDir.Z);
            }
            else
            {
                Length *= (0.58f + 0.42f * N.Scale);
                Width *= (0.65f + 0.35f * N.Scale);
            }
            N.JetLength = N.JetAlpha < 0.02f ? Length : FMath::Lerp(N.JetLength, Length, Blend);
            N.JetWidth = N.JetAlpha < 0.02f ? Width : FMath::Lerp(N.JetWidth, Width, Blend);
            if (Rising) N.JetLength = std::min(N.JetLength, Length);
        }

        const bool SpoolingDown = !Active && Mode == 0;
        const float AlphaBlend = SpoolingDown ? 1.0f - std::exp(-9.0f * DT) : Blend;
        N.JetAlpha = FMath::Lerp(N.JetAlpha, Active ? 1.0f : 0.0f, AlphaBlend);
        if (Mode == 2 && Active) N.JetAlpha = std::max(N.JetAlpha, 0.75f);
        const float Spool = SpoolingDown ? std::sqrt(N.JetAlpha) : 1.0f;
        const float DrawLength = N.JetLength * FMath::Lerp(0.12f, 1.0f, Spool);
        const float DrawWidth = N.JetWidth * FMath::Lerp(0.32f, 1.0f, Spool);
        const bool Visible = N.JetAlpha >= 0.02f && DrawLength > 0.01f;
        if (Index < 2)
        {
            if (auto* Light = RiseLights[Index])
            {
                Light->SetVisibility(Visible);
                if (Visible)
                {
                    Light->SetWorldLocation(Location + N.JetDir * (DrawLength * 0.42f), false);
                    Light->SetIntensity(N.JetAlpha * (N.bLastRising ? 1.05f : 0.62f));
                }
            }
            UpdateFloorGlow(Index, Location, N.bLastRising && Visible, DrawLength * N.TailLengthScale, DT);
        }
        if (!Visible)
        {
            if (!N.Loop->GetEmitterInstances().IsEmpty()) N.Loop->ResetParticles();
            return;
        }

        FRotator Rotation;
        Rotation.LookDirection(N.JetDir);
        N.Loop->SetWorldLocationAndRotation(Location, Rotation, false);
        N.Loop->SetWorldScale3D(FVector(DrawLength, DrawWidth, DrawWidth));
        if (N.Loop->GetEmitterInstances().IsEmpty()) N.Loop->SetTemplate(Plume);
        const auto& Layers = N.Loop->GetEmitterInstances();
        if (Layers.Num() == 3)
        {
            const float Pulse = std::sin(PlasmaTime * 23.0f + Index * 0.31f);
            SetLayer(*Layers[0], Location, FLinearColor(0.86f, 1.06f, 1.16f, N.JetAlpha * 0.86f));
            SetLayer(*Layers[1], Location, FLinearColor(0.48f, 0.86f, 1.1f, N.JetAlpha * (0.56f + 0.06f * Pulse)),
                0.0f, N.TailLengthScale);
            SetLayer(*Layers[2], Location, FLinearColor(0.65f, 1.02f, 1.14f, N.JetAlpha * (0.19f + 0.04f * Pulse)),
                0.035f * Pulse, N.TailLengthScale);
        }
        N.Loop->TickComponent(DT);
    }

    void UpdateFloorGlow(int Index, const FVector& Location, bool Active, float Length, float DT)
    {
        auto* Glow = FloorGlow[Index];
        if (!Glow) return;
        const auto& N = Nozzles[Index];
        constexpr float ContactRange = 0.45f;
        FHitResult Hit;
        if (!Active || !Owner.GetWorld()->RaycastSingle(FRay(Location, N.JetDir), Hit,
                Length + ContactRange, ECollisionChannel::WorldStatic, FCollisionQueryParams(&Owner))
            || Hit.ImpactNormal.Z < 0.5f)
        {
            if (!Glow->GetEmitterInstances().IsEmpty()) Glow->ResetParticles();
            return;
        }
        const FVector Normal = Hit.ImpactNormal.GetSafeNormal();
        const FVector Tangent = FVector(0,1,0).Cross(Normal).GetSafeNormal();
        FMatrix Basis = FMatrix::Identity;
        Basis.SetAxis(0, Tangent);
        Basis.SetAxis(1, Normal.Cross(Tangent));
        Basis.SetAxis(2, Normal);
        const FVector Center = Hit.ImpactPoint + Normal * 0.025f;
        const float Fade = std::clamp(1.0f - (Hit.Distance - Length) / ContactRange, 0.0f, 1.0f);
        Glow->SetWorldLocationAndRotation(Center, FQuat(Basis).ToFRotator(), false);
        Glow->SetWorldScale3D(FVector(0.72f, 0.52f, 1.0f));
        if (Glow->GetEmitterInstances().IsEmpty()) Glow->SetTemplate(ContactGlow);
        const auto& Layers = Glow->GetEmitterInstances();
        if (!Layers.IsEmpty())
            SetLayer(*Layers[0], Center, FLinearColor(0.45f, 0.88f, 1.12f, N.JetAlpha * Fade * 0.75f));
        Glow->TickComponent(DT);
    }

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
    static void RegisterSoftPlumeMaterial()
    {
        constexpr const char* Name = "MechaPlasmaSoft";
        if (UAssetManager::FindLoadedAsset(Name)) return;
        RegisterMaterial(Name, "PlasmaAtlas", true, false, true);
        auto* Material = Cast<UMaterial>(UAssetManager::FindLoadedAsset(Name));
        if (!Material) return;
        const EMaterialExpressionType Types[] = {
            EMaterialExpressionType::TextureCoordinate, EMaterialExpressionType::TextureSample,
            EMaterialExpressionType::Custom, EMaterialExpressionType::VertexColor,
            EMaterialExpressionType::Multiply, EMaterialExpressionType::MaterialOutput
        };
        for (int32 Index = 0; Index < 6; ++Index)
        {
            auto& Node = Material->ExpressionNodes.AddDefaulted_GetRef();
            Node.Id = Index + 1;
            Node.Type = Types[Index];
        }
        Material->ExpressionNodes[1].TexturePath = "Textures/AC6Boost/PlasmaAtlas.png";
        Material->ExpressionNodes[1].bSRGB = false;
        Material->ExpressionNodes[2].CustomOutputType = EMaterialValueType::Vector4;
        Material->ExpressionNodes[2].CustomCode = "SampleSoftPlasmaPlume(GraphTexture0, ColorSampler, A, B)";
        Material->ExpressionConnections = {
            {1,0,2,0}, {1,0,3,0}, {2,0,3,1}, {3,0,5,0}, {4,0,5,1}, {5,0,6,0}
        };
        Material->OutputNodeId = 6;
    }

    static void RegisterMaterial(const char* Name,const char* Texture,bool Mesh,bool Alpha,bool Atlas=false)
    {
        if(UAssetManager::FindLoadedAsset(Name))return;
        auto* T=UAssetManager::GetAssetByPath<UTexture2D>(std::format("Textures/AC6Boost/{}.{}",Texture,Atlas?"png":"dds"));
        if(!T){KRS_LOG(Error,"[MechaBoostFX] missing {}",Texture);return;}
        auto* M=NewObject<UMaterial>();
        M->PSOType=Mesh?EPSOType::StaticMesh_Additive:Alpha?EPSOType::Particle_AlphaBlend:EPSOType::Particle_Additive;
        M->Shader=FRenderResourceManager::GetShaderProgram(Mesh?"EngineResources/Shaders/StaticMeshTranslucentShader.hlsl":"EngineResources/Shaders/ParticleSpriteShader.hlsl");
        M->Textures.Add(T);M->BlendState=Alpha?EBlendState::AlphaBlend:EBlendState::ParticleAdditive;
        M->DepthStencilState=EDepthStencilState::ReadOnly;M->SamplerState=Mesh&&!Atlas?ESamplerState::LinearWrap:ESamplerState::LinearClamp;
        if(Mesh){if(!Atlas)M->UVScrollSpeed=FVector2(0,-1.7f);M->ParamLayout=EMaterialParamLayout::StaticMesh;M->ParamBuffer=RenderCommand::CreateConstantBuffer(sizeof(FStaticMeshMaterialParams));}
        UAssetManager::Get().RegisterAsset(Name,M);
    }
};
