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
    if(!IsAttacking()&&bAttackHeld)RequestAttack();
    if(!IsAttacking())return;
    auto* M=Robot();auto* Move=M->GetMechaMovement();
    if(!M->GetController()||M->GetController()->GetPawn()!=M||M->IsDebugControlsOpen()||(GetWorld()->GetGameMode()&&!GetWorld()->GetGameMode()->AllowsPlayerControllerInput())){Cancel("조작 중단");return;}
    const FVector Dir(std::cos(FMath::DegreesToRadians(AttackYaw)),std::sin(FMath::DegreesToRadians(AttackYaw)),0);
    Move->SetFacingIntent(AttackYaw);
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
        if(IsAttacking()&&Time>=Windup&&Time<Windup+Active)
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
    if(IsAttacking()&&End>=(WillContinue()&&Combo<3?GetChainTime():Windup+Active+Recovery))
    {
        const int Next=Combo==3?1:Combo+1;const bool Continue=bAttackHeld||(bQueued&&Combo<3);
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
    R.Add(std::format("공격 {}타 | {} | {:.2f}초",Combo,!IsAttacking()?"대기":Elapsed<Windup?"준비":Elapsed<Windup+Active?"판정":"회복",Elapsed));
    if(auto* A=Robot()->GetMechaAnimInstance())R.Add(std::format("B1/B2/B3 ARPG {} | 블렌드 {:.2f} | 샘플 오차 {:.4f}m",A->HasAttackSequence()?"ON":"없음",A->GetAttackBlendWeight(),SampledBladeError));
    R.Add(std::format("공격 ID {} | 다음 입력 {}",AttackId,bQueued?"예약됨":"없음"));
    R.Add(std::format("적중 {}명 | 중복 제외 {}",HitCount,DuplicateCount));
    R.Add(std::format("피해 {:.0f} | 칼 {:.1f}m / 굵기 {:.2f}",Damage,BladeLength,BladeRadius));
    R.Add(std::format("시간 {:.2f} / {:.2f} / {:.2f}",Windup,Active,Recovery));
    R.Add(std::format("접근 {:.1f}m | 남음 {:.1f} | 보정 {:.0f}도",ApproachDistance,ApproachLeft,AssistAngle));
    R.Add("최근: "+Message);
    auto* Move=Robot()->GetMechaMovement();int Dead=0;const auto All=Targets();for(auto* T:All)if(T->Health<=0)++Dead;
    R.Add(std::format("좌클릭 유지 {} | {} | 생존 {} / 사망 {}",bAttackHeld?"ON":"OFF",Move->IsMovingOnGround()?"지상":"공중",int(All.Num())-Dead,Dead));
    R.Add(std::format("돌진 감속 {:.2f}/{:.2f}s | {:.1f}→{:.1f}m/s",Move->GetAttackGlideElapsed(),Move->AttackGlideDuration,Move->GetAttackGlideEntrySpeed(),Move->GetPlanarSpeed()));
    int Count=0;for(auto* T:Targets())if(Count++<4)R.Add(std::format("{} HP {:.0f} | {}회{}{}",T->GetOwner()->GetName(),T->Health,T->HitCount,T->bInvincible?" 무적":"",T->bKnockback?" 밀림":""));
    return R;
}
void UMechaCombatComponent::DrawDebug(FLineBatcher& B) const
{
    if(!bDrawDebug)return;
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
