#include "EnginePCH.h"
#include "MechaCombatComponent.h"
#include "Gameplay/Animation/MechaAnimInstance.h"
#include "Components/AudioComponent.h"
#include "Camera/CameraComponent.h"
#include "Camera/PlayerCameraManager.h"
#include "Camera/CameraShakeBase.h"
#include "MechaDamageReceiverComponent.h"
#include "MechaLockOnComponent.h"
#include "Components/CapsuleComponent.h"
#include "MechaMovementComponent.h"
#include "Gameplay/Actor/MechaCharacter.h"
#include "Gameplay/Actor/MechaTrainingDummy.h"
#include "Components/StaticMeshComponent.h"
#include "Components/SkeletalMeshComponent.h"
#include "GameFramework/PlayerController.h"
#include "Engine/World.h"
#include "Engine/GameInstance.h"
#include "Engine/GameplayStatics.h"
#include "GameFramework/GameMode.h"
#include "Engine/Level.h"
#include "Asset/AssetManager.h"
#include "Render/LineBatcher.h"
#include <algorithm>
#include <cmath>
#include <fstream>
#include "Core/Misc/Paths.h"
#include "MechaMeleeTiming.h"
#include "Gameplay/Actor/MechaBarrier.h"
#include "Components/ParticleSystemComponent.h"
#include "Particles/ParticleEmitterInstance.h"
#include "Particles/ParticleMeshEmitterInstance.h"
#include "Particles/ParticleRibbonEmitterInstance.h"
#include "Particles/ParticleHelper.h"
#include "Render/Material.h"
#include "Render/RenderResourceManager.h"
namespace
{
    constexpr float CrescentAfterimageInterval = 0.045f;
    constexpr int32 CrescentAfterimageLimit = 8;

    FBaseParticle* SpawnCrescent(FParticleEmitterInstance& Emitter, const FVector& Position,
        const FVector& Rotation)
    {
        const int32 PreviousCount = Emitter.ActiveParticles;
        Emitter.ForceSpawn(1, Position, FVector::ZeroVector);
        if (Emitter.ActiveParticles == PreviousCount) return nullptr;

        auto& MeshEmitter = static_cast<FParticleMeshEmitterInstance&>(Emitter);
        auto* Particle = reinterpret_cast<FBaseParticle*>(Emitter.ParticleData
            + Emitter.ParticleIndices[PreviousCount] * Emitter.ParticleStride);
        MeshEmitter.GetMeshRotationPayload(*Particle).Rotation = Rotation;
        return Particle;
    }

