#include "EnginePCH.h"
#include "MechaFallCutscene.h"
#include "Engine/World.h"
#include "Engine/Level.h"
#include "GameFramework/PlayerController.h"
#include "GameFramework/Pawn.h"
#include "GameFramework/DefaultPawn.h"
#include "GameFramework/Character.h"
#include "Components/SkeletalMeshComponent.h"
#include "Components/StaticMeshComponent.h"
#include "Components/AudioComponent.h"
#include "Animation/AnimSingleNodeInstance.h"
#include "Animation/AnimSequence.h"
#include "Asset/AssetManager.h"
#include "Core/Misc/Paths.h"
#include "Render/SkeletalMesh.h"
#include "UObject/UObjectHash.h"
#include <fstream>
#include <algorithm>
#include <cmath>

namespace
{
    FVector Vec(const nlohmann::json& V) { return FVector(V.at(0).get<float>(),V.at(1).get<float>(),V.at(2).get<float>()); }
    FVector Mix(const FVector& A,const FVector& B,float T) { return A+(B-A)*T; }
}
AMechaFallCutscene::AMechaFallCutscene()
{
    AddTag("MechaFallDirector");
    PrimaryActorTick.bCanEverTick=true;
    PrimaryActorTick.TickGroup=ETickingGroup::PostPhysics;
    auto* Root=CreateDefaultSubobject<USceneComponent>("CutsceneRoot");SetRootComponent(Root);
    RobotMesh=CreateDefaultSubobject<USkeletalMeshComponent>("DropRobot");RobotMesh->SetupAttachment(Root);
    RobotMesh->SetCollisionEnabled(ECollisionEnabled::NoCollision);
    RobotMesh->SetRelativeScale3D(FVector(3,3,3));
    Sound=CreateDefaultSubobject<UAudioComponent>("CutsceneSound");Sound->SetupAttachment(Root);
    Sound->SoundPath="Cinematics/MechaFall/MechaFall_sound.wav";Sound->VolumeMultiplier=.75f;
    Sound->bAllowSpatialization=false;
    RobotMesh->SetVisibility(false);
    // A thin moving dust lip, built from small ground fragments (no enclosing dome).
    for(int I=0;I<48;++I)
    {
        auto* Piece=CreateDefaultSubobject<UStaticMeshComponent>(FName(std::format("WaveDust{}",I)));
        Piece->SetupAttachment(Root);Piece->SetStaticMesh(UAssetManager::GetAssetByPath<UStaticMesh>("Cube"));
        Piece->SetCollisionEnabled(ECollisionEnabled::NoCollision);Piece->SetVisibility(false);DustFront.push_back(Piece);
    }
    for(int I=0;I<3;++I)
    {
        auto* Part=CreateDefaultSubobject<UStaticMeshComponent>(FName(std::format("PilotPart{}",I)));
        Part->SetupAttachment(Root);Part->SetStaticMesh(UAssetManager::GetAssetByPath<UStaticMesh>("Cube"));
        Part->SetCollisionEnabled(ECollisionEnabled::NoCollision);Part->SetVisibility(false);PilotParts.push_back(Part);
    }
}
bool AMechaFallCutscene::ActorAlive(AActor* A,uint32 UUID) const
{
    uint32 Live=0;
    return A && UUID && TryGetLiveObjectUUID(A,nullptr,Live) && Live==UUID && GetWorld() && !GetWorld()->IsPendingDestroy(A);
}
FVector AMechaFallCutscene::ToWorld(const FVector& Local) const
{
    return GetActorLocation()+GetActorQuat().RotateVector(Local);
}
bool AMechaFallCutscene::LoadTrack()
{
    if(bLoaded)return true;
    try
    {
        std::ifstream File(FPaths::ProjectDir()/std::filesystem::u8path(TrackPath));
        if(!File)return false;
        const auto Data=nlohmann::json::parse(File);
        Duration=Data.at("duration").get<float>();ImpactTime=Data.at("impact").get<float>();SampleRate=Data.at("fps").get<float>();Landing=Vec(Data.at("landing"));
        if(!std::isfinite(Duration)||Duration<=0||!std::isfinite(SampleRate)||SampleRate<=0||ImpactTime<0||ImpactTime>Duration)return false;
        Samples.clear();
        for(const auto& J:Data.at("samples"))
        {
            FSample S;S.Eye=Vec(J.at("camera_p"));S.Target=Vec(J.at("camera_target"));S.Height=J.at("robot_height");S.FOV=J.at("fov");S.Roll=J.at("roll");
            for(const auto& T:J.at("enemies"))
            {
                const FVector P=Vec(T.at("p")),R=Vec(T.at("r"));
                S.ThreatLocations.push_back(FVector(P.Y,-P.X,P.Z));
                S.ThreatRotations.push_back(FRotator(FMath::RadiansToDegrees(R.X),FMath::RadiansToDegrees(R.Z),0));
            }
            Samples.push_back(S);
        }
        if(Samples.size()<static_cast<size_t>(std::ceil(Duration*SampleRate))+1)return false;
        auto* Mesh=UAssetManager::GetAssetByPath<USkeletalMesh>("FBX/RadiantGleam_Fixed/RadiantGleam_Fixed.fbx.bin");
        auto* Clip=UAssetManager::LoadAnimSequence("Animations/Mecha/MechaRescueDrop.anim.bin");
        if(!Mesh||!Clip)return false;
        RobotMesh->SetSkeletalMesh(Mesh);
        const auto& LODs=Mesh->GetRenderData().LODRenderData;
        if(LODs.IsEmpty())return false;
        const auto& Bounds=LODs[0].BindAABB;
        const float SourceHeight=Bounds.Max.Z-Bounds.Min.Z;
        if(!std::isfinite(SourceHeight)||SourceHeight<=SMALL_NUMBER)return false;
        // FBX import stores centimetres. Match the Blender six-metre-class staging.
        const float Scale=6.8515476f/SourceHeight;
        RobotMesh->SetRelativeScale3D(FVector(Scale,Scale,Scale));
        RobotMesh->SetRelativeRotation(FRotator(0,0,0));
        MeshOriginOffset=FVector(-(Bounds.Min.X+Bounds.Max.X)*.5f*Scale,-(Bounds.Min.Y+Bounds.Max.Y)*.5f*Scale,-Bounds.Min.Z*Scale);
        KRS_LOG(Info,"[MechaFall] sourceHeight={}, meshScale={}",SourceHeight,Scale);
        RobotMesh->PlayAnimation(Clip,false);
        Animation=Cast<UAnimSingleNodeInstance>(RobotMesh->GetAnimInstance());
        if(!Animation)return false;
        Animation->SetPlaying(false);bLoaded=true;return true;
    }
    catch(const std::exception& E) { KRS_LOG(Error,"[MechaFall] track load failed: {}",E.what());return false; }
}
void AMechaFallCutscene::BeginPlay()
{
    Super::BeginPlay();
    bPendingAutoPlay=bAutoPlay;if(bPendingAutoPlay)PlayCutscene();
}
bool AMechaFallCutscene::PlayCutscene()
{
    if(bPlaying||!GetWorld())return false;
    if(!LoadTrack()){bPendingAutoPlay=false;KRS_LOG(Error,"[MechaFall] missing or invalid track/mesh/animation; playback refused");return false;}
    auto* PC=GetWorld()->GetPlayerController();auto* PCM=PC?PC->GetCameraManager():nullptr;
    if(!PC||!PCM||PC->IsCinematicInputBlocked())return false;
    SavedController=PC;SavedControllerUUID=PC->GetUUID();SavedPawn=PC->GetPawn();SavedPawnUUID=SavedPawn?SavedPawn->GetUUID():0;
    SavedViewTarget=PCM->GetViewTarget().Target;SavedViewUUID=SavedViewTarget?SavedViewTarget->GetUUID():0;
    PC->PushCinematicInputBlock();bInputAcquired=true;
    PawnTicks.clear();
    if(SavedPawn)
    {
        bPawnTick=SavedPawn->PrimaryActorTick.IsTickFunctionEnabled();SavedPawn->PrimaryActorTick.SetTickFunctionEnable(false);
        for(auto* C:SavedPawn->GetComponents())
        {
            PawnTicks.push_back({C,C->GetUUID(),C->PrimaryComponentTick.IsTickFunctionEnabled()});C->PrimaryComponentTick.SetTickFunctionEnable(false);
        }
        if(auto* Root=SavedPawn->GetRootComponent()){bOriginalPawnHidden=Root->IsHiddenInGame();Root->SetHiddenInGame(true);}
    }
    Threats.clear();
    for(auto* L:GetWorld()->GetLevels()) for(auto* A:L->GetActors())
    {
        if(!A||A==this||A==SavedPawn)continue;
        int Index=-1;
        for(int I=0;I<5;++I)if(A->GetName()==std::format("FallThreat{}",I))Index=I;
        if(Index>=0||A->HasTag(EnemyTag))Threats.push_back({A,A->GetUUID(),Index,false});
    }
    Elapsed=0;ImpactCount=WaveHitCount=0;bImpact=false;bPlaying=true;bPendingAutoPlay=false;
    RobotMesh->SetVisibility(true);Animation->SetPlaying(false);Evaluate(0);Sound->Play();PCM->SetViewTarget(this);
    KRS_LOG(Info,"[MechaFall] started; duration={}s, impact={}s, threats={}",Duration,ImpactTime,Threats.size());return true;
}
void AMechaFallCutscene::Evaluate(float Time)
{
    if(Samples.empty())return;
    const float At=std::clamp(Time*SampleRate,0.0f,float(Samples.size()-1));
    const int I=int(At),J=std::min(I+1,int(Samples.size()-1));float A=At-I;
    // Deliberate camera cuts must not blend across the last frame of the previous shot.
    for(float Cut:{3.1f,4.3f,5.4f}) if(float(I)/SampleRate<Cut&&float(J)/SampleRate>=Cut)A=0;
    const auto& S=Samples[I];const auto& N=Samples[J];
    View.Location=ToWorld(Mix(S.Eye,N.Eye,A));
    View.Rotation.LookDirection(ToWorld(Mix(S.Target,N.Target,A))-View.Location);
    View.Rotation.Roll=S.Roll+(N.Roll-S.Roll)*A;View.FOV=S.FOV+(N.FOV-S.FOV)*A;
    for(size_t K=0;K<PilotParts.size();++K)
    {
        const FVector Offset=K==2?FVector(.95f,.40f,-.30f):FVector(.85f,K==0?-.38f:.40f,-.34f);
        PilotParts[K]->SetWorldLocationAndRotation(View.Location+View.Rotation.Quaternion().RotateVector(Offset),View.Rotation,false);
        PilotParts[K]->SetRelativeScale3D(K==2?FVector(.52f,.10f,.12f):FVector(.42f,.11f,.13f));
        PilotParts[K]->SetVisibility(bPlaying&&(Time<3.1f||Time>=5.4f));
    }
    RobotMesh->SetRelativeLocation(Landing+MeshOriginOffset+FVector(0,0,S.Height+(N.Height-S.Height)*A));
    Animation->SetPosition(Time);RobotMesh->RefreshAnimationPose();
    for(auto& T:Threats)
    {
        const int K=T.SampleIndex;
        if(K<0||K>=int(S.ThreatLocations.size())||K>=int(N.ThreatLocations.size())||!ActorAlive(T.Actor,T.UUID))continue;
        if(auto* R=T.Actor->GetRootComponent())
        {
            const auto& SR=S.ThreatRotations[K];const auto& NR=N.ThreatRotations[K];
            const FRotator Rot(SR.Pitch+(NR.Pitch-SR.Pitch)*A,GetActorRotation().Yaw+SR.Yaw+(NR.Yaw-SR.Yaw)*A,0);
            R->SetWorldLocationAndRotation(ToWorld(Mix(S.ThreatLocations[K],N.ThreatLocations[K],A)),Rot,false);
        }
    }
}
void AMechaFallCutscene::Impact()
{
    if(bImpact)return;bImpact=true;++ImpactCount;
    KRS_LOG(Info,"[MechaFall] impact once at {}",Elapsed);
}
void AMechaFallCutscene::UpdateWave(float Time)
{
    if(!bImpact)return;
    const float Age=Time-ImpactTime,Radius=std::max(0.0f,Age*22.0f);
    for(size_t I=0;I<DustFront.size();++I)
    {
        const float Angle=float(I)*6.2831853f/float(DustFront.size());
        DustFront[I]->SetRelativeLocation(Landing+FVector(std::cos(Angle)*Radius,std::sin(Angle)*Radius,.08f));
        DustFront[I]->SetRelativeScale3D(FVector(.20f+Radius*.05f,.35f,.07f));DustFront[I]->SetVisibility(Age>=0&&Age<1.15f);
    }
    for(auto& T:Threats)
    {
        if(T.bHit||!ActorAlive(T.Actor,T.UUID))continue;
        FVector D=T.Actor->GetActorLocation()-ToWorld(Landing);D.Z=0;
        if(D.Size()>std::min(Radius,18.0f))continue;
        T.bHit=true;++WaveHitCount;
        if(T.SampleIndex>=0)continue; // Demo threats already follow the shared trajectory.
        D=D.GetSafeNormal();
        if(auto* Character=Cast<ACharacter>(T.Actor))Character->LaunchCharacter(D+FVector(0,0,.35f),12.0f);
        else if(auto* Root=T.Actor->GetRootComponent())Root->SetWorldLocation(T.Actor->GetActorLocation()+D*4.0f,true);
    }
}
void AMechaFallCutscene::RestorePlayer()
{
    if(ActorAlive(SavedPawn,SavedPawnUUID))
    {
        SavedPawn->PrimaryActorTick.SetTickFunctionEnable(bPawnTick);
        for(auto& T:PawnTicks){uint32 Live=0;if(TryGetLiveObjectUUID(T.Component,nullptr,Live)&&Live==T.UUID)T.Component->PrimaryComponentTick.SetTickFunctionEnable(T.bEnabled);}
        if(auto* Root=SavedPawn->GetRootComponent())Root->SetHiddenInGame(bOriginalPawnHidden);
    }
    if(ActorAlive(SavedController,SavedControllerUUID))
    {
        if(auto* PCM=SavedController->GetCameraManager())
        {
            if(ActorAlive(SavedViewTarget,SavedViewUUID))PCM->SetViewTarget(SavedViewTarget);
            else if(ActorAlive(SavedPawn,SavedPawnUUID))PCM->SetViewTarget(SavedPawn);
        }
        if(bInputAcquired)SavedController->PopCinematicInputBlock();
    }
    bInputAcquired=false;PawnTicks.clear();
}
void AMechaFallCutscene::Finish(bool bSkipped)
{
    if(!bPlaying)return;
    Elapsed=Duration;Evaluate(Duration);Impact();UpdateWave(Duration);
    if(ActorAlive(SavedController,SavedControllerUUID))SavedController->ControlRotation=View.Rotation;
    if(ActorAlive(SavedPawn,SavedPawnUUID)&&Cast<ADefaultPawn>(SavedPawn)&&SavedPawn->GetRootComponent())SavedPawn->GetRootComponent()->SetWorldRotation(View.Rotation,false);
    bPlaying=false;Sound->Stop();for(auto* D:DustFront)D->SetVisibility(false);for(auto* P:PilotParts)P->SetVisibility(false);RestorePlayer();
    KRS_LOG(Info,"[MechaFall] finished; skipped={}, impacts={}, waveHits={}, player restored",bSkipped,ImpactCount,WaveHitCount);
}
void AMechaFallCutscene::SkipCutscene(){Finish(true);}
bool AMechaFallCutscene::HasCinematicControl() const
{
    return ActorAlive(SavedController,SavedControllerUUID)&&SavedController->IsCinematicInputBlocked()&&SavedController->GetCameraManager()&&SavedController->GetCameraManager()->GetViewTarget().Target==this;
}
bool AMechaFallCutscene::IsPlayerInputBlocked() const
{
    return ActorAlive(SavedController,SavedControllerUUID)&&SavedController->IsCinematicInputBlocked();
}
void AMechaFallCutscene::Tick(float DT)
{
    Super::Tick(DT);
    DWORD Foreground=0;GetWindowThreadProcessId(GetForegroundWindow(),&Foreground);
    const bool Focused=Foreground==GetCurrentProcessId();
    if(bPendingAutoPlay&&!bPlaying)PlayCutscene();
    const bool Replay=Focused&&(GetAsyncKeyState(VK_F10)&0x8001)!=0;
    if(!bPlaying&&Replay&&!bReplayDown)PlayCutscene();bReplayDown=Replay;
    if(!bPlaying)return;
    if(Focused&&(GetAsyncKeyState(VK_ESCAPE)&0x8001)){SkipCutscene();return;}
    Elapsed=std::min(Duration,Elapsed+std::max(0.0f,DT));Evaluate(Elapsed);
    if(Elapsed>=ImpactTime)Impact();UpdateWave(Elapsed);
    if(Elapsed>=Duration)Finish(false);
}
void AMechaFallCutscene::CalcCamera(float DT,FMinimalViewInfo& OutPOV){OutPOV=View;}
void AMechaFallCutscene::EndPlay()
{
    bPlaying=false;Sound->Stop();RestorePlayer();Super::EndPlay();
}
