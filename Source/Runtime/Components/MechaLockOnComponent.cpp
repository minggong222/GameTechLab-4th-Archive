#include "EnginePCH.h"
#include "MechaLockOnComponent.h"
#include "MechaCombatComponent.h"
#include "MechaDamageReceiverComponent.h"
#include "MechaMovementComponent.h"
#include "MechaSpringArmComponent.h"
#include "Gameplay/Actor/MechaCharacter.h"
#include "Gameplay/Actor/MechaTrainingDummy.h"
#include "GameFramework/PlayerController.h"
#include "GameFramework/GameMode.h"
#include "Camera/CameraComponent.h"
#include "Engine/World.h"
#include "Engine/Level.h"
#include <algorithm>
#include <cmath>
#include <Xinput.h>

AActor* UMechaLockOnComponent::GetTarget() const
{
    if(!Target||!GetWorld())return nullptr;
    // Check level membership before dereferencing: a target may die in a Lua callback.
    for(auto* L:GetWorld()->GetLevels())for(auto* A:L->GetActors())
        if(A==Target&&A->GetUUID()==TargetUUID&&!GetWorld()->IsPendingDestroy(A)&&!A->HasTag("Dead"))
            for(auto* C:A->GetComponents())if(auto* R=Cast<UMechaDamageReceiverComponent>(C))
                if(Eligible(R))return A;
    return nullptr;
}
bool UMechaLockOnComponent::Eligible(UMechaDamageReceiverComponent* R) const
{
    auto* A=R?R->GetOwner():nullptr;
    return A&&A!=GetOwner()&&R->Health>0&&R->bLockOnTarget&&!A->HasTag("Dead")&&
        (A->HasTag("Enemy")||A->HasTag("Boss")||Cast<AMechaTrainingDummy>(A));
}
UMechaDamageReceiverComponent* UMechaLockOnComponent::GetReceiver() const
{
    if(auto* A=GetTarget())for(auto* C:A->GetComponents())if(auto* R=Cast<UMechaDamageReceiverComponent>(C))return R;
    return nullptr;
}
FVector UMechaLockOnComponent::GetAimPoint() const
{
    if(auto* R=GetReceiver())return R->GetOwner()->GetActorLocation()+R->LockOnOffset;
    return FVector::ZeroVector;
}
FVector UMechaLockOnComponent::AimFrom(const FVector& Origin,const FVector& Fallback) const
{
    return GetTarget()?(GetAimPoint()-Origin).GetSafeNormal():Fallback.GetSafeNormal();
}
bool UMechaLockOnComponent::Visible(AActor* Actor,const FVector& Point) const
{
    auto* M=Cast<AMechaCharacter>(GetOwner());
    const FVector Start=M->GetActorLocation()+FVector(0,0,1),D=Point-Start;
    FHitResult Hit;
    return D.Size()<.01f||!GetWorld()->RaycastSingle(FRay{Start,D.GetSafeNormal()},Hit,D.Size(),ECollisionChannel::Camera,FCollisionQueryParams(M))||
        (Hit.HitComponent&&Hit.HitComponent->GetOwner()==Actor);
}
bool UMechaLockOnComponent::Project(const FVector& Point,FVector2& NDC) const
{
    const auto* M=Cast<AMechaCharacter>(GetOwner());
    const auto Clip=FVector4(Point.X,Point.Y,Point.Z,1)*M->GetMechaCamera()->GetViewProjectionMatrix();
    if(Clip.W<=.001f)return false;
    NDC=FVector2(Clip.X/Clip.W,Clip.Y/Clip.W);
    return std::abs(NDC.X)<.95f&&std::abs(NDC.Y)<.95f;
}
bool UMechaLockOnComponent::ProjectTarget(FVector2& NDC) const { return GetTarget()&&Project(GetAimPoint(),NDC); }
void UMechaLockOnComponent::Clear()
{
    Target=nullptr;TargetUUID=0;OccludedTime=SwitchAccum=0;ResetWheelInput();
}
bool UMechaLockOnComponent::SetTarget(AActor* A)
{
    if(!A){Clear();return true;}
    auto* M=Cast<AMechaCharacter>(GetOwner());
    for(auto* R:M->GetMechaCombat()->Targets())if(R->GetOwner()==A&&Eligible(R)&&
        (A->GetActorLocation()-M->GetActorLocation()).Size()<=AcquireDistance&&Visible(A,A->GetActorLocation()+R->LockOnOffset))
    {Target=A;TargetUUID=A->GetUUID();OccludedTime=SwitchAccum=0;ResetWheelInput();return true;}
    return false;
}
bool UMechaLockOnComponent::Toggle()
{
    if(GetTarget()){Clear();return false;}
    auto* M=Cast<AMechaCharacter>(GetOwner());AActor* Best=nullptr;float Score=1e9f;
    for(auto* R:M->GetMechaCombat()->Targets())
    {
        if(!Eligible(R))continue;
        auto* A=R->GetOwner();FVector2 P;
        const float Distance=(A->GetActorLocation()-M->GetActorLocation()).Size();
        if(Distance>AcquireDistance||!Project(A->GetActorLocation()+R->LockOnOffset,P)||!Visible(A,A->GetActorLocation()+R->LockOnOffset))continue;
        const float S=P.X*P.X+P.Y*P.Y+Distance/std::max(1.f,AcquireDistance)*.03f;
        if(S<Score){Score=S;Best=A;}
    }
    Clear();return Best&&SetTarget(Best);
}
bool UMechaLockOnComponent::SwitchTarget(int Direction)
{
    auto* M=Cast<AMechaCharacter>(GetOwner());
    if(!GetTarget()||M->GetMechaCombat()->IsDashSkill()||SwitchCooldown>0)return false;
    FVector2 Current;if(!ProjectTarget(Current))Current=FVector2(0,0);
    AActor* Best=nullptr;float Score=1e9f;
    for(auto* R:M->GetMechaCombat()->Targets())
    {
        if(!Eligible(R)||R->GetOwner()==GetTarget())continue;
        auto* A=R->GetOwner();FVector2 P;
        if((A->GetActorLocation()-M->GetActorLocation()).Size()>AcquireDistance||!Project(A->GetActorLocation()+R->LockOnOffset,P)||
            (P.X-Current.X)*Direction<=.025f||!Visible(A,A->GetActorLocation()+R->LockOnOffset))continue;
        const float S=std::abs(P.X-Current.X)+std::abs(P.Y-Current.Y)*.4f;
        if(S<Score){Score=S;Best=A;}
    }
    SwitchCooldown=.3f;return Best&&SetTarget(Best);
}
bool UMechaLockOnComponent::HandleLookInput(float X,float Y,float DT)
{
    auto* M=Cast<AMechaCharacter>(GetOwner());
    return GetTarget()||M->GetMechaCombat()->GetDashPhase()>=2;
}
bool UMechaLockOnComponent::HandleDirectionalSwitchInput(float X,float Y,float DT)
{
    auto* M=Cast<AMechaCharacter>(GetOwner());
    if(!GetTarget())return M->GetMechaCombat()->GetDashPhase()>=2;
    SwitchAccum*=std::exp(-10*DT);
    if(std::abs(X)<.5f){NeutralTime+=DT;if(NeutralTime>.08f){bSwitchArmed=true;SwitchAccum=0;}}
    else
    {
        NeutralTime=0;
        if(SwitchAccum*X<0)SwitchAccum=0;
        SwitchAccum+=X;
        if(bSwitchArmed&&std::abs(SwitchAccum)>=SwitchThreshold)
        {SwitchTarget(SwitchAccum>0?1:-1);bSwitchArmed=false;SwitchAccum=0;}
    }
    return true;
}
void UMechaLockOnComponent::HoldCamera(float Seconds) { CameraHold=std::max(CameraHold,Seconds); }
void UMechaLockOnComponent::Update(float DT)
{
    auto* M=Cast<AMechaCharacter>(GetOwner());auto* PC=M->GetController();
    SwitchCooldown=std::max(0.f,SwitchCooldown-DT);CameraHold=std::max(0.f,CameraHold-DT);
    const bool Allowed=PC&&PC->GetPawn()==M&&!M->IsMechaDestroyed()&&!M->IsDebugControlsOpen()&&!PC->UsesFreeCursorInput()&&
        !PC->IsCinematicInputBlocked()&&!PC->IsSequenceGameplayLocked()&&
        (!GetWorld()->GetGameMode()||GetWorld()->GetGameMode()->AllowsPlayerControllerInput());
    DWORD Foreground=0;GetWindowThreadProcessId(GetForegroundWindow(),&Foreground);
    // Optional Windows pad support without a new link-time/runtime dependency.
    using FReadPad=DWORD(WINAPI*)(DWORD,XINPUT_STATE*);
    static const auto ReadPad=[]()->FReadPad
    {
        HMODULE Module=LoadLibraryW(L"xinput1_4.dll");
        if(!Module)Module=LoadLibraryW(L"xinput9_1_0.dll");
        return Module?reinterpret_cast<FReadPad>(GetProcAddress(Module,"XInputGetState")):nullptr;
    }();
    XINPUT_STATE Pad{};
    const bool Focused=Allowed&&Foreground==GetCurrentProcessId();
    if(Focused&&ReadPad)
        for(DWORD Index=0;Index<4;++Index)if(ReadPad(Index,&Pad)==ERROR_SUCCESS)break;
    const bool Middle=Focused&&(PC->IsKeyDown(VK_MBUTTON)||(Pad.Gamepad.wButtons&XINPUT_GAMEPAD_RIGHT_THUMB));
    if(!bInitialized){MovementYaw=PC?PC->ControlRotation.Yaw:0;bInitialized=true;}
    if(!Allowed){Clear();bWasMiddleDown=true;return;}
    if(Middle&&!bWasMiddleDown)Toggle();bWasMiddleDown=Middle;
    if(Focused&&GetTarget())
        HandleDirectionalSwitchInput(std::abs(int(Pad.Gamepad.sThumbRX))>16384?float(Pad.Gamepad.sThumbRX)/32767.f*SwitchThreshold*2:0,0,DT);
    if(M->GetMechaCombat()->IsDashSkill())ResetWheelInput();
    if(Target&&!GetTarget())Clear();
    if(GetTarget())
    {
        if((GetTarget()->GetActorLocation()-M->GetActorLocation()).Size()>MaintainDistance)Clear();
        else {OccludedTime=Visible(GetTarget(),GetAimPoint())?0:OccludedTime+DT;if(OccludedTime>OcclusionGrace)Clear();}
    }
    if(GetTarget()&&CameraHold<=0&&!M->GetMechaCombat()->IsDashTravel())
    {
        FRotator Desired;Desired.LookDirection(GetAimPoint()-(M->GetActorLocation()+M->GetMechaCameraArm()->TargetOffset));
        const float Alpha=1-std::exp(-8*DT);
        PC->ControlRotation.Yaw+=std::clamp(std::remainder(Desired.Yaw-PC->ControlRotation.Yaw,360.f)*Alpha,-CameraYawSpeed*DT,CameraYawSpeed*DT);
        PC->ControlRotation.Pitch+=std::clamp((std::clamp(Desired.Pitch,-35.f,45.f)-PC->ControlRotation.Pitch)*Alpha,-CameraPitchSpeed*DT,CameraPitchSpeed*DT);
    }
    // The movement basis follows the orbit at a bounded rate after a pass-through.
    if(M->GetMechaCombat()->IsDashSkill())return;
    MovementYaw+=std::clamp(std::remainder(PC->ControlRotation.Yaw-MovementYaw,360.f),-180*DT,180*DT);
    if(!GetTarget()&&CameraHold<=0)MovementYaw=PC->ControlRotation.Yaw;
}