    void RandomizeDashSparkRotation(FParticleEmitterInstance& E,int First)
    {
        int Index=0;
        ParticleHelper::ForEachParticle(E,[&](FBaseParticle& P,uint8*)
        {
            if(Index++<First)return;
            P.Rotation=E.RandomStream.GetFraction()*2*PI;
            P.BaseRotationRate=P.RotationRate=(E.RandomStream.GetFraction()-.5f)*8;
        });
    }
    FQuat BladeBasis(FVector Axis, FVector Edge)
    {
        Axis=Axis.GetSafeNormal(); Edge=(Edge-Axis*Axis.Dot(Edge)).GetSafeNormal();
        FMatrix M=FMatrix::Identity; M.SetAxis(0,Axis); M.SetAxis(1,Edge.Cross(Axis)); M.SetAxis(2,Edge);
        return FQuat(M).Normalized();
    }
}
bool UMechaCombatComponent::IsQuickModePlayer() const
{
    auto* M=Robot();auto* W=GetWorld();
    if(!M||!W||!M->GetController()||W->GetPlayerController()!=M->GetController())return false;
    const UGameInstance* Game=UGameplayStatics::GetGameInstance(W);
    return Game&&Game->GetValue("DropZoneQuickMode",0.0)>=1.0;
}
AMechaCharacter* UMechaCombatComponent::Robot() const {return Cast<AMechaCharacter>(GetOwner());}
void UMechaCombatComponent::BeginPlay()
{
    auto* M=Robot();if(!M)return;
    HUDSettings.Load();
    KillAudio=Cast<UAudioComponent>(M->AddComponent(UAudioComponent::StaticClass(),"MechaKillAudio"));
    KillAudio->SoundPath="Audio/MechaKillConfirm.wav";KillAudio->bAllowSpatialization=false;KillAudio->VolumeMultiplier=HUDSettings.KillVolume;
    ChargeAudio=Cast<UAudioComponent>(M->AddComponent(UAudioComponent::StaticClass(),"ChargeHum"));
    ChargeAudio->SoundPath="Audio/MechaChargeHum.wav";ChargeAudio->bLooping=true;ChargeAudio->bAllowSpatialization=false;ChargeAudio->VolumeMultiplier=.15f;
    ChargeStageAudio=Cast<UAudioComponent>(M->AddComponent(UAudioComponent::StaticClass(),"ChargeStage"));
    ChargeStageAudio->SoundPath="Audio/MechaChargeStage.wav";ChargeStageAudio->bAllowSpatialization=false;ChargeStageAudio->VolumeMultiplier=.3f;
    if(!UAssetManager::FindLoadedAsset("MechaChargeEdgeAlpha"))
    {
        auto* Material=NewObject<UMaterial>();
        Material->CopySettingsFrom(*UAssetManager::GetAssetByPath<UMaterial>("ParticleBeamAdditive"));
        Material->PSOType=EPSOType::Particle_AlphaBlend;Material->BlendState=EBlendState::AlphaBlend;
        UAssetManager::Get().RegisterAsset("MechaChargeEdgeAlpha",Material);
    }
    ChargeGlow=Cast<UParticleSystemComponent>(M->AddComponent(UParticleSystemComponent::StaticClass(),"ChargeBladeGlow"));
    if(auto* FX=UAssetManager::LoadParticleSystem("Particles/MechaChargeEdge1.particle"))ChargeGlow->InitializeSystem(FX);
    ChargeGlow->DeactivateSystem();
    ChargeSparks=Cast<UParticleSystemComponent>(M->AddComponent(UParticleSystemComponent::StaticClass(),"ChargeBladeSparks"));
    if(auto* FX=UAssetManager::LoadParticleSystem("Particles/MechaChargeSparks1.particle"))ChargeSparks->InitializeSystem(FX);
    ChargeSparks->DeactivateSystem();
    ChargeGlow->SetComponentTickEnabled(false);ChargeSparks->SetComponentTickEnabled(false);
    SwordTrail=Cast<UParticleSystemComponent>(M->AddComponent(UParticleSystemComponent::StaticClass(),"SwordSwingTrail"));
    if(auto* FX=UAssetManager::LoadParticleSystem("Particles/MechaSwordSwing.particle"))SwordTrail->InitializeSystem(FX);
    SwordTrail->SetComponentTickEnabled(false);SwordTrail->DeactivateSystem();
    auto* Crescent = UAssetManager::LoadParticleSystem("Particles/MechaHeavySlash1.particle");
    for(int I=0;I<8;++I)
    {
        FChargeWave W;
        W.Effect=Cast<UParticleSystemComponent>(M->AddComponent(UParticleSystemComponent::StaticClass(),FName(std::format("ChargeWave{}",I))));
        if (Crescent) W.Effect->InitializeSystem(Crescent);
        W.Effect->DeactivateSystem();Waves.Add(W);
    }
    // 검기 적중 스파크 풀 (월드 공간 파티클이라 메카가 움직여도 맞은 자리에 남는다)
    auto* ImpactTemplate = UAssetManager::LoadParticleSystem("Particles/MechaSlashImpact.particle");
    for(int I=0;I<6&&ImpactTemplate;++I)
    {
        auto* FX=Cast<UParticleSystemComponent>(M->AddComponent(UParticleSystemComponent::StaticClass(),FName(std::format("WaveImpact{}",I))));
        FX->InitializeSystem(ImpactTemplate);FX->DeactivateSystem();ImpactFX.Add(FX);
    }
    Weapon=Cast<UStaticMeshComponent>(M->AddComponent(UStaticMeshComponent::StaticClass(),"MechaTrainingBlade"));
    Weapon->SetStaticMesh(UAssetManager::GetAssetByPath<UStaticMesh>("FBX/Mech_Sword_1/Mech_Sword_1_Static.fbx.bin"));
    if(!Weapon->GetStaticMesh())Weapon->SetStaticMesh(UAssetManager::GetAssetByPath<UStaticMesh>("Cube"));
    if(const auto* Data=Weapon->GetMeshData())
    {
        TArray<FVector> Grip,Blade,EdgeVertices,MainVertices;
        for(const auto& Section:Data->Sections)
        {
            if(Section.MaterialSlotIndex>=uint32(Data->MaterialSlots.Num()))continue;
            const FString Name=Data->MaterialSlots[Section.MaterialSlotIndex].Name;
            const bool IsGrip=Name.find("Grip")!=FString::npos;
            const bool IsBlade=Name.find("Blade_Main")!=FString::npos||Name.find("Blade_Edge")!=FString::npos;
            if(!IsGrip&&!IsBlade)continue;
            for(uint32 I=Section.StartIndex;I<Section.StartIndex+Section.IndexCount && I<uint32(Data->Indices.Num());++I)
            {
                const uint32 V=Data->Indices[I];if(V>=uint32(Data->Vertices.Num()))continue;
                if(IsGrip)Grip.Add(Data->Vertices[V].Position);
                if(IsBlade)Blade.Add(Data->Vertices[V].Position);
                if(Name.find("Blade_Edge")!=FString::npos)EdgeVertices.Add(Data->Vertices[V].Position);
                if(Name.find("Blade_Main")!=FString::npos)MainVertices.Add(Data->Vertices[V].Position);
            }
        }
        if(!Grip.IsEmpty()&&!Blade.IsEmpty())
        {
            WeaponBase=FVector::ZeroVector;for(const auto& V:Grip)WeaponBase+=V;WeaponBase/=float(Grip.Num());
            FVector Mean;for(const auto& V:Blade)Mean+=V;Mean/=float(Blade.Num());
            FVector Axis=(Mean-WeaponBase).GetSafeNormal();
            for(int I=0;I<24;++I){FVector Next;for(const auto& V:Blade){const auto D=V-Mean;Next+=D*D.Dot(Axis);}if(Next.SizeSquared()>SMALL_NUMBER)Axis=Next.GetSafeNormal();}
            if(Axis.Dot(Mean-WeaponBase)<0)Axis=-Axis;
            float Min=1.e10f,Max=-1.e10f;for(const auto& V:Blade){const float D=(V-WeaponBase).Dot(Axis);Min=std::min(Min,D);Max=std::max(Max,D);}
            BladeLocalStart=WeaponBase+Axis*std::max(Min,0.0f);BladeLocalTip=WeaponBase+Axis*Max;WeaponNativeLength=std::max(Max,.001f);
            FVector EdgeMean,MainMean;
            for(const auto& V:EdgeVertices)EdgeMean+=V;
            for(const auto& V:MainVertices)MainMean+=V;
            const FVector ToEdge=EdgeVertices.IsEmpty()||MainVertices.IsEmpty()?FVector(0,0,1):
                EdgeMean/float(EdgeVertices.Num())-MainMean/float(MainVertices.Num());
            WeaponCorrection=BladeBasis(Axis,ToEdge).Inverse();
            // Cross sections of the imported blade, in weapon local space.
            // The outline follows both cutting edges, including the broad tip.
            const FVector Across=(ToEdge-Axis*Axis.Dot(ToEdge)).GetSafeNormal();
            const float Begin=std::max(Min,0.f),Length=Max-Begin;
            for(int Side=0;Side<2;++Side)for(int J=0;J<5;++J)
            {
                const float Along=Begin+Length*float(J)/4.f;
                float Nearest=1.e10f;for(const auto& V:Blade)Nearest=std::min(Nearest,std::abs((V-WeaponBase).Dot(Axis)-Along));
                float Extent=Side==0?1.e10f:-1.e10f;
                for(const auto& V:Blade)if(std::abs((V-WeaponBase).Dot(Axis)-Along)<=Nearest+Length*.035f)
                {
                    const float E=(V-WeaponBase).Dot(Across);Extent=Side==0?std::min(Extent,E):std::max(Extent,E);
                }
                BladeOutline.Add(WeaponBase+Axis*Along+Across*Extent);
            }
            KRS_LOG(Info,"[MechaSword] grip vertices={} blade vertices={} grip=({},{},{}) native reach={} blade start={}",Grip.Num(),Blade.Num(),WeaponBase.X,WeaponBase.Y,WeaponBase.Z,WeaponNativeLength,Min);
        }
        else
        {
            KRS_LOG(Warning,"[MechaSword] Missing Grip/Blade material sections; using explicit fallback axis");
            WeaponBase=Data->AABB.Min;BladeLocalStart=WeaponBase;BladeLocalTip=Data->AABB.Max;WeaponNativeLength=(BladeLocalTip-WeaponBase).Size();
        }
    }
    // This calibration was exported through the same FBX axis/unit conversion as the skeleton.
    std::ifstream File(FPaths::ProjectContentDir()/"Animations/Mecha/BladeGrip.json");
    const auto Data=nlohmann::json::parse(File,nullptr,false);
    auto ReadVector=[&](const char* Key,FVector& V)
    {
        if(!Data.is_object()||!Data.contains(Key))return false;
        const auto& A=Data[Key];if(!A.is_array()||A.size()!=3)return false;
        for(int I=0;I<3;++I){if(!A[I].is_number())return false;V[I]=A[I].get<float>();if(!std::isfinite(V[I]))return false;}
        return true;
    };
    FVector Axis,Edge;
    if(ReadVector("Grip",GripPoint)&&ReadVector("BladeAxis",Axis)&&ReadVector("CuttingEdge",Edge)&&
        Axis.SizeSquared()>.9f&&Edge.SizeSquared()>.9f&&std::abs(Axis.Dot(Edge))<.01f)
    {
        HandToBlade=BladeBasis(Axis,Edge);bCalibratedGrip=true;
        KRS_LOG(Info,"[MechaSword] B123 grip/edge calibration loaded");
    }
    else KRS_LOG(Error,"[MechaSword] BladeGrip.json missing/invalid; check the melee asset installation");
    Weapon->SetCollisionEnabled(ECollisionEnabled::NoCollision);
    Weapon->SetVisibility(false);
    SlashAudio=Cast<UAudioComponent>(M->AddComponent(UAudioComponent::StaticClass(),"MechaSlashAudio"));SlashAudio->SoundPath="Audio/MechaSlash.wav";SlashAudio->VolumeMultiplier=.3f;
    ImpactAudio=Cast<UAudioComponent>(M->AddComponent(UAudioComponent::StaticClass(),"MechaImpactAudio"));ImpactAudio->SoundPath="Audio/MechaImpact.wav";ImpactAudio->VolumeMultiplier=HUDSettings.HitVolume;
    ImpactAudio->bAllowSpatialization=false;
}
void UMechaCombatComponent::ClearHitFeedback()
{
    Feedback=PendingSound=EMechaFeedback::None;
    FeedbackRemaining=RingEmphasisRemaining=FeedbackMergeLeft=HitSoundLeft=KillSoundLeft=0;
    bFeedbackRefreshed=bRingRefreshed=false;
    if(ImpactAudio)ImpactAudio->Stop();if(KillAudio)KillAudio->Stop();
}
void UMechaCombatComponent::RecordHitFeedback(EMechaFeedback Kind)
{
    auto* M=Robot();auto* PC=M?M->GetController():nullptr;
    if(Kind==EMechaFeedback::None||!PC||PC!=GetWorld()->GetPlayerController()||PC->GetPawn()!=M)return;
    if(Kind>PendingSound)PendingSound=Kind;
    if(FeedbackRemaining>0&&(Kind<Feedback||(Kind==Feedback&&FeedbackMergeLeft>0)))return;
    Feedback=Kind;FeedbackMergeLeft=HUDSettings.MergeInterval;bFeedbackRefreshed=true;
    FeedbackRemaining=Kind==EMechaFeedback::Kill?HUDSettings.KillDuration:Kind==EMechaFeedback::StrongHit?HUDSettings.StrongHitDuration:
        Kind==EMechaFeedback::Hit?HUDSettings.HitDuration:HUDSettings.BlockedDuration;
    if(Kind==EMechaFeedback::StrongHit){RingEmphasisRemaining=HUDSettings.RingEmphasisDuration;bRingRefreshed=true;}
}
void UMechaCombatComponent::AddDamagePopup(const FVector& Position,float Damage,bool bStrong)
{
    auto* M=Robot();auto* PC=M?M->GetController():nullptr;
    if(!PC||PC!=GetWorld()->GetPlayerController()||PC->GetPawn()!=M||!std::isfinite(Damage)||Damage<=0)return;
    DamagePopupSeed=DamagePopupSeed*1664525u+1013904223u;
    FDamagePopup P;P.Position=Position;P.Damage=Damage;P.bStrong=bStrong;
    P.OffsetX=(float((DamagePopupSeed>>8)&1023)/1023.f-.5f)*70.f;
    if(DamagePopups.Num()>=12)DamagePopups.RemoveAt(0);
    DamagePopups.Add(P);
}
void UMechaCombatComponent::UpdateHitFeedback(float DT)
{
    if(!std::isfinite(DT)||DT<=0)return;
    for(int I=DamagePopups.Num()-1;I>=0;--I)if((DamagePopups[I].Age+=DT)>=DamagePopupLife)DamagePopups.RemoveAt(I);
    auto* M=Robot();auto* PC=M?M->GetController():nullptr;
    if(!PC||PC!=GetWorld()->GetPlayerController()||PC->GetPawn()!=M){ClearHitFeedback();return;}
    // An event generated this frame must reach at least one rendered frame, even after a loading hitch.
    if(!bFeedbackRefreshed){FeedbackRemaining=std::max(0.f,FeedbackRemaining-DT);FeedbackMergeLeft=std::max(0.f,FeedbackMergeLeft-DT);}
    if(!bRingRefreshed)RingEmphasisRemaining=std::max(0.f,RingEmphasisRemaining-DT);
    bFeedbackRefreshed=bRingRefreshed=false;
    HitSoundLeft=std::max(0.f,HitSoundLeft-DT);KillSoundLeft=std::max(0.f,KillSoundLeft-DT);
    if(FeedbackRemaining<=0)Feedback=EMechaFeedback::None;
    // Choose only after all combat sources have reported. Kill supersedes hit audio in this frame.
    if(PendingSound==EMechaFeedback::Kill)
    {
        if(ImpactAudio)ImpactAudio->Stop();
        if(KillSoundLeft<=0&&KillAudio){KillAudio->Play();KillSoundLeft=HUDSettings.KillSoundInterval;++KillSoundCount;}
        HitSoundLeft=HUDSettings.HitSoundInterval;
    }
    else if(PendingSound>=EMechaFeedback::Hit&&HitSoundLeft<=0&&KillSoundLeft<=0&&Feedback!=EMechaFeedback::Kill&&ImpactAudio)
    {ImpactAudio->Play();HitSoundLeft=HUDSettings.HitSoundInterval;++HitSoundCount;}
    PendingSound=EMechaFeedback::None;
}
TArray<UMechaDamageReceiverComponent*> UMechaCombatComponent::Targets() const
{
    TArray<UMechaDamageReceiverComponent*> Result;
    for(auto* Level:GetWorld()->GetLevels())for(auto* A:Level->GetActors())
        if(A!=GetOwner()&&!GetWorld()->IsPendingDestroy(A))for(auto* C:A->GetComponents())
            if(auto* R=Cast<UMechaDamageReceiverComponent>(C))Result.Add(R);
    return Result;
}
bool UMechaCombatComponent::Visible(AActor* Target,const FVector& Point) const
{
    const FVector From=Robot()->GetActorLocation(),D=Point-From;
    if(D.Size()<.01f)return true;
    FHitResult Hit;
    if(!GetWorld()->RaycastSingle(FRay{From,D.GetSafeNormal()},Hit,D.Size(),ECollisionChannel::Camera,FCollisionQueryParams(GetOwner())))return true;
    return Hit.HitComponent&&Hit.HitComponent->GetOwner()==Target;
}
void UMechaCombatComponent::SetAttackHeld(bool Held)
{
    if(!Held){if(bAttackHeld)bQueued=false;bAttackHeld=false;bRequireRelease=false;return;}
    if(!bRequireRelease)bAttackHeld=true;
}
FVector UMechaCombatComponent::GetGripWorld() const
{
    return Weapon?Weapon->GetWorldMatrix().TransformPosition(WeaponBase):FVector::ZeroVector;
}
float UMechaCombatComponent::GetTipError() const
{
    return Weapon?(Weapon->GetWorldMatrix().TransformPosition(BladeLocalTip)-LastTip).Size():1000.0f;
}
namespace { bool MechaSkillPlaying(AMechaCharacter* M){ auto* A=M?M->GetMechaAnimInstance():nullptr; return A&&A->IsSkillPlaying(); } }
bool UMechaCombatComponent::RequestAttack()
{
    if(IsDashSkill()||IsChargeSkill())return false;
    if(MechaSkillPlaying(Robot()))return false; // 1·2·3번 스킬 동작 중
    auto* M=Robot();if(!M || M->IsMechaDestroyed() || M->IsDebugControlsOpen() || !M->GetController() || M->GetController()->GetPawn()!=M)return false;
    if(GetWorld()->GetGameMode()&&!GetWorld()->GetGameMode()->AllowsPlayerControllerInput())return false;
    if(IsAttacking())
    {
        if(Elapsed>=Windup*.5f && Combo<3){bQueued=true;Message="다음 베기 예약";return true;}
        Message="입력 예약 구간이 아닙니다";return false;
    }
    return Start(1);
}
bool UMechaCombatComponent::Start(int Index)
{
    auto* M=Robot();auto* Move=M->GetMechaMovement();
    if(Move->IsQuickBoosting()){Message="퀵부스트 중 공격 대기";return false;}
    const bool FromAssault=Move->IsAssaultBoosting();
    if(FromAssault){Move->BeginAttackGlide();M->NotifyCameraBoost(Move->AttackGlideDuration);}
    const auto Timing=MechaMeleeTiming(Index);
    Windup=Timing.StrikeStart*TimingScale.X;
    Active=(Timing.StrikeEnd-Timing.StrikeStart)*TimingScale.Y;
    Recovery=(Timing.End-Timing.StrikeEnd)*TimingScale.Z;
    ClockCarry=0;
    Combo=Index;Elapsed=0;FrameStartTime=0;bQueued=false;bHadBlade=false;bWasActive=false;
    HitActors.Reset();Trail.Reset();HitCount=DuplicateCount=0;++AttackId;
    FVector Dir=Move->GetMoveIntent();
    if(Dir.SizeSquared()<.01f)Dir=M->GetController()->ControlRotation.Quaternion().GetForwardVector();
    if(Move->IsAttackGliding())Dir=Move->GetAttackGlideDirection();
    Dir.Z=0;if(Dir.SizeSquared()<.001f)Dir=M->GetActorQuat().GetForwardVector();Dir=Dir.GetSafeNormal();
    AttackYaw=FMath::RadiansToDegrees(std::atan2(Dir.Y,Dir.X));ApproachLeft=ApproachDistance;
    float Best=6.0f;
    const auto* Anim=M->GetMechaAnimInstance();
    const float StopDistance=Anim&&Anim->HasAttackSequence()?1.8f:2.5f;
    const auto* Locked=M->GetMechaLockOn()->GetTarget();
    if(Locked){const auto D=M->GetMechaLockOn()->GetAimPoint()-M->GetActorLocation();AttackYaw=FMath::RadiansToDegrees(std::atan2(D.Y,D.X));}
    for(auto* R:Targets())
    {
        if(Locked&&R->GetOwner()!=Locked)continue;
        const FVector D=R->GetOwner()->GetActorLocation()-M->GetActorLocation();
        const float Distance=FVector(D.X,D.Y,0).Size();
        if(R->Health<=0||Distance<.01f||Distance>=Best||std::abs(D.Z)>2||!Visible(R->GetOwner(),R->GetOwner()->GetActorLocation()))continue;
        const float Yaw=FMath::RadiansToDegrees(std::atan2(D.Y,D.X));
        if(std::abs(std::remainder(Yaw-AttackYaw,360.0f))>AssistAngle)continue;
        Best=Distance;AttackYaw=Yaw;ApproachLeft=std::min(ApproachDistance,std::max(0.0f,Distance-StopDistance));
    }
    if(Move->IsAttackGliding()||!Move->IsMovingOnGround())ApproachLeft=0;
    else {Move->Velocity.X*=.3f;Move->Velocity.Y*=.3f;}
    Message=std::format("{}타 시작",Combo);return true;
}
void UMechaCombatComponent::Cancel(const FString& Reason,bool bClearSwordTrail)
{
    if(SwordTrail)
    {
        SwordTrail->DeactivateSystem();
        if(bClearSwordTrail)SwordTrail->ResetParticles();
    }
    SwordTrailAttackId=0;
    if(IsChargeSkill())ChargeCooldownLeft=std::max(ChargeCooldownLeft,ChargeEvadeCooldown);
    if(DashPhase==1)DashCooldownLeft=std::max(DashCooldownLeft,.5f);
    if(DashPhase){DashPhase=0;Robot()->GetMechaMovement()->Velocity=FVector::ZeroVector;Robot()->GetMechaLockOn()->HoldCamera(.1f);}
    if(DashRibbon)DashRibbon->DeactivateSystem();
    if(DashBladeRibbon)DashBladeRibbon->DeactivateSystem();
    if(DashSparks)DashSparks->DeactivateSystem();
    if(DashEndSparks)DashEndSparks->DeactivateSystem();
    bCharging=bChargeSlash=false;bChargeNeedsRelease=true;
    if(ChargeAudio)ChargeAudio->Stop();
    if(ChargeGlow){ChargeGlow->DeactivateSystem();ChargeGlow->ResetParticles();}
    if(ChargeSparks){ChargeSparks->DeactivateSystem();ChargeSparks->ResetParticles();}
    bAttackHeld=false;bRequireRelease=true;
    ClockCarry=0;Combo=0;SetTiming(15.f/60*TimingScale.X,9.f/60*TimingScale.Y,35.f/60*TimingScale.Z);Elapsed=0;FrameStartTime=0;bQueued=false;bHadBlade=false;bWasActive=false;HitActors.Reset();Message=Reason;
}
float UMechaCombatComponent::GetSwing() const { return GetSwingAtTime(Elapsed); }
float UMechaCombatComponent::GetSwingAtTime(float Time) const
{
    if(!IsAttacking())return 0;
    const float Sign=Combo==2?-1.0f:1.0f;
    if(Time<Windup)return Sign*(-65.0f*std::clamp(Time/Windup,0.0f,1.0f));
    if(Time<Windup+Active)return Sign*(-65+140*std::clamp((Time-Windup)/Active,0.0f,1.0f));
    return Sign*75*(1-std::clamp((Time-Windup-Active)/Recovery,0.0f,1.0f));
}
void UMechaCombatComponent::Update(float DT)
{
    if(!std::isfinite(DT)||DT<=0)return;
    DashCooldownLeft=std::max(0.f,DashCooldownLeft-DT);
    ChargeCooldownLeft=std::max(0.f,ChargeCooldownLeft-DT);
    if(IsQuickModePlayer()){DashCooldownLeft=0;ChargeCooldownLeft=0;} // 퀵모드: 스킬 재사용 대기시간 없음
    ChargeHitWindowLeft=std::max(0.f,ChargeHitWindowLeft-DT);
    UpdateWaves(DT);
    if(IsDashSkill())return;
    if(bCharging){UpdateCharge(DT);return;}
    if(!IsAttacking()&&bAttackHeld)RequestAttack();
    if(!IsAttacking())return;
    auto* M=Robot();auto* Move=M->GetMechaMovement();
    if(!M->GetController()||M->GetController()->GetPawn()!=M||M->IsDebugControlsOpen()||(GetWorld()->GetGameMode()&&!GetWorld()->GetGameMode()->AllowsPlayerControllerInput())){Cancel("조작 중단");return;}
    const UGameInstance* Game = UGameplayStatics::GetGameInstance(GetWorld());
    const bool bQuickMelee = !bChargeSlash && Game && GetWorld()->GetPlayerController() == M->GetController() &&
        Game->GetValue("DropZoneQuickMode", 0.0) >= 1.0;
    const float AttackRate = bQuickMelee ? 1.5f : 1.0f;
    const float AttackDT = DT * AttackRate;
    const FVector Dir(std::cos(FMath::DegreesToRadians(AttackYaw)),std::sin(FMath::DegreesToRadians(AttackYaw)),0);
    Move->SetFacingIntent(AttackYaw);
    if(bChargeSlash && !bChargeFired)
    {
        const auto Aim=GetChargeAimDirection();
        AttackYaw=FMath::RadiansToDegrees(std::atan2(Aim.Y,Aim.X));Move->SetFacingIntent(AttackYaw);
    }
    FVector Input=Move->GetMoveIntent()*.25f;
    if(Elapsed<Windup && ApproachLeft>0 && Move->IsMovingOnGround() && !Move->IsAttackGliding())
    {
        // The recorded slash crosses the body at closer range than the old arc.
        // Spend the planned approach during preparation, before its strike starts.
        const auto* Anim=M->GetMechaAnimInstance();
        const float Speed=Anim&&Anim->HasAttackSequence()
            ?std::clamp(ApproachLeft/std::max(Windup-Elapsed,.01f),8.0f,12.0f):8.0f;
        const float Amount=std::min(ApproachLeft,Speed*AttackDT);ApproachLeft-=Amount;
        Move->Velocity.X=Dir.X*Amount/DT;Move->Velocity.Y=Dir.Y*Amount/DT;
        Input=Dir*(Speed*AttackRate/std::max(Move->CruiseSpeed*CmToWorld,.01f));
    }
    Move->SetMoveIntent(Input);
    const float Limit=WillContinue()&&Combo<3?std::max(Elapsed,GetChainTime()):Windup+Active+Recovery;
    FrameStartTime=Elapsed;
    const float NextTime=Elapsed+AttackDT+ClockCarry;
    Elapsed=std::min(NextTime,Limit);ClockCarry=std::max(0.f,NextTime-Limit);
    if(bChargeSlash&&!bChargeFired&&Elapsed>=Windup)FireChargeWave();
}
void UMechaCombatComponent::UpdateBlade(float DT)
{
    auto* M=Robot();if(!M||!Weapon||!std::isfinite(DT)||DT<=0)return;
    // Own the tick so new samples use the final animated blade pose this frame.
    if(SwordTrail)SwordTrail->TickComponent(DT);
    auto* Mesh=M->GetSkeletalMeshComponent();auto* Anim=M->GetMechaAnimInstance();
    const int H=Mesh->FindBoneIndex("AR_RightHand");if(H<0)return;
    const FTransform Palm(Mesh->GetBoneWorldMatrix(H));
    const FVector Offset=M->GetActorQuat().RotateVector(GripOffset);
    const FTransform MeshWorld(Mesh->GetWorldMatrix());
    const bool Teleported=bHasHand&&(MeshWorld.Location-PreviousMeshWorld.Location).Size()>6.f;
    if(Teleported&&SwordTrail){SwordTrail->ResetParticles();SwordTrailAttackId=0;}
    if(!bHasHand){PreviousHand=Palm.GetLocalMatrix().TransformPosition(GripPoint)+Offset;PreviousMeshWorld=MeshWorld;bHasHand=true;}
    const bool Animated=IsAttacking()&&Anim&&Anim->HasAttackSequence();
    const bool HandDriven=Anim&&Anim->HasAttackSequence();
    const float Old=IsAttacking()?FrameStartTime:0,End=IsAttacking()?Elapsed:0;
    if(IsAttacking()&&Old<Windup&&End>=Windup&&SlashAudio)SlashAudio->Play();
    auto BladeRotation=[&](const FTransform& Hand,float Time)
    {
        if(HandDriven)return (Hand.Rotation*HandToBlade*WeaponCorrection).Normalized();
        const float Yaw=(IsAttacking()?AttackYaw:M->GetActorRotation().Yaw)+GetSwingAtTime(Time);
        const float A=FMath::DegreesToRadians(Yaw),E=FMath::DegreesToRadians(35.0f);
        FRotator Look;Look.LookDirection(FVector(std::cos(A)*std::cos(E),std::sin(A)*std::cos(E),std::sin(E)));
        return (Look.Quaternion()*FQuat::MakeFromAxisAngle(FVector(1,0,0),PI)*WeaponCorrection).Normalized();
    };
    const float Scale=BladeLength/WeaponNativeLength;
    auto BladePoints=[&](const FTransform& Hand,const FQuat& Q,FVector& B,FVector& T)
    {
        B=Hand.GetLocalMatrix().TransformPosition(GripPoint)+Offset+Q.RotateVector((BladeLocalStart-WeaponBase)*Scale);
        T=Hand.GetLocalMatrix().TransformPosition(GripPoint)+Offset+Q.RotateVector((BladeLocalTip-WeaponBase)*Scale);
    };
    // Evaluate the animation at 240Hz over the elapsed interval. A frame that
    // crosses the entire strike still samples the strike, never the idle return.
    const int Steps=std::max(1,static_cast<int>(std::ceil((End-Old)*240.0f)));
    SampledBladeError=0;
    const auto AllTargets=Targets();
    for(int Step=0;Step<=Steps;++Step)
    {
        const float Alpha=float(Step)/float(Steps),Time=Old+(End-Old)*Alpha;
        FTransform Hand=Palm;
        if(Animated)
        {
            FTransform ComponentPalm;
            if(Anim->SampleAttackAttachment(Time,ComponentPalm))
            {
                FTransform At;
                At.Location=FMath::Lerp(PreviousMeshWorld.Location,MeshWorld.Location,Alpha);
                At.Rotation=FMath::Slerp(PreviousMeshWorld.Rotation,MeshWorld.Rotation,Alpha).Normalized();
                At.Scale=FMath::Lerp(PreviousMeshWorld.Scale,MeshWorld.Scale,Alpha);
                Hand=FTransform(ComponentPalm.GetLocalMatrix()*At.GetLocalMatrix());
            }
        }
        else Hand=Palm;
        const FQuat Q=BladeRotation(Hand,Time);
        FVector B,T;BladePoints(Hand,Q,B,T);
        // 검기·판정용 칼끝: 칼날을 SlashReachScale배로 칼끝 너머까지 늘린다 (칼 메시는 그대로)
        const FVector ReachT=B+(T-B)*std::max(1.0f,SlashReachScale);
        const bool Swing=IsAttacking()&&!IsDashSkill()&&!bCharging&&Time>=Windup&&Time<Windup+Active;
        if(Swing&&!Teleported&&SwordTrail)
        {
            const bool NewTrail=SwordTrailAttackId!=AttackId;
            if(NewTrail)
            {
                SwordTrail->ActivateSystem();SwordTrailAttackId=AttackId;
                SwordTrailLastTime=-1;SwordTrailSamples=0;
                SwordTrailColor=bChargeSlash?GetChargeColor():FVector(.61f,.29f,1);
            }
            if(Time>SwordTrailLastTime+1e-6f)
            {
                const float Life=std::max(.01f,bChargeSlash&&ChargeStage==3?FullChargeTrailLifetime:SwordTrailLifetime);
                const float Brightness=bChargeSlash&&ChargeStage==3?1.15f:1.f;
                const FLinearColor Color(SwordTrailColor.X*Brightness,SwordTrailColor.Y*Brightness,SwordTrailColor.Z*Brightness,.65f);
                AddSwordTrailSample(B, ReachT, DT*(1-Alpha), Life, Color, NewTrail);
                SwordTrailLastTime=Time;
            }
        }
        if(Animated&&Step==Steps)
        {
            FVector LiveB,LiveT;BladePoints(Palm,BladeRotation(Palm,End),LiveB,LiveT);
            SampledBladeError=std::max((B-LiveB).Size(),(T-LiveT).Size());
        }
        if(IsAttacking()&&!IsDashSkill()&&!IsChargeSkill()&&Time>=Windup&&Time<Windup+Active)
        {
            if(Trail.Num()<160)Trail.Add({B,ReachT});
            for(auto* R:AllTargets)
            {
                if(R->Health<=0)continue;
                const FVector Center=R->GetOwner()->GetActorLocation(),Delta=ReachT-B;
                const float Along=std::clamp((Center-B).Dot(Delta)/std::max(Delta.SizeSquared(),.001f),0.0f,1.0f);
                const FVector P=B+Delta*Along;
                const FVector C(Center.X,Center.Y,std::clamp(P.Z,Center.Z-R->HurtHalfHeight+R->HurtRadius,Center.Z+R->HurtHalfHeight-R->HurtRadius));
                if((C-P).Size()>R->HurtRadius+BladeRadius||!Visible(R->GetOwner(),P))continue;
                if(HitActors.Find(R->GetOwner())!=-1){++DuplicateCount;continue;}
                FMechaHit Hit;Hit.Attacker=M;Hit.Damage=Damage*(Combo==3?1.5f:1.0f);Hit.Position=P;Hit.Direction=Delta.GetSafeNormal();Hit.AttackId=AttackId;Hit.Origin=B;Hit.bHasOrigin=true;
                HitActors.Add(R->GetOwner());if(R->ReceiveHit(Hit))++HitCount;
            }
        }
    }
    // 스킬 동작(1·2·3번 키)이 베는 동안: 지금 칼을 따라 검 궤적을 그린다 (공격 판정과 같은 SlashReachScale 길이)
    if(const uint32 SkillKey=Anim?Anim->GetSkillTrailKey():0; SkillKey&&!IsAttacking()&&!Teleported&&SwordTrail)
    {
        const uint64 TrailId=0x8000000000000000ull|SkillKey;
        const bool NewTrail=SwordTrailAttackId!=TrailId;
        if(NewTrail){SwordTrail->ActivateSystem();SwordTrailAttackId=TrailId;SwordTrailSamples=0;SwordTrailColor=FVector(.68f,.32f,1);}
        FVector B,T;BladePoints(Palm,BladeRotation(Palm,End),B,T);
        const FVector ReachT=B+(T-B)*std::max(1.0f,SlashReachScale);
        const FLinearColor Color(SwordTrailColor.X,SwordTrailColor.Y,SwordTrailColor.Z,.65f);
        AddSwordTrailSample(B, ReachT, 0.0f, SkillTrailLifetime, Color, NewTrail);
    }
    const FQuat Q=BladeRotation(Palm,End);
    const FVector Grip=Palm.GetLocalMatrix().TransformPosition(GripPoint)+Offset;
    const FTransform WeaponWorld(Q,Grip-Q.RotateVector(WeaponBase*Scale),FVector(Scale,Scale,Scale));
    Weapon->SetWorldTransform(WeaponWorld.GetLocalMatrix(),false);Weapon->SetVisibility(true);
    LastBase=WeaponWorld.GetLocalMatrix().TransformPosition(BladeLocalStart);
    LastTip=WeaponWorld.GetLocalMatrix().TransformPosition(BladeLocalTip);
    PreviousHand=Grip;PreviousMeshWorld=MeshWorld;
    if(SwordTrail)SwordTrail->RefreshParticleRenderData();
    if(ChargeGlow && (bCharging||(bChargeSlash&&!bChargeFired)))
    {
        FRotator Look;Look.LookDirection((LastTip-LastBase).GetSafeNormal());
        ChargeGlow->SetWorldLocation(LastBase,false);
        for(int Side=0;Side<2;++Side)for(int J=0;J<4;++J)
        {
            const int Segment=Side*4+J;
            const FVector B=BladeOutline.Num()==10?WeaponWorld.GetLocalMatrix().TransformPosition(BladeOutline[Side*5+J]):FMath::Lerp(LastBase,LastTip,J/4.f);
            const FVector T=BladeOutline.Num()==10?WeaponWorld.GetLocalMatrix().TransformPosition(BladeOutline[Side*5+J+1]):FMath::Lerp(LastBase,LastTip,(J+1)/4.f);
            ChargeGlow->SetVectorParameter(std::format("Edge{}Start",Segment),B);
            ChargeGlow->SetVectorParameter(std::format("Edge{}End",Segment),T);
        }
        const float SparkScale=(LastTip-LastBase).Size()/3.f;
        ChargeSparks->SetWorldTransform(FTransform(Look,LastBase,FVector(SparkScale,SparkScale,SparkScale)).GetLocalMatrix(),false);
        // Resolve beam endpoints after the animated hand and sword have moved.
        ChargeGlow->TickComponent(DT);ChargeSparks->TickComponent(DT);

    }
    if(DashBladeRibbon&&IsDashTravel())DashBladeRibbon->SetWorldLocation(LastTip,false);
    if(!IsDashSkill()&&!bCharging&&IsAttacking()&&End>=(WillContinue()&&Combo<3?GetChainTime():Windup+Active+Recovery))
    {
        const int Next=Combo==3?1:Combo+1;const bool Continue=!bChargeSlash&&(bAttackHeld||(bQueued&&Combo<3));
        if(Continue){const float Carry=ClockCarry;if(!Start(Next))Cancel("다음 공격 대기");else ClockCarry=Carry;}
        else Cancel("베기 완료",false);
    }
}
void UMechaCombatComponent::ResetTargets()
{
    Cancel("허수아비 리셋");
    for(auto* R:Targets())if(auto* Dummy=Cast<AMechaTrainingDummy>(R->GetOwner()))Dummy->ResetDummy();
}
void UMechaCombatComponent::ToggleInvincible(){auto T=Targets();if(T.IsEmpty())return;const bool V=!T[0]->bInvincible;for(auto* R:T)R->bInvincible=V;}
void UMechaCombatComponent::ToggleKnockback(){auto T=Targets();if(T.IsEmpty())return;const bool V=!T[0]->bKnockback;for(auto* R:T)R->bKnockback=V;}
void UMechaCombatComponent::SpawnTargets(int Preset)
{
    Cancel("테스트 배치 변경");
    TArray<AActor*> Old;for(auto* R:Targets())if(Cast<AMechaTrainingDummy>(R->GetOwner()))Old.Add(R->GetOwner());
    for(auto* A:Old)GetWorld()->DestroyActor(A);
    auto* M=Robot();const auto Q=M->GetActorQuat();
    const int Count=Preset==0?1:5;
    for(int I=0;I<Count;++I)
    {
        const float Side=Preset==0?0.0f:float(I-2)*1.1f;
        FVector Local(4,Side,0);if(Preset==2)Local=FVector(3+float(I)*.7f,0,0);
        const FTransform T(FRotator(0,0,0),M->GetActorLocation()+Q.RotateVector(Local),FVector(1.0f,1.0f,4.2f));
        GetWorld()->SpawnActor<AMechaTrainingDummy>(FName(std::format("Dummy{}",I+1)),&T);
    }
}
TArray<FString> UMechaCombatComponent::GetDebugRows() const
{
    TArray<FString> R;
    R.Add(std::format("E 돌진 단계 {} | CD {:.1f}s | 리본 {}점",DashPhase,DashCooldownLeft,GetDashRibbonParticles()));
    const auto SparkStats=GetDashSparkStats();
    R.Add(std::format("돌진 스파크 {:.0f}개 | 경로 {:.0f}점 | 종료 {:.0f}개",SparkStats.X,SparkStats.Y,SparkStats.Z));
    R.Add(Robot()->GetMechaLockOn()->GetTarget()?"락온 ON | 휠 클릭 해제, 휠 스크롤 전환":"락온 OFF | 휠 클릭");
    R.Add(std::format("우클릭 {}단계 | {} | {:.2f}s / CD {:.1f}s",ChargeStage,bCharging?"충전":bChargeSlash?"발사":"대기",ChargeTime,ChargeCooldownLeft));
    R.Add(std::format("원거리 피격 {}/2 | 검기 폭 {:.2f}m / 사거리 {:.1f}m",ChargeRangedHits,2*ChargeRadius*ChargeSizeScales[ChargeStage-1],ChargeRange*ChargeRangeScales[ChargeStage-1]));
    R.Add(std::format("검 궤적 {}점 | 관통 {}",GetSwordTrailParticles(),ChargeStage==3?FString("무제한"):std::to_string(std::max(1,int(ChargeTargetLimits[ChargeStage-1])))));
    R.Add(std::format("공격 {}타 | {} | {:.2f}초",Combo,!IsAttacking()?"대기":Elapsed<Windup?"준비":Elapsed<Windup+Active?"판정":"회복",Elapsed));
    if(auto* A=Robot()->GetMechaAnimInstance())R.Add(std::format("B1/B2/B3 ARPG {} | 블렌드 {:.2f} | 샘플 오차 {:.4f}m",A->HasAttackSequence()?"ON":"없음",A->GetAttackBlendWeight(),SampledBladeError));
    int GlowLive=0;if(ChargeGlow)for(const auto* E:ChargeGlow->GetEmitterInstances())GlowLive+=E->ActiveParticles;
    R.Add(std::format("검날 FX {} emitters / {} particles",ChargeGlow?ChargeGlow->GetEmitterInstances().Num():0,GlowLive));
    R.Add(std::format("적중 {}명 | 중복 제외 {}",HitCount,DuplicateCount));
    R.Add(std::format("피해 {:.0f} | 칼 {:.1f}m / 굵기 {:.2f}",Damage,BladeLength,BladeRadius));
    R.Add(std::format("시간 {:.2f} / {:.2f} / {:.2f}",Windup,Active,Recovery));
    R.Add(std::format("접근 {:.1f}m | 남음 {:.1f} | 보정 {:.0f}도",ApproachDistance,ApproachLeft,AssistAngle));
    R.Add("최근: "+Message);
    auto* Move=Robot()->GetMechaMovement();int Dead=0;const auto All=Targets();for(auto* T:All)if(T->Health<=0)++Dead;
    R.Add(std::format("좌클릭 유지 {} | {} | 생존 {} / 사망 {}",bAttackHeld?"ON":"OFF",Move->IsMovingOnGround()?"지상":"공중",int(All.Num())-Dead,Dead));
    R.Add(std::format("돌진 감속 {:.2f}/{:.2f}s | {:.1f}→{:.1f}m/s",Move->GetAttackGlideElapsed(),Move->AttackGlideDuration,Move->GetAttackGlideEntrySpeed(),Move->GetPlanarSpeed()));
    int Count=0;for(auto* T:Targets())if(Count++<2)R.Add(std::format("{} HP {:.0f} | {}회{}{}",T->GetOwner()->GetName(),T->Health,T->HitCount,T->bInvincible?" 무적":"",T->bKnockback?" 밀림":""));
    return R;
}
void UMechaCombatComponent::DrawDebug(FLineBatcher& B) const
{
    if(!bDrawDebug)return;
    if(bCharging)
    {
        const FVector Dir=GetChargeAimDirection();
        const FVector Start=Robot()->GetActorLocation()+FVector(0,0,.5f);
        const FVector End=Start+Dir*ChargeRange*ChargeRangeScales[ChargeStage-1];
        const float Radius=ChargeRadius*ChargeSizeScales[ChargeStage-1];
        const FVector Right=Dir.Cross(FVector(0,0,1)).GetSafeNormal()*Radius;
        const FVector Up=Dir.Cross(Right).GetSafeNormal()*Radius;
        const FVector4 C(.2f,.8f,1,1);
        B.AddLine(Start,End,C);B.AddSphere(Start,Radius,C);B.AddSphere(End,Radius,C);
        for(const auto& Offset:{Right,-Right,Up,-Up})B.AddLine(Start+Offset,End+Offset,C);
    }
    for(const auto& W:Waves)if(W.Remaining>0){B.AddSphere(W.Position,W.Radius,FVector4(1,.4f,.1f,1));B.AddLine(W.Position,W.Position+W.Direction*W.Remaining,FVector4(1,.4f,.1f,1));}
    for(const auto& S:Trail)B.AddLine(S.Base,S.Tip,FVector4(.1f,.6f,1,1));
    B.AddLine(LastBase,LastTip,FVector4(1,1,0,1));B.AddSphere(LastTip,BladeRadius,FVector4(1,1,0,1));
    for(auto* R:Targets())
    {
        if(R->Health<=0)continue;
        const auto C=R->GetOwner()->GetActorLocation();
        const FVector4 Color=R->Flash>0?FVector4(1,.2f,.1f,1):(R->Health<=0?FVector4(.4f,.4f,.4f,1):FVector4(0,1,.4f,1));
        B.AddSphere(C,R->HurtRadius,Color);B.AddLine(C-FVector(0,0,R->HurtHalfHeight),C+FVector(0,0,R->HurtHalfHeight),Color);
        if(R->Flash>0)B.AddLine(R->LastPosition,R->LastPosition+R->LastDirection,Color);
    }
}

