#include "EnginePCH.h"
#include "MechaCombatComponent.h"
#include "Gameplay/Animation/MechaAnimInstance.h"
#include "Components/AudioComponent.h"
#include "MechaDamageReceiverComponent.h"
#include "MechaMovementComponent.h"
#include "Gameplay/Actor/MechaCharacter.h"
#include "Gameplay/Actor/MechaTrainingDummy.h"
#include "Components/StaticMeshComponent.h"
#include "Components/SkeletalMeshComponent.h"
#include "GameFramework/PlayerController.h"
#include "Engine/World.h"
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
#include "Render/Material.h"
#include "Render/RenderResourceManager.h"
namespace
{
    FQuat BladeBasis(FVector Axis, FVector Edge)
    {
        Axis=Axis.GetSafeNormal(); Edge=(Edge-Axis*Axis.Dot(Edge)).GetSafeNormal();
        FMatrix M=FMatrix::Identity; M.SetAxis(0,Axis); M.SetAxis(1,Edge.Cross(Axis)); M.SetAxis(2,Edge);
        return FQuat(M).Normalized();
    }
}
AMechaCharacter* UMechaCombatComponent::Robot() const {return Cast<AMechaCharacter>(GetOwner());}
void UMechaCombatComponent::BeginPlay()
{
    auto* M=Robot();if(!M)return;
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
    for(int I=0;I<8;++I)
    {
        FChargeWave W;
        W.Effect=Cast<UParticleSystemComponent>(M->AddComponent(UParticleSystemComponent::StaticClass(),FName(std::format("ChargeWave{}",I))));
                if(auto* FX=UAssetManager::LoadParticleSystem("Particles/MechaChargeWave.particle"))W.Effect->InitializeSystem(FX);
        W.Effect->DeactivateSystem();Waves.Add(W);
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
    ImpactAudio=Cast<UAudioComponent>(M->AddComponent(UAudioComponent::StaticClass(),"MechaImpactAudio"));ImpactAudio->SoundPath="Audio/MechaImpact.wav";ImpactAudio->VolumeMultiplier=.3f;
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
bool UMechaCombatComponent::RequestAttack()
{
    if(IsChargeSkill())return false;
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
    for(auto* R:Targets())
    {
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
void UMechaCombatComponent::Cancel(const FString& Reason)
{
    if(IsChargeSkill())ChargeCooldownLeft=std::max(ChargeCooldownLeft,ChargeEvadeCooldown);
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
    ChargeCooldownLeft=std::max(0.f,ChargeCooldownLeft-DT);
    ChargeHitWindowLeft=std::max(0.f,ChargeHitWindowLeft-DT);
    UpdateWaves(DT);
    if(bCharging){UpdateCharge(DT);return;}
    if(!IsAttacking()&&bAttackHeld)RequestAttack();
    if(!IsAttacking())return;
    auto* M=Robot();auto* Move=M->GetMechaMovement();
    if(!M->GetController()||M->GetController()->GetPawn()!=M||M->IsDebugControlsOpen()||(GetWorld()->GetGameMode()&&!GetWorld()->GetGameMode()->AllowsPlayerControllerInput())){Cancel("조작 중단");return;}
    const FVector Dir(std::cos(FMath::DegreesToRadians(AttackYaw)),std::sin(FMath::DegreesToRadians(AttackYaw)),0);
    Move->SetFacingIntent(AttackYaw);
    if(bChargeSlash && !bChargeFired)
    {
        const auto Aim=M->GetController()->ControlRotation;
        AttackYaw=Aim.Yaw;Move->SetFacingIntent(AttackYaw);
    }
    FVector Input=Move->GetMoveIntent()*.25f;
    if(Elapsed<Windup && ApproachLeft>0 && Move->IsMovingOnGround() && !Move->IsAttackGliding())
    {
        // The recorded slash crosses the body at closer range than the old arc.
        // Spend the planned approach during preparation, before its strike starts.
        const auto* Anim=M->GetMechaAnimInstance();
        const float Speed=Anim&&Anim->HasAttackSequence()
            ?std::clamp(ApproachLeft/std::max(Windup-Elapsed,.01f),8.0f,12.0f):8.0f;
        const float Amount=std::min(ApproachLeft,Speed*DT);ApproachLeft-=Amount;
        Move->Velocity.X=Dir.X*Amount/DT;Move->Velocity.Y=Dir.Y*Amount/DT;
        Input=Dir*(Speed/std::max(Move->CruiseSpeed*CmToWorld,.01f));
    }
    Move->SetMoveIntent(Input);
    const float Limit=WillContinue()&&Combo<3?std::max(Elapsed,GetChainTime()):Windup+Active+Recovery;
    FrameStartTime=Elapsed;
    const float NextTime=Elapsed+DT+ClockCarry;
    Elapsed=std::min(NextTime,Limit);ClockCarry=std::max(0.f,NextTime-Limit);
    if(bChargeSlash&&!bChargeFired&&Elapsed>=Windup)FireChargeWave();
}
void UMechaCombatComponent::UpdateBlade(float DT)
{
    auto* M=Robot();if(!M||!Weapon||!std::isfinite(DT)||DT<=0)return;
    auto* Mesh=M->GetSkeletalMeshComponent();auto* Anim=M->GetMechaAnimInstance();
    const int H=Mesh->FindBoneIndex("AR_RightHand");if(H<0)return;
    const FTransform Palm(Mesh->GetBoneWorldMatrix(H));
    const FVector Offset=M->GetActorQuat().RotateVector(GripOffset);
    const FTransform MeshWorld(Mesh->GetWorldMatrix());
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
        if(Animated&&Step==Steps)
        {
            FVector LiveB,LiveT;BladePoints(Palm,BladeRotation(Palm,End),LiveB,LiveT);
            SampledBladeError=std::max((B-LiveB).Size(),(T-LiveT).Size());
        }
        if(IsAttacking()&&!IsChargeSkill()&&Time>=Windup&&Time<Windup+Active)
        {
            if(Trail.Num()<160)Trail.Add({B,T});
            for(auto* R:AllTargets)
            {
                if(R->Health<=0)continue;
                const FVector Center=R->GetOwner()->GetActorLocation(),Delta=T-B;
                const float Along=std::clamp((Center-B).Dot(Delta)/std::max(Delta.SizeSquared(),.001f),0.0f,1.0f);
                const FVector P=B+Delta*Along;
                const FVector C(Center.X,Center.Y,std::clamp(P.Z,Center.Z-R->HurtHalfHeight+R->HurtRadius,Center.Z+R->HurtHalfHeight-R->HurtRadius));
                if((C-P).Size()>R->HurtRadius+BladeRadius||!Visible(R->GetOwner(),P))continue;
                if(HitActors.Find(R->GetOwner())!=-1){++DuplicateCount;continue;}
                FMechaHit Hit;Hit.Attacker=M;Hit.Damage=Damage*(Combo==3?1.5f:1.0f);Hit.Position=P;Hit.Direction=Delta.GetSafeNormal();Hit.AttackId=AttackId;Hit.Origin=B;Hit.bHasOrigin=true;
                HitActors.Add(R->GetOwner());if(R->ReceiveHit(Hit)){if(HitCount==0&&ImpactAudio)ImpactAudio->Play();++HitCount;}
            }
        }
    }
    const FQuat Q=BladeRotation(Palm,End);
    const FVector Grip=Palm.GetLocalMatrix().TransformPosition(GripPoint)+Offset;
    const FTransform WeaponWorld(Q,Grip-Q.RotateVector(WeaponBase*Scale),FVector(Scale,Scale,Scale));
    Weapon->SetWorldTransform(WeaponWorld.GetLocalMatrix(),false);Weapon->SetVisibility(true);
    LastBase=WeaponWorld.GetLocalMatrix().TransformPosition(BladeLocalStart);
    LastTip=WeaponWorld.GetLocalMatrix().TransformPosition(BladeLocalTip);
    PreviousHand=Grip;PreviousMeshWorld=MeshWorld;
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
    if(!bCharging&&IsAttacking()&&End>=(WillContinue()&&Combo<3?GetChainTime():Windup+Active+Recovery))
    {
        const int Next=Combo==3?1:Combo+1;const bool Continue=!bChargeSlash&&(bAttackHeld||(bQueued&&Combo<3));
        if(Continue){const float Carry=ClockCarry;if(!Start(Next))Cancel("다음 공격 대기");else ClockCarry=Carry;}
        else Cancel("베기 완료");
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
    R.Add(std::format("우클릭 {}단계 | {} | {:.2f}s / CD {:.1f}s",ChargeStage,bCharging?"충전":bChargeSlash?"발사":"대기",ChargeTime,ChargeCooldownLeft));
    R.Add(std::format("원거리 피격 {}/2 | 검기 폭 {:.2f}m / 사거리 {:.1f}m",ChargeRangedHits,2*ChargeRadius*ChargeSizeScales[ChargeStage-1],ChargeRange*ChargeRangeScales[ChargeStage-1]));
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
        const FVector Dir=Robot()->GetController()->ControlRotation.Quaternion().GetForwardVector();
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
    if(IsAttacking()||ChargeCooldownLeft>0||M->IsMechaDestroyed()||M->IsDebugControlsOpen()||!M->GetController()||M->GetController()->GetPawn()!=M||
       (GetWorld()->GetGameMode()&&!GetWorld()->GetGameMode()->AllowsPlayerControllerInput())||Move->IsQuickBoosting()||Move->IsAssaultBoosting())return;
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
    AttackYaw=M->GetController()->ControlRotation.Yaw;Move->SetFacingIntent(AttackYaw);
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
    const FVector Dir=Robot()->GetController()->ControlRotation.Quaternion().GetForwardVector().GetSafeNormal();
    AttackYaw=Robot()->GetController()->ControlRotation.Yaw;
    for(auto& W:Waves)if(W.Remaining<=0)
    {
        W.Position=Robot()->GetActorLocation()+FVector(0,0,.5f);W.Direction=Dir;
        W.Remaining=std::max(.1f,ChargeRange*ChargeRangeScales[ChargeStage-1]);W.Radius=std::max(.01f,ChargeRadius*ChargeSizeScales[ChargeStage-1]);
        W.Damage=ChargeDamage*ChargeDamageScales[ChargeStage-1];W.Limit=std::max(1,int(ChargeTargetLimits[ChargeStage-1]));W.Speed=std::max(.1f,ChargeWaveSpeed);W.Id=AttackId;W.Hit.Reset();
        FRotator Rot;Rot.LookDirection(Dir);W.Effect->SetWorldTransform(FTransform(Rot,W.Position,FVector(W.Radius,W.Radius,W.Radius)).GetLocalMatrix(),false);W.Effect->SetTemplate(UAssetManager::LoadParticleSystem(std::format("Particles/MechaChargeWave{}.particle",ChargeStage)));W.Effect->ActivateSystem(true);
        break;
    }
    Message=std::format("{}단계 검기 발사",ChargeStage);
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
            FMechaHit Hit;Hit.Attacker=GetOwner();Hit.Damage=W.Damage;Hit.Position=Start+D*C.T;Hit.Direction=W.Direction;Hit.AttackId=W.Id;Hit.Origin=Start;Hit.bHasOrigin=true;Hit.bRanged=true;
            W.Hit.Add(C.R->GetOwner());
            if(C.R->ReceiveHit(Hit)){++HitCount;if(ImpactAudio)ImpactAudio->Play();}
            if(W.Hit.Num()>=W.Limit){W.Position=Hit.Position;Spent=true;break;}
        }
        if(!Spent)W.Position=Start+D;
        if(Barrier&&!Spent)
        {
            FMechaHit Hit;Hit.Attacker=GetOwner();Hit.AttackId=W.Id;Hit.Damage=W.Damage;Hit.Position=W.Position;Hit.Direction=W.Direction;Hit.bRanged=true;Barrier->Absorb(Hit);
        }
        W.Remaining=Blocked||Spent||Barrier?0:std::max(0.f,W.Remaining-Step);
        W.Effect->SetWorldLocation(W.Position,false);
        if(W.Remaining<=0)W.Effect->DeactivateSystem();
    }
}

FVector UMechaCombatComponent::GetChargeColor() const
{
    return ChargeStage==1?FVector(83.f/255,229.f/255,1):ChargeStage==2?FVector(84.f/255,140.f/255,1):FVector(189.f/255,120.f/255,1);
}
void UMechaCombatComponent::RefreshChargeEffect()
{
    ChargeGlow->SetTemplate(UAssetManager::LoadParticleSystem(std::format("Particles/MechaChargeEdge{}.particle",ChargeStage)));
    ChargeSparks->SetTemplate(UAssetManager::LoadParticleSystem(std::format("Particles/MechaChargeSparks{}.particle",ChargeStage)));
    ChargeGlow->ActivateSystem(true);ChargeSparks->ActivateSystem(true);
}