bool UMechaLockOnComponent::CycleTarget(int Steps)
{
    auto* M=Cast<AMechaCharacter>(GetOwner());auto* Current=GetTarget();
    if(!Current||!Steps||M->GetMechaCombat()->IsDashSkill())return false;
    struct FCandidate { AActor* Actor; FVector2 Screen; float Distance; };
    TArray<FCandidate> Candidates;
    for(auto* R:M->GetMechaCombat()->Targets())
    {
        if(!Eligible(R))continue;
        auto* A=R->GetOwner();FVector2 P(0,0);
        const float Distance=(A->GetActorLocation()-M->GetActorLocation()).Size();
        const bool OnScreen=Project(A->GetActorLocation()+R->LockOnOffset,P);
        // The maintained target stays an anchor even beyond the acquire range or briefly offscreen.
        if(A!=Current&&(Distance>AcquireDistance||!OnScreen||!Visible(A,A->GetActorLocation()+R->LockOnOffset)))continue;
        Candidates.Add({A,P,Distance});
    }
    std::sort(Candidates.begin(),Candidates.end(),[](const auto& A,const auto& B)
    {
        if(A.Screen.X!=B.Screen.X)return A.Screen.X<B.Screen.X;
        if(A.Screen.Y!=B.Screen.Y)return A.Screen.Y>B.Screen.Y;
        if(A.Distance!=B.Distance)return A.Distance<B.Distance;
        return A.Actor->GetUUID()<B.Actor->GetUUID();
    });
    if(Candidates.Num()<2)return false;
    int Index=-1;
    for(int I=0;I<Candidates.Num();++I)if(Candidates[I].Actor==Current){Index=I;break;}
    if(Index<0)return false;
    const int Count=Candidates.Num();
    const int Next=((Index+Steps%Count)%Count+Count)%Count;
    return Candidates[Next].Actor!=Current&&SetTarget(Candidates[Next].Actor);
}
bool UMechaLockOnComponent::HandleWheelInput(float Delta)
{
    auto* M=Cast<AMechaCharacter>(GetOwner());auto* PC=M->GetController();
    if(!std::isfinite(Delta)||!PC||PC->GetPawn()!=M||M->IsMechaDestroyed()||M->IsDebugControlsOpen()||
       PC->UsesFreeCursorInput()||PC->IsCinematicInputBlocked()||!GetTarget()||M->GetMechaCombat()->IsDashSkill()||
       (GetWorld()->GetGameMode()&&!GetWorld()->GetGameMode()->AllowsPlayerControllerInput()))
    {ResetWheelInput();return false;}
    const float Total=std::clamp(WheelRemainder+Delta,-120000.f,120000.f);
    const int Steps=static_cast<int>(Total/float(WHEEL_DELTA));
    const float Remainder=Total-Steps*float(WHEEL_DELTA);
    const bool Changed=Steps&&CycleTarget(Steps);
    // SetTarget resets old input; retain only this event's sub-notch remainder.
    WheelRemainder=Remainder;
    return Changed;
}