void UMechaCombatComponent::SetTiming(float W,float A,float R)
{
    TimingScale=FVector(W/(15.f/60),A/(9.f/60),R/(35.f/60));
    Windup=W;Active=A;Recovery=R;
}
float UMechaCombatComponent::MapAnimationTime(int Index,float Time) const
{
    const auto T=MechaMeleeTiming(Index);
    if(IsDashSkill())
    {
        if(Time<DashWindup)return .2f*std::clamp(Time/std::max(.01f,DashWindup),0.f,1.f);
        if(Time<DashWindup+DashDuration)return .2f+(T.StrikeEnd-.2f)*std::clamp((Time-DashWindup)/std::max(.01f,DashDuration),0.f,1.f);
        return T.StrikeEnd+(T.End-T.StrikeEnd)*std::clamp((Time-DashWindup-DashDuration)/std::max(.01f,DashRecovery),0.f,1.f);
    }
    if(IsChargeSkill())
    {
        const float Hold=std::clamp(ChargeHoldTime,0.f,T.StrikeStart-.001f);
        if(bCharging)return std::min(Time,Hold);
        if(Time<Windup)return ChargeReleaseStart+(T.StrikeStart-ChargeReleaseStart)*std::clamp((Time-ChargeReleaseStart)/std::max(.001f,Windup-ChargeReleaseStart),0.f,1.f);
        if(Time<Windup+Active)return T.StrikeStart+(Time-Windup)*(T.StrikeEnd-T.StrikeStart)/Active;
        return std::min(T.End,T.StrikeEnd+(Time-Windup-Active)*(T.End-T.StrikeEnd)/Recovery);
    }
    const float W=T.StrikeStart*TimingScale.X,A=(T.StrikeEnd-T.StrikeStart)*TimingScale.Y;
    if(Time<W)return std::clamp(Time/TimingScale.X,0.f,T.StrikeStart);
    if(Time<W+A)return T.StrikeStart+(Time-W)/TimingScale.Y;
    return std::min(T.End,T.StrikeEnd+(Time-W-A)/TimingScale.Z);
}
float UMechaCombatComponent::GetChainTime() const
{
    const auto T=MechaMeleeTiming(Combo);
    return Windup+Active+(T.Chain-T.StrikeEnd)*TimingScale.Z;
}

float UMechaCombatComponent::GetChargeProgress() const
{
    return std::clamp(ChargeTime/std::max(.001f,ChargeStage3Time),0.f,1.f);
}
void UMechaCombatComponent::SetChargeHeld(bool Held)
{
    if(Held&&!bChargeHeld&&!bCharging&&MechaSkillPlaying(Robot())){bChargeHeld=true;bChargeNeedsRelease=true;return;} // 스킬 중 누른 차지는 무시 (떼었다 다시 눌러야)
    const bool Pressed=Held&&!bChargeHeld;bChargeHeld=Held;
    if(!Held)
    {
        bChargeNeedsRelease=false;
        if(bCharging)
        {
            bCharging=false;bChargeSlash=true;bChargeFired=false;
            const auto T=MechaMeleeTiming(1);
            ChargeReleaseStart=Elapsed;FrameStartTime=Elapsed;
            Windup=Elapsed+std::max(.01f,ChargeReleaseWindup);Active=T.StrikeEnd-T.StrikeStart;Recovery=std::max(.01f,ChargeRecovery);
            ChargeAudio->Stop();
            Message="검기 발사 준비";
        }
        return;
    }
    if(!Pressed||bChargeNeedsRelease)return;
    bChargeNeedsRelease=true;
    auto* M=Robot();auto* Move=M->GetMechaMovement();
    if(!CanStartCharge())return;
    bCharging=true;bChargeSlash=false;bChargeFired=false;ChargeTime=0;ChargeStage=1;ChargeRangedHits=0;ChargeHitWindowLeft=0;
    Combo=1;Elapsed=FrameStartTime=ClockCarry=0;ApproachLeft=0;bQueued=bAttackHeld=false;bRequireRelease=true;
    const auto T=MechaMeleeTiming(1);Windup=T.StrikeStart;Active=T.StrikeEnd-T.StrikeStart;Recovery=T.End-T.StrikeEnd;
    HitActors.Reset();Trail.Reset();HitCount=DuplicateCount=0;++AttackId;
    ChargeAudio->SetPitchMultiplier(.8f);ChargeAudio->Play();ChargeStageAudio->SetPitchMultiplier(.8f);ChargeStageAudio->Play();RefreshChargeEffect();
    Message="B1 준비 자세 충전";
}
void UMechaCombatComponent::UpdateCharge(float DT)
{
    auto* M=Robot();auto* Move=M->GetMechaMovement();
    if(M->IsMechaDestroyed()||M->IsDebugControlsOpen()||!M->GetController()||M->GetController()->GetPawn()!=M||
       (GetWorld()->GetGameMode()&&!GetWorld()->GetGameMode()->AllowsPlayerControllerInput())){StopCharge("조작 중단",ChargeEvadeCooldown);return;}
    if(Move->IsQuickBoosting()||Move->IsAssaultBoosting()){StopCharge("부스트로 충전 취소",ChargeEvadeCooldown);return;}
    ChargeTime+=DT;const int Stage=ChargeTime>=std::max(ChargeStage2Time,ChargeStage3Time)?3:ChargeTime>=ChargeStage2Time?2:1;
    if(Stage!=ChargeStage){ChargeStage=Stage;RefreshChargeEffect();ChargeStageAudio->SetPitchMultiplier(.8f+.3f*(Stage-1));ChargeStageAudio->Play();}
    ChargeAudio->SetPitchMultiplier(.8f+.25f*(Stage-1));
    FrameStartTime=Elapsed;Elapsed=std::min(Elapsed+DT,std::clamp(ChargeHoldTime,0.f,MechaMeleeTiming(1).StrikeStart-.001f));
    Move->SetMoveIntent(Move->GetMoveIntent()*std::clamp(ChargeMoveScale,0.f,1.f));
    const auto Aim=GetChargeAimDirection();AttackYaw=FMath::RadiansToDegrees(std::atan2(Aim.Y,Aim.X));Move->SetFacingIntent(AttackYaw);
}
void UMechaCombatComponent::StopCharge(const FString& Reason,float Cooldown)
{
    Cancel(Reason);ChargeCooldownLeft=std::max(ChargeCooldownLeft,Cooldown);
}
void UMechaCombatComponent::NotifyChargeHit(bool Ranged)
{
    if(!IsChargeSkill()||bChargeFired)return;
    if(Ranged)
    {
        if(ChargeHitWindowLeft>0)return;
        ChargeHitWindowLeft=std::max(0.f,ChargeRangedHitWindow);
        if(++ChargeRangedHits<2){Message="원거리 1회 피격: 다음 피격 시 취소";return;}
    }
    StopCharge(Ranged?"원거리 2회 피격 취소":"근거리 피격 취소",ChargeHitCooldown);
}
void UMechaCombatComponent::FireChargeWave()
{
    bChargeFired=true;ChargeGlow->DeactivateSystem();ChargeGlow->ResetParticles();ChargeSparks->DeactivateSystem();ChargeSparks->ResetParticles();ChargeCooldownLeft=std::max(0.f,ChargeCooldown);
    const FVector Dir=GetChargeAimDirection();
    LastWaveDirection=Dir;
    AttackYaw=FMath::RadiansToDegrees(std::atan2(Dir.Y,Dir.X));
    FChargeWave* AvailableWave = nullptr;
    for (auto& Wave : Waves)
    {
        if (Wave.Remaining > 0.0f) continue;
        if (!AvailableWave) AvailableWave = &Wave;
        if (Wave.Id != 0 && !Wave.Effect->HasCompleted() && Wave.Effect->GetTemplate()) continue;
        AvailableWave = &Wave;
        break;
    }
    if (AvailableWave)
    {
        FChargeWave& W = *AvailableWave;
        W.Position=Robot()->GetActorLocation()+FVector(0,0,.5f);W.Direction=Dir;
        W.Remaining=std::max(.1f,ChargeRange*ChargeRangeScales[ChargeStage-1]);W.Radius=std::max(.01f,ChargeRadius*ChargeSizeScales[ChargeStage-1]);
        W.Damage=ChargeDamage*ChargeDamageScales[ChargeStage-1];W.bUnlimitedPiercing=ChargeStage==3;W.bStrongFeedback=ChargeStage==3;W.Limit=std::max(1,int(ChargeTargetLimits[ChargeStage-1]));W.Speed=std::max(.1f,ChargeWaveSpeed*(ChargeStage==3?1.25f:ChargeStage==2?1.1f:1.f));W.Id=AttackId;W.Hit.Reset();W.Stage=ChargeStage;W.bImpactPlayed=false;
        // 초승달 판을 진행 방향 평면에 눕힌다.
        // 메시 로컬 -Y(텍스처 아래쪽 = 볼록한 면)가 Dir을 향하도록 X=N×Dir, Z=N을 잡는다.
        FVector Normal = FVector(0, 0, 1) - Dir * Dir.Z;
        if (Normal.SizeSquared() < 1.e-4f) Normal = FVector(1, 0, 0) - Dir * Dir.X;
        Normal = Normal.GetSafeNormal();
        const FVector Axis = Normal.Cross(Dir).GetSafeNormal();
        // 뒤에서 봐도 두께가 보이도록 좌우 축 기준으로 기울인 판을 겹친다.
        constexpr float LayerDegrees[5] = { -16.0f, -8.0f, 0.0f, 8.0f, 16.0f };
        for (int32 L = 0; L < 5; ++L)
        {
            const float Rad = FMath::DegreesToRadians(LayerDegrees[L]);
            const FVector Tilted = Normal * std::cos(Rad) + Axis.Cross(Normal) * std::sin(Rad);
            const FRotator R = BladeBasis(Axis, Tilted).ToFRotator();
            W.LayerRotations[L] = FVector(R.Roll, R.Pitch, R.Yaw);
        }
        W.VisualRotation = W.LayerRotations[2];
        W.AfterimageDistance = 0.0f;

        W.Effect->SetWorldLocation(W.Position, false);
        // 단계별 검기 텍스처 (1 하늘 / 2 코발트 / 3 보라)
        if (auto* StageFX = UAssetManager::LoadParticleSystem(std::format("Particles/MechaHeavySlash{}.particle", ChargeStage)))
            if (W.Effect->GetTemplate() != StageFX) W.Effect->SetTemplate(StageFX);
        W.Effect->SetWorldScale3D(FVector(W.Radius, W.Radius, W.Radius));
        W.Effect->ActivateSystem(true);
        const auto& Emitters = W.Effect->GetEmitterInstances();
        if (Emitters.Num() == 2)
        {
            for (const FVector& LayerRotation : W.LayerRotations)
                if (auto* Core = SpawnCrescent(*Emitters[0], W.Position, LayerRotation))
                    Core->OneOverMaxLifetime = 1.0f / (W.Remaining / W.Speed + 0.25f);
            W.Effect->RefreshParticleRenderData();
        }
    }
    Message=std::format("{}단계 검기 발사",ChargeStage);
}
void UMechaCombatComponent::PlayWaveImpact(const FVector& Position,int Stage,bool bBoss)
{
    if(ImpactFX.IsEmpty())return;
    auto* FX=ImpactFX[ImpactFXNext];ImpactFXNext=(ImpactFXNext+1)%ImpactFX.Num();
    const float Scale=(Stage==3?1.7f:Stage==2?1.3f:1.f)*(bBoss?1.35f:1.f);
    FX->SetWorldLocation(Position,false);
    FX->SetWorldScale3D(FVector(Scale,Scale,Scale));
    FX->ActivateSystem(true);
    // 섬광 스프라이트(1: 본체, 2: 순간 글린트)는 직접 1장씩 뿌리고 매번 각도를 달리해 반복감을 없앤다
    const auto& Emitters=FX->GetEmitterInstances();
    if(Emitters.Num()>=3)
    {
        DamagePopupSeed=DamagePopupSeed*1664525u+1013904223u;
        const float Base=(float((DamagePopupSeed>>8)&1023)/1023.f-.5f)*1.f+(((DamagePopupSeed>>20)&1)?PI:0.f);
        for(int32 E=1;E<=2;++E)
        {
            auto& Emitter=*Emitters[E];
            const int32 Before=Emitter.ActiveParticles;
            Emitter.ForceSpawn(1,Position,FVector::ZeroVector);
            if(Emitter.ActiveParticles==Before)continue;
            auto* P=reinterpret_cast<FBaseParticle*>(Emitter.ParticleData+Emitter.ParticleIndices[Before]*Emitter.ParticleStride);
            P->Rotation=Base+(E==2?.35f:0.f);P->RotationRate=P->BaseRotationRate=0;
        }
        FX->RefreshParticleRenderData();
    }
}
void UMechaCombatComponent::UpdateWaves(float DT)
{
    bool Live=false;for(const auto& W:Waves)if(W.Remaining>0){Live=true;break;}
    if(!Live)return;
    const auto All=Targets();
    for(auto& W:Waves)
    {
        if(W.Remaining<=0)continue;
        const FVector Start=W.Position;
        float Step=std::min(W.Remaining,W.Speed*DT);
        FCollisionQueryParams Query(GetOwner());
        for(auto* R:All)for(auto* C:R->GetOwner()->GetComponents())if(auto* P=Cast<UPrimitiveComponent>(C))Query.AddIgnoredComponent(P);
        FHitResult Wall;
        const bool Blocked=GetWorld()->SweepSingle(FRay{Start,W.Direction},Step,W.Radius,Wall,ECollisionChannel::Weapon,Query);
        if(Blocked)Step=std::clamp(Wall.Distance,0.f,Step);
        float BarrierFraction=1;
        auto* Barrier=AMechaBarrier::Trace(GetWorld(),Start,Start+W.Direction*Step,GetOwner(),BarrierFraction);
        if(Barrier)Step*=BarrierFraction;
        const FVector D=W.Direction*Step;
        struct FCandidate {UMechaDamageReceiverComponent* R;float T;};TArray<FCandidate> Hits;
        for(auto* R:All)
        {
            if(R->Health<=0||W.Hit.Find(R->GetOwner())!=-1)continue;
            const FVector C=R->GetOwner()->GetActorLocation();const float Half=std::max(0.f,R->HurtHalfHeight-R->HurtRadius);
            auto Dist=[&](float T){const auto P=Start+D*T;return (P-FVector(C.X,C.Y,std::clamp(P.Z,C.Z-Half,C.Z+Half))).SizeSquared();};
            float L=0,H=1;
            for(int I=0;I<28;++I){float A=L+(H-L)/3,B=H-(H-L)/3;if(Dist(A)<Dist(B))H=B;else L=A;}
            float T=(L+H)*.5f;const float Radius=W.Radius+R->HurtRadius;
            if(Dist(T)>Radius*Radius)continue;
            L=0;H=T;for(int I=0;I<24;++I){float Mid=(L+H)*.5f;if(Dist(Mid)<=Radius*Radius)H=Mid;else L=Mid;}
            Hits.Add({R,H});
        }
        std::sort(Hits.begin(),Hits.end(),[](const auto& A,const auto& B){return A.T<B.T;});
        bool Spent=false;
        for(const auto& C:Hits)
        {
            if(W.Hit.Contains(C.R->GetOwner()))continue;
            FMechaHit Hit;Hit.Attacker=GetOwner();Hit.Damage=W.Damage;Hit.Position=Start+D*C.T;Hit.Direction=W.Direction;Hit.AttackId=W.Id;Hit.Origin=Start;Hit.bHasOrigin=true;Hit.bRanged=true;
            Hit.bStrongFeedback=W.bStrongFeedback;W.Hit.Add(C.R->GetOwner());
            const bool bBoss=C.R->GetOwner()->HasTag("Boss");
            if(C.R->ReceiveHit(Hit))
            {
                ++HitCount;
                PlayWaveImpact(Hit.Position,W.Stage,bBoss);
                // 히트스톱/셰이크는 검기 하나당 첫 적중에만 (관통 시 연속 정지 방지)
                if(!W.bImpactPlayed||bBoss)
                {
                    W.bImpactPlayed=true;
                    if(auto* PC=GetWorld()->GetPlayerController();PC&&PC->GetPawn()==Robot())
                    {
                        const float Power=W.Stage==3?1.f:W.Stage==2?.7f:.45f;
                        GetWorld()->StartHitStop((bBoss?.05f:.035f)+.045f*Power,.04f);
                        if(auto* Cam=PC->GetCameraManager())
                            if(UCameraShakeBase* Shake=Cam->StartCameraShake(UCameraShakeBase::StaticClass(),Power*(bBoss?1.3f:1.f)))
                            {
                                Shake->Duration=.28f;Shake->BlendInTime=0;Shake->BlendOutTime=.2f;
                                Shake->LocationZ={.12f,22.f,EInitialWaveOscillatorOffsetType::Zero};
                                Shake->LocationY={.08f,26.f,EInitialWaveOscillatorOffsetType::Random};
                                Shake->RotationPitch={1.4f,18.f,EInitialWaveOscillatorOffsetType::Zero};
                                Shake->RotationRoll={1.f,14.f,EInitialWaveOscillatorOffsetType::Random};
                                Shake->FOV={2.f,8.f,EInitialWaveOscillatorOffsetType::Zero};
                                Shake->StartShake(Power*(bBoss?1.3f:1.f));
                            }
                    }
                }
            }
            // 보스에 닿으면 단계와 관계없이 검기가 사라진다
            if(bBoss||(!W.bUnlimitedPiercing&&W.Hit.Num()>=W.Limit)){W.Position=Hit.Position;Spent=true;break;}
        }
        if(!Spent)W.Position=Start+D;
        if(Barrier&&!Spent)
        {
            FMechaHit Hit;Hit.Attacker=GetOwner();Hit.AttackId=W.Id;Hit.Damage=W.Damage;Hit.Position=W.Position;Hit.Direction=W.Direction;Hit.bRanged=true;
            if(Barrier->Absorb(Hit))RecordHitFeedback(EMechaFeedback::Blocked);
        }
        W.Remaining=Blocked||Spent||Barrier?0:std::max(0.f,W.Remaining-Step);
        W.Effect->SetWorldLocation(W.Position, false);
        const auto& Emitters = W.Effect->GetEmitterInstances();
        if (Emitters.Num() == 2)
        {
            auto& Core = *Emitters[0];
            auto& Afterimages = *Emitters[1];
            const float Distance = (W.Position - Start).Size();
            const float Spacing = std::max(0.25f, W.Speed * CrescentAfterimageInterval);
            const float Accumulated = W.AfterimageDistance + Distance;
            const int32 Samples = static_cast<int32>(Accumulated / Spacing);
            const int32 FirstSample = std::max(1, Samples - CrescentAfterimageLimit + 1);
            for (int32 Index = FirstSample; Index <= Samples; ++Index)
            {
                const float Along = Spacing * Index - W.AfterimageDistance;
                for (int32 L = 1; L <= 3; ++L) SpawnCrescent(Afterimages, Start + W.Direction * Along, W.LayerRotations[L]);
            }
            W.AfterimageDistance = Accumulated - Spacing * Samples;

            if (W.Remaining > 0.0f)
            {
                ParticleHelper::ForEachParticle(Core, [&W](FBaseParticle& Particle, uint8*)
                {
                    Particle.Location = Particle.OldLocation = W.Position;
                });
            }
            else
            {
                Core.KillAllParticles();
                for (int32 L = 1; L <= 3; ++L) SpawnCrescent(Afterimages, W.Position, W.LayerRotations[L]);
            }
            W.Effect->RefreshParticleRenderData();
        }
        if (W.Remaining <= 0.0f) W.Effect->DeactivateSystem();
    }
}

FVector UMechaCombatComponent::GetBladeAxisInHand() const
{
    if(!Weapon)return FVector::ZeroVector;
    return (HandToBlade*WeaponCorrection).RotateVector(BladeLocalTip-BladeLocalStart).GetSafeNormal();
}

FVector UMechaCombatComponent::GetBladeEdgeInHand() const
{
    // WeaponCorrection은 칼 메시의 날 쪽을 Z로 보낸다 → HandToBlade가 그 Z를 손 로컬 날 방향으로 옮긴다
    if(!Weapon)return FVector::ZeroVector;
    return HandToBlade.RotateVector(FVector(0,0,1)).GetSafeNormal();
}

int UMechaCombatComponent::GetSwordTrailParticles() const
{
    int Count=0;if(SwordTrail)for(auto* E:SwordTrail->GetEmitterInstances())Count+=E->ActiveParticles;return Count;
}
void UMechaCombatComponent::AddSwordTrailSample(const FVector& Base, const FVector& Tip, float Age,
    float Life, const FLinearColor& Color, bool bNewTrail)
{
    const auto& Emitters = SwordTrail->GetEmitterInstances();
    if (Emitters.IsEmpty()) return;
    auto* Ribbon = static_cast<FParticleRibbonEmitterInstance*>(Emitters[0]);
    if (Ribbon->AddBladeSample(Base, Tip, Age, Life, Color, bNewTrail)) ++SwordTrailSamples;
    if (Emitters.Num() < 2) return;
    auto* Edge = static_cast<FParticleRibbonEmitterInstance*>(Emitters[1]);
    Edge->AddBladeSample(FMath::Lerp(Base, Tip, 0.88f), Tip, Age, Life * 0.62f,
        FLinearColor(1.55f, 0.62f, 0.15f, 0.9f), bNewTrail);
}
FVector UMechaCombatComponent::GetChargeColor() const
{
    return ChargeStage==1?FVector(.25f,.8f,1.1f):ChargeStage==2?FVector(.25f,.45f,1.2f):FVector(.76f,.38f,1.12f);
}
void UMechaCombatComponent::RefreshChargeEffect()
{
    ChargeGlow->SetTemplate(UAssetManager::LoadParticleSystem(std::format("Particles/MechaChargeEdge{}.particle",ChargeStage)));
    ChargeSparks->SetTemplate(UAssetManager::LoadParticleSystem(std::format("Particles/MechaChargeSparks{}.particle",ChargeStage)));
    ChargeGlow->ActivateSystem(true);ChargeSparks->ActivateSystem(true);
}

FVector UMechaCombatComponent::GetChargeAimPoint() const
{
    auto* M=Robot();const FVector Start=M->GetActorLocation()+FVector(0,0,.5f);
    if(M->GetMechaLockOn()->GetTarget())return M->GetMechaLockOn()->GetAimPoint();
    // Use the actual camera transform, including spring-arm framing/roll/lag.
    const auto* Camera=M->GetMechaCamera();
    const FVector Origin=Camera->GetWorldLocation(),Forward=Camera->GetWorldRotation().Quaternion().GetForwardVector();
    float Distance=1000.f;
    FHitResult Wall;
    if(GetWorld()->RaycastSingle(FRay{Origin,Forward},Wall,Distance,ECollisionChannel::Weapon,FCollisionQueryParams(M))&&
        (Wall.ImpactPoint-Start).Dot(Forward)>.05f)Distance=Wall.Distance;
    // Receivers can deliberately have no physics collider (e.g. training targets).
    // Intersect their existing hurt capsule with the same center ray; do not enlarge it.
    for(auto* R:Targets())
    {
        if(R->Health<=0)continue;
        const FVector C=R->GetOwner()->GetActorLocation();
        const float Half=std::max(0.f,R->HurtHalfHeight-R->HurtRadius);
        auto Dist=[&](float T){const auto P=Origin+Forward*T;return (P-FVector(C.X,C.Y,std::clamp(P.Z,C.Z-Half,C.Z+Half))).SizeSquared();};
        float L=0,H=Distance;
        for(int I=0;I<32;++I){const float A=L+(H-L)/3,B=H-(H-L)/3;if(Dist(A)<Dist(B))H=B;else L=A;}
        const float T=(L+H)*.5f,Radius=R->HurtRadius;
        if(Dist(T)>Radius*Radius)continue;
        L=0;H=T;for(int I=0;I<24;++I){const float Mid=(L+H)*.5f;if(Dist(Mid)<=Radius*Radius)H=Mid;else L=Mid;}
        if((Origin+Forward*H-Start).Dot(Forward)>.05f)Distance=H;
    }
    return Origin+Forward*Distance;
}
FVector UMechaCombatComponent::GetChargeAimDirection() const
{
    const FVector Start=Robot()->GetActorLocation()+FVector(0,0,.5f);
    return (GetChargeAimPoint()-Start).GetSafeNormal();
}
bool UMechaCombatComponent::CanStartCharge() const
{
    auto* M=Robot();auto* Move=M->GetMechaMovement();
    return !IsAttacking()&&ChargeCooldownLeft<=0&&!M->IsMechaDestroyed()&&!M->IsDebugControlsOpen()&&M->GetController()&&M->GetController()->GetPawn()==M&&
       (!GetWorld()->GetGameMode()||GetWorld()->GetGameMode()->AllowsPlayerControllerInput())&&!Move->IsQuickBoosting()&&!Move->IsAssaultBoosting();
}
FVector UMechaCombatComponent::GetLastWavePosition() const
{
    for(int I=Waves.Num()-1;I>=0;--I)if(Waves[I].Id==AttackId)return Waves[I].Position;
    return FVector::ZeroVector;
}
bool UMechaCombatComponent::CanStartDashSlash() const
{
    auto* M=Robot();auto* V=M->GetMechaMovement();
    if(MechaSkillPlaying(M))return false;
    if(IsAttacking()||DashCooldownLeft>0||!V->IsMovingOnGround()||V->IsQuickBoosting()||V->IsAssaultBoosting()||V->IsAttackGliding()||
        M->IsMechaDestroyed()||M->IsMechaStunned()||M->IsDebugControlsOpen()||!M->GetController()||M->GetController()->GetPawn()!=M||
        (GetWorld()->GetGameMode()&&!GetWorld()->GetGameMode()->AllowsPlayerControllerInput()))return false;
    if(!std::isfinite(DashWindup)||!std::isfinite(DashDuration)||!std::isfinite(DashRecovery)||!std::isfinite(DashDistance)||
        !std::isfinite(DashWidth)||!std::isfinite(DashCooldown)||!std::isfinite(DashDamageScale)||
        DashWindup<=0||DashDuration<=0||DashRecovery<=0||DashDistance<=0||DashWidth<=0||DashCooldown<0||DashDamageScale<=0)return false;
    return true;
}
bool UMechaCombatComponent::RequestDashSlash()
{
    if(!CanStartDashSlash())return false;
    auto* M=Robot();auto* V=M->GetMechaMovement();
    if(!DashRibbon)
    {
        auto Create=[&](const char* Name,const char* Asset)
        {
            auto* P=Cast<UParticleSystemComponent>(M->AddComponent(UParticleSystemComponent::StaticClass(),Name));
            P->SetTemplate(UAssetManager::LoadParticleSystem(Asset));P->DeactivateSystem();
            return P;
        };
        DashRibbon=Create("DashPathRibbon","Particles/MechaDashPath.particle");
        DashBladeRibbon=Create("DashBladeRibbon","Particles/MechaDashBlade.particle");
        DashSparks=Create("DashPathSparks","Particles/MechaDashSparks.particle");
        DashEndSparks=Create("DashEndSparks","Particles/MechaDashEndSparks.particle");
        DashAudio=Cast<UAudioComponent>(M->AddComponent(UAudioComponent::StaticClass(),"DashSlashAudio"));
        DashAudio->SoundPath="Audio/MechaQuickBoost.wav";DashAudio->VolumeMultiplier=.45f;
    }
    V->StopMovementImmediately();
    DashSparkCarry=DashSparkMaxGap=0;DashSparkSamples=DashEndSparksSpawned=0;
    DashPhase=1;DashPhaseTime=0;Combo=1;Elapsed=FrameStartTime=ClockCarry=0;Windup=DashWindup;Active=DashDuration;Recovery=DashRecovery;
    ++AttackId;HitActors.Reset();HitCount=DuplicateCount=0;bAttackHeld=bQueued=false;bRequireRelease=true;bHadBlade=bWasActive=false;
    if(ChargeStageAudio)ChargeStageAudio->Play();
    Message="돌진 베기 준비";return true;
}
void UMechaCombatComponent::NotifyDashHit()
{
    if(DashPhase==1){Cancel("피격으로 돌진 준비 취소");DashCooldownLeft=std::max(DashCooldownLeft,1.f);}
}
void UMechaCombatComponent::EndDashTravel()
{
    DashPhase=3;DashPhaseTime=0;Elapsed=DashWindup+DashDuration;
    Robot()->GetMechaMovement()->Velocity=FVector::ZeroVector;
    // Sample the final endpoint before stopping emission. Existing world-space points keep aging.
    if(DashRibbon){DashRibbon->TickComponent(.00001f);DashRibbon->DeactivateSystem();}
    if(DashBladeRibbon){DashBladeRibbon->TickComponent(.00001f);DashBladeRibbon->DeactivateSystem();}
    if(DashSparks)DashSparks->DeactivateSystem();
    if(DashEndSparks)
    {
        FRotator Facing;Facing.LookDirection(DashDirection);
        const FVector Position=Robot()->GetActorLocation()-DashDirection*.6f;
        DashEndSparks->SetWorldLocationAndRotation(Position,Facing,false);
        DashEndSparks->ActivateSystem(true);
        for(auto* E:DashEndSparks->GetEmitterInstances())
        {
            const int Before=E->ActiveParticles;
            E->ForceSpawn(std::clamp(DashEndSparkCount,0,32),Position,FVector::ZeroVector);
            RandomizeDashSparkRotation(*E,Before);
            DashEndSparksSpawned+=E->ActiveParticles-Before;
        }
        DashEndSparks->DeactivateSystem();
    }
    Robot()->GetMechaLockOn()->HoldCamera(.1f);
    Message="돌진 베기 회복";
}
void UMechaCombatComponent::AdvanceDash(float DT)
{
    auto* M=Robot();auto* V=M->GetMechaMovement();
    if(M->IsMechaDestroyed()||M->IsMechaStunned()||M->IsDebugControlsOpen()||!M->GetController()||M->GetController()->GetPawn()!=M||
       (GetWorld()->GetGameMode()&&!GetWorld()->GetGameMode()->AllowsPlayerControllerInput())){Cancel("돌진 조작 중단");return;}
    float Left=DT;
    while(Left>1e-6f&&IsDashSkill())
    {
        const float Duration=DashPhase==1?DashWindup:DashPhase==2?DashDuration:DashRecovery;
        const float Step=std::min(Left,std::max(0.f,Duration-DashPhaseTime));
        Left-=Step;FrameStartTime=Elapsed;
        V->SetMoveIntent(FVector::ZeroVector);V->Velocity=FVector::ZeroVector;
        if(DashPhase==1)
        {
            if(!V->IsMovingOnGround()){Cancel("발판 소실로 준비 취소");return;}
            FVector D=M->GetMechaLockOn()->AimFrom(M->GetActorLocation(),M->GetController()->ControlRotation.Quaternion().GetForwardVector());D.Z=0;
            DashDirection=D.SizeSquared()>.001f?D.GetSafeNormal():M->GetActorQuat().GetForwardVector();
            AttackYaw=FMath::RadiansToDegrees(std::atan2(DashDirection.Y,DashDirection.X));
        }
        // Preparation turns with the normal motor; travel and recovery retain the committed heading.
        const float Delta=std::remainder(AttackYaw-M->GetActorRotation().Yaw,360.f);
        M->GetRootComponent()->SetWorldRotation(FRotator(0,M->GetActorRotation().Yaw+std::clamp(Delta,-V->FacingRate*Step,V->FacingRate*Step),0),false);
        bool Blocked=false;
        if(DashPhase==2)
        {
            const FVector Start=M->GetActorLocation();float Distance=DashDistance*Step/DashDuration;
            const float BodyRadius=M->GetCapsuleComponent()->GetScaledCapsuleRadius();
            // Bosses stop the charge even if a scene's Pawn collision response is Ignore.
            for(auto* R:Targets())if(R->Health>0&&R->GetOwner()->HasTag("Boss"))
            {
                FVector D=R->GetOwner()->GetActorLocation()-Start;
                if(std::abs(D.Z)>R->HurtHalfHeight+2)continue;
                D.Z=0;const float Along=D.Dot(DashDirection),Radius=R->HurtRadius+BodyRadius+.03f;
                const float Side2=std::max(0.f,D.SizeSquared()-Along*Along);
                if(Along>=0&&Side2<Radius*Radius)
                {
                    const float Allowed=std::max(0.f,Along-std::sqrt(Radius*Radius-Side2));
                    if(Allowed<=Distance){Distance=Allowed;Blocked=true;}
                }
            }
            if(Distance>0&&!V->MoveDash(DashDirection,Distance,Step))Blocked=true;
            HitDashSegment(Start,M->GetActorLocation());
            if(IsDashTravel())EmitDashSparks(Start-DashDirection*.6f,M->GetActorLocation()-DashDirection*.6f);
            DashRibbon->SetWorldLocation(M->GetActorLocation()-DashDirection*.6f,false);
        }
        DashPhaseTime+=Step;
        Elapsed=(DashPhase==1?0:DashPhase==2?DashWindup:DashWindup+DashDuration)+DashPhaseTime;
        if(DashPhase==2&&Blocked){EndDashTravel();continue;}
        if(DashPhaseTime+1e-6f>=Duration)
        {
            if(DashPhase==1)
            {
                DashPhase=2;DashPhaseTime=0;DashCooldownLeft=DashCooldown;
                M->GetRootComponent()->SetWorldRotation(FRotator(0,AttackYaw,0),false);
                DashRibbon->SetWorldLocation(M->GetActorLocation()-DashDirection*.6f,false);DashRibbon->ActivateSystem(true);DashRibbon->TickComponent(.00001f);
                DashBladeRibbon->SetWorldLocation(LastTip,false);DashBladeRibbon->ActivateSystem(true);DashBladeRibbon->TickComponent(.00001f);
                FRotator Facing;Facing.LookDirection(DashDirection);
                const FVector SparkStart=M->GetActorLocation()-DashDirection*.6f;
                DashSparks->SetWorldLocationAndRotation(SparkStart,Facing,false);
                DashSparks->ActivateSystem(true);
                SpawnDashSparksAt(SparkStart);
                if(DashAudio)DashAudio->Play();if(SlashAudio)SlashAudio->Play();M->NotifyCameraBoost(DashDuration);Message="돌진 베기";
            }
            else if(DashPhase==2)EndDashTravel();
            else {Cancel("돌진 베기 완료");return;}
        }
    }
}
void UMechaCombatComponent::HitDashSegment(const FVector& Start,const FVector& End)
{
    const FVector D=End-Start;
    for(auto* R:Targets())
    {
        if(R->Health<=0||HitActors.Contains(R->GetOwner()))continue;
        const FVector Center=R->GetOwner()->GetActorLocation();
        const float T=std::clamp((Center-Start).Dot(D)/std::max(.000001f,D.SizeSquared()),0.f,1.f);
        const FVector P=Start+D*T;
        const float Half=std::max(0.f,R->HurtHalfHeight-R->HurtRadius);
        const FVector Closest(Center.X,Center.Y,std::clamp(P.Z,Center.Z-Half,Center.Z+Half));
        if((Closest-P).Size()>DashWidth*.5f+R->HurtRadius)continue;
        FHitResult Wall;const FVector ToTarget=Closest-P;
        if(ToTarget.Size()>.01f&&GetWorld()->RaycastSingle(FRay{P,ToTarget.GetSafeNormal()},Wall,ToTarget.Size(),ECollisionChannel::Weapon,FCollisionQueryParams(GetOwner()))&&
           (!Wall.HitComponent||Wall.HitComponent->GetOwner()!=R->GetOwner()))continue;
        FMechaHit H;H.Attacker=GetOwner();H.Damage=Damage*DashDamageScale;H.Position=Closest;H.Direction=DashDirection;H.Origin=P;H.bHasOrigin=true;H.AttackId=AttackId;
        H.bStrongFeedback=true;HitActors.Add(R->GetOwner());if(R->ReceiveHit(H))++HitCount;
    }
}

int UMechaCombatComponent::GetDashRibbonParticles() const
{
    int Count=0;if(DashRibbon)for(auto* E:DashRibbon->GetEmitterInstances())Count+=E->ActiveParticles;return Count;
}

void UMechaCombatComponent::SpawnDashSparksAt(const FVector& Position)
{
    if(!DashSparks)return;
    DashSparks->SetWorldLocation(Position,false);
    for(auto* E:DashSparks->GetEmitterInstances())
    {
        const int Before=E->ActiveParticles;
        E->ForceSpawn(std::clamp(DashSparksPerSample,0,4),Position,FVector::ZeroVector);
        RandomizeDashSparkRotation(*E,Before);
    }
    if(DashSparkSamples>0)DashSparkMaxGap=std::max(DashSparkMaxGap,(Position-DashLastSparkPosition).Size());
    DashLastSparkPosition=Position;++DashSparkSamples;
}
void UMechaCombatComponent::EmitDashSparks(const FVector& Start,const FVector& End)
{
    const FVector Delta=End-Start;
    const float Length=Delta.Size();
    if(Length<=.000001f||!std::isfinite(Length))return;
    const float Spacing=std::isfinite(DashSparkSpacing)?std::clamp(DashSparkSpacing,.05f,2.f):.2f;
    const float Total=DashSparkCarry+Length;
    const int Count=static_cast<int>(std::floor((Total+.000001f)/Spacing));
    // Sample the actual swept movement, including its fractional distance from the previous substep.
    // The work cap also prevents a teleported actor from producing an unbounded burst.
    const int Limit=std::min(Count,192);
    for(int I=0;I<Limit;++I)
    {
        const float Distance=std::clamp(Spacing-DashSparkCarry+I*Spacing,0.f,Length);
        SpawnDashSparksAt(Start+Delta*(Distance/Length));
    }
    DashSparkCarry=std::clamp(Total-Count*Spacing,0.f,Spacing);
}
FVector UMechaCombatComponent::GetDashSparkStats() const
{
    int Live=0;
    for(auto* P:{DashSparks,DashEndSparks})if(P)for(auto* E:P->GetEmitterInstances())Live+=E->ActiveParticles;
    return FVector(float(Live),float(DashSparkSamples),float(DashEndSparksSpawned));
}
