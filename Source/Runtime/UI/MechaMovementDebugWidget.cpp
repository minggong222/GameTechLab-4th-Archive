#include "EnginePCH.h"
#include "MechaMovementDebugWidget.h"
#include "Components/MechaCombatComponent.h"
#include "UI/Button.h"
#include "UI/TextBlock.h"
#include "Text/Font.h"
#include "Asset/AssetManager.h"
#include "Engine/World.h"
#include "GameFramework/PlayerController.h"
#include "Gameplay/Actor/MechaCharacter.h"
#include "Components/MechaMovementComponent.h"
#include "Components/MechaEnergyComponent.h"
#include "Components/MechaSpringArmComponent.h"
#include "Components/CapsuleComponent.h"
#include "Render/LineBatcher.h"
#include "Input/InputSystem.h"
#include <algorithm>

AMechaCharacter* UMechaMovementDebugWidget::Robot() const
{
    auto* World=GetOwningWorld();auto* PC=World?World->GetPlayerController():nullptr;
    return PC?Cast<AMechaCharacter>(PC->GetPawn()):nullptr;
}
void UMechaMovementDebugWidget::NativeConstruct()
{
    Font=UAssetManager::GetAssetByPath<UFont>("Engine/Fonts/Pretendard.json");
    auto* Root=NewObject<UCanvasPanel>(this);SetRootWidget(Root);
    auto Add=[&](const FString& Label,std::function<void()> Action)
    {
        const int I=Buttons.Num();auto* Button=NewObject<UButton>(this);
        Button->Offsets=FVector4(32.0f+(I%3)*174.0f,360.0f+(I/3)*38.0f,164,32);
        Button->OnClicked=Action;
        auto* Text=NewObject<UTextBlock>(this);Text->Text=Label;Text->FontSize=18;Text->bAutoSize=false;
        Text->Anchors=FVector4(0,0,1,1);Text->Offsets=FVector4(4,0,4,0);
        Text->Visibility=static_cast<int32>(EUIVisibility::HitTestInvisible);
        Button->AddChild(Text);Root->AddChild(Button);Buttons.Add(Button);
    };
    Add("상세 정보",[this]{bDetailed=!bDetailed;});
    Add("에너지 회복",[this]{if(auto* M=Robot())M->GetMechaEnergy()->Refill();});
    Add("시작 위치 복귀",[this]{if(auto* M=Robot())M->DebugResetMovement();});
    Add("무한 에너지",[this]{if(auto* M=Robot())M->GetMechaEnergy()->SetInfinite(!M->GetMechaEnergy()->IsInfinite());});
    Add("기록 지우기",[this]{if(auto* M=Robot())M->GetMechaMovement()->ClearHistory();});
    Add("충돌 캡슐",[this]{bCapsule=!bCapsule;});
    Add("방향 화살표",[this]{bDirections=!bDirections;});
    Add("충돌 지점",[this]{bContact=!bContact;});
    Add("이동 / 전투",[this]{SwitchPage();});
    Add("허수아비 리셋",[this]{if(auto* M=Robot())M->GetMechaCombat()->ResetTargets();});
    Add("단일 배치",[this]{if(auto* M=Robot())M->GetMechaCombat()->SpawnTargets(0);});
    Add("부채꼴 배치",[this]{if(auto* M=Robot())M->GetMechaCombat()->SpawnTargets(1);});
    Add("앞뒤 겹침 배치",[this]{if(auto* M=Robot())M->GetMechaCombat()->SpawnTargets(2);});
    Add("허수아비 무적",[this]{if(auto* M=Robot())M->GetMechaCombat()->ToggleInvincible();});
    Add("밀려남 전환",[this]{if(auto* M=Robot())M->GetMechaCombat()->ToggleKnockback();});
    Add("판정 표시",[this]{if(auto* M=Robot())M->GetMechaCombat()->bDrawDebug=!M->GetMechaCombat()->bDrawDebug;});
    Add("피해 +5",[this]{if(auto* M=Robot())M->GetMechaCombat()->Damage+=5;});
    Add("피해 -5",[this]{if(auto* M=Robot())M->GetMechaCombat()->Damage=std::max(1.0f,M->GetMechaCombat()->Damage-5);});
    Add("접근 +0.5m",[this]{if(auto* M=Robot())M->GetMechaCombat()->ApproachDistance=std::min(4.0f,M->GetMechaCombat()->ApproachDistance+.5f);});
    Add("접근 -0.5m",[this]{if(auto* M=Robot())M->GetMechaCombat()->ApproachDistance=std::max(0.0f,M->GetMechaCombat()->ApproachDistance-.5f);});
    Add("보정 전환",[this]{if(auto* M=Robot()){auto* C=M->GetMechaCombat();C->AssistAngle=C->AssistAngle>0?0.0f:18.0f;}});
    Add("베기 속도 +",[this]{if(auto* M=Robot()){auto* C=M->GetMechaCombat();C->SetTiming(std::max(.08f,C->Windup-.02f),std::max(.10f,C->Active-.02f),std::max(.12f,C->Recovery-.02f));}});
    Add("베기 속도 -",[this]{if(auto* M=Robot()){auto* C=M->GetMechaCombat();C->SetTiming(std::min(.5f,C->Windup+.02f),std::min(.5f,C->Active+.02f),std::min(.8f,C->Recovery+.02f));}});
    Add("칼 길이 전환",[this]{if(auto* M=Robot()){auto* C=M->GetMechaCombat();C->BladeLength=C->BladeLength>3?3.0f:4.0f;}});
    Add("판정 굵기 전환",[this]{if(auto* M=Robot()){auto* C=M->GetMechaCombat();C->BladeRadius=C->BladeRadius>.3f?.25f:.45f;}});
    Add("감속 시간 +",[this]{if(auto* M=Robot())M->GetMechaMovement()->AttackGlideDuration=std::min(1.5f,M->GetMechaMovement()->AttackGlideDuration+.1f);});
    Add("감속 시간 -",[this]{if(auto* M=Robot())M->GetMechaMovement()->AttackGlideDuration=std::max(.2f,M->GetMechaMovement()->AttackGlideDuration-.1f);});
    Add("검기 원거리 피격",[this]{if(auto* M=Robot())M->GetMechaCombat()->DebugChargeHit(true);});
    Add("검기 근거리 피격",[this]{if(auto* M=Robot())M->GetMechaCombat()->DebugChargeHit(false);});
    Add("검기 CD 초기화",[this]{if(auto* M=Robot())M->GetMechaCombat()->DebugResetChargeCooldown();});
    Add("검 손잡이 +Z",[this]{if(auto* M=Robot())M->GetMechaCombat()->GripOffset.Z+=.05f;});
    Add("검 손잡이 -Z",[this]{if(auto* M=Robot())M->GetMechaCombat()->GripOffset.Z-=.05f;});
    KRS_LOG(Info,"[MechaDebug] Runtime panel constructed; F3 visibility, F2 controls");
}
void UMechaMovementDebugWidget::AddWrapped(const FString& Text)
{
    FString Line;int Count=0;
    for(size_t I=0;I<Text.size();)
    {
        const unsigned char C=Text[I];const size_t N=C<128?1:((C&0xE0)==0xC0?2:((C&0xF0)==0xE0?3:4));
        if(Count==28){Rows.Add(Line);Line.clear();Count=0;}
        Line+=Text.substr(I,N);I+=N;++Count;
    }
    if(!Line.empty())Rows.Add(Line);
}
void UMechaMovementDebugWidget::NativeTick(float DT)
{
    auto* M=Robot();Rows.Reset();if(!M){Rows.Add("로봇 조작 대기 중");return;}
    auto* Move=M->GetMechaMovement();auto* E=M->GetMechaEnergy();auto* Camera=M->GetMechaCameraArm();
    bGround=Move->IsMovingOnGround();bWarning=Move->IsMessageError();bInfinite=E->IsInfinite();
    EnergyFraction=E->GetMaximum()>0?E->GetCurrent()/E->GetMaximum():0;
    Rows.Add(FString("위치 상태: ")+(bGround?"지상":"공중"));
    Rows.Add("이동 행동: "+Move->GetDriveLabel());
    Rows.Add(std::format("수평 속도: {:.1f} m/s",Move->GetPlanarSpeed()));
    Rows.Add(std::format("상승 속도: {:+.1f} m/s",Move->Velocity.Z));
    Rows.Add(std::format("에너지: {:.1f} / {:.0f}{}",E->GetCurrent(),E->GetMaximum(),bInfinite?"  [무한 활성]":""));
    const float Cost=Move->IsAssaultBoosting()?E->AssaultCost:(Move->IsAscending()?E->RiseCost:0.0f);
    Rows.Add(std::format("소비: {:.1f}/초 | 회복 대기: {:.1f}초",Cost,E->GetRechargeWait()));
    Rows.Add(std::format("퀵부스트 남음 {:.1f}초 / 재사용 {:.1f}초",Move->GetQuickBoostRemaining(),Move->GetQuickBoostCooldown()));
    auto* PC=M->GetController();
    Rows.Add(std::format("입력 {}{}{}{} {} {} {}",
        PC&&PC->IsKeyDown('W')?"W":"-",PC&&PC->IsKeyDown('A')?"A":"-",PC&&PC->IsKeyDown('S')?"S":"-",PC&&PC->IsKeyDown('D')?"D":"-",
        PC&&PC->IsKeyDown(VK_SPACE)?"Space":"-----",PC&&PC->IsKeyDown(VK_SHIFT)?"Shift":"-----",PC&&PC->IsKeyDown(VK_CONTROL)?"Ctrl":"----"));
    Rows.Add("최근 요청 / 제한 원인:");AddWrapped(Move->GetLastMessage());
    if(bDetailed)
    {
        Rows.Add(std::format("바닥: {} | 경사: {:.1f}도",Move->HasDebugFloor()?"있음":"없음",Move->GetFloorAngle()));
        Rows.Add(std::format("수평 가속도: {:.1f} m/s²",Move->GetPlanarAcceleration().Size()));
        Rows.Add(std::format("추진: {:.1f} | 회피: {:.1f} m/s",Move->GetAssaultSpeed(),Move->GetQuickBoostPeakSpeed()));
        Rows.Add(std::format("카메라 롤: {:.1f}도 | 지연: {:.2f}m",Camera->GetCameraRoll(),Camera->GetLagOffset().Size()));
        Rows.Add(std::format("카메라 충돌: {} | 침투 복구: {}회",Camera->IsCameraBlocked()?"있음":"없음",Move->RecoveryCount));
        Rows.Add(std::format("FPS: {:.0f} | 캡슐 {} / 방향 {} / 접촉 {}",DT>0?1/DT:0,bCapsule?"켜짐":"꺼짐",bDirections?"켜짐":"꺼짐",bContact?"켜짐":"꺼짐"));
        Rows.Add("최근 상태 기록:");
        const auto& History=Move->GetHistory();
        for(int I=std::max(0,static_cast<int>(History.Num())-3);I<static_cast<int>(History.Num());++I)Rows.Add(History[I]);
    }
    if(bCombat)Rows=M->GetMechaCombat()->GetDebugRows();
    for(int I=0;I<Buttons.Num();++I)
    {
        Buttons[I]->Visibility=static_cast<int32>(bControlsOpen && IsControlOnPage(I)?EUIVisibility::Visible:EUIVisibility::Hidden);
        const int Slot=bCombat?(I==8?0:I-8):I;
        Buttons[I]->Offsets.X=32.0f+(Slot%3)*174.0f;
        Buttons[I]->Offsets.Y=(bCombat?390.0f:(bDetailed?640.0f:360.0f))+(Slot/3)*38.0f;
    }
    const bool Active[]={bDetailed,false,false,bInfinite,false,bCapsule,bDirections,bContact};
    for(int I=0;I<Buttons.Num();++I)Buttons[I]->NormalColor=(I<8&&Active[I])?FLinearColor(.1f,.35f,.4f,.95f):FLinearColor(.12f,.15f,.2f,.9f);
    if(bDirections)Rows.Add("흰색: 입력 / 파랑: 속도 / 주황: 추진");
}
void UMechaMovementDebugWidget::DrawWorldDebug(FLineBatcher& Batch) const
{
    if(!bPanelVisible)return;
    auto* M=Robot();if(!M)return;auto* Move=M->GetMechaMovement();
    if(bCombat){M->GetMechaCombat()->DrawDebug(Batch);return;}
    auto* Lines=&Batch;
    const FVector Center=M->GetActorLocation();
    if(bCapsule)
    {
        auto* Cap=M->GetCapsuleComponent();const float R=Cap->GetScaledCapsuleRadius(),H=Cap->GetScaledCapsuleHalfHeight()-R;
        const FVector4 Green(0,1,0,1);Lines->AddSphere(Center+FVector(0,0,H),R,Green);Lines->AddSphere(Center-FVector(0,0,H),R,Green);
        for(const FVector& Side:{FVector(R,0,0),FVector(-R,0,0),FVector(0,R,0),FVector(0,-R,0)})Lines->AddLine(Center+Side+FVector(0,0,H),Center+Side-FVector(0,0,H),Green);
    }
    if(bDirections)
    {
        auto Arrow=[&](FVector Dir,float Length,const FVector4& Color){if(Dir.SizeSquared()<SMALL_NUMBER)return;Dir=Dir.GetSafeNormal();const FVector Tip=Center+Dir*Length;Lines->AddLine(Center,Tip,Color);Lines->AddPyramid(Tip-Dir*.3f,Tip,.12f,Color);};
        Arrow(Move->GetMoveIntent(),2,FVector4(1,1,1,1));Arrow(Move->Velocity,3,FVector4(0,.6f,1,1));Arrow(Move->GetDriveDirection(),4,FVector4(1,.5f,0,1));
    }
    if(bContact&&Move->ContactTime>0)
    {
        Lines->AddSphere(Move->LastContactPoint,.08f,FVector4(1,0,0,1));
        Lines->AddLine(Move->LastContactPoint,Move->LastContactPoint+Move->LastContactNormal,FVector4(1,0,0,1));
    }
}
void UMechaMovementDebugWidget::Paint(FUIDrawList& List,float Opacity) const
{
    if(!bPanelVisible||!Font)return;
    const float S=CachedScale;const float X=CachedRect.X+20*S,Y=CachedRect.Y+20*S;
    const float Height=bCombat?(bControlsOpen?770.0f:390.0f):bControlsOpen?(bDetailed?800:520):(bDetailed?640:360);
    List.AddRect({X,Y,560*S,Height*S},FLinearColor(.025f,.04f,.06f,.91f*Opacity));
    List.AddText({X+12*S,Y+8*S,536*S,30*S},bCombat?"로봇 전투 디버그 [F3 표시 / F2 조작]":"로봇 이동 디버그 [F3 표시 / F2 조작]",*Font,22*S,FLinearColor(.75f,.9f,1,Opacity),0);
    float Top=Y+48*S;
    for(int I=0;I<Rows.Num();++I)
    {
        FLinearColor Color(1,1,1,Opacity);
        if(!bCombat&&I==0)Color=bGround?FLinearColor(.3f,1,.5f,Opacity):FLinearColor(.3f,.7f,1,Opacity);
        if(!bCombat&&((I>=8&&I<=10&&bWarning)||(I==4&&bInfinite)))Color=FLinearColor(1,.6f,.2f,Opacity);
        List.AddText({X+12*S,Top,536*S,22*S},Rows[I],*Font,18*S,Color,0);Top+=22*S;
        if(!bCombat&&I==4){List.AddRect({X+12*S,Top,520*S,8*S},FLinearColor(.15f,.2f,.25f,Opacity));List.AddRect({X+12*S,Top,520*S*EnergyFraction,8*S},FLinearColor(.2f,.8f,1,Opacity));Top+=14*S;}
    }
    if(bControlsOpen)
    {
        const float HelpY=bCombat?730.0f:(bDetailed?584.0f:304.0f);
        List.AddText({X+12*S,Y+HelpY*S,536*S,24*S},"↑↓ 선택 / Enter 실행 / Tab 이동·전투 / F2 복귀",*Font,16*S,FLinearColor(1,.7f,.2f,Opacity),0);
    }
    Super::Paint(List,Opacity);
    if(bControlsOpen && SelectedControl>=0 && SelectedControl<Buttons.Num())
    {
        const auto& R=Buttons[SelectedControl]->GetCachedRect();
        const float T=2*S;
        const FLinearColor Color(1,.75f,.2f,Opacity);
        List.AddRect({R.X-T,R.Y-T,R.W+2*T,T},Color);
        List.AddRect({R.X-T,R.Y+R.H,R.W+2*T,T},Color);
        List.AddRect({R.X-T,R.Y,T,R.H},Color);
        List.AddRect({R.X+R.W,R.Y,T,R.H},Color);
    }
}
UWidget* UMechaMovementDebugWidget::HitTest(float X,float Y)
{
    if(!bPanelVisible||!bControlsOpen)return nullptr;
    for(auto* Button:Buttons)if(auto* Hit=Button->HitTest(X,Y))return Hit;
    return nullptr;
}
int UMechaMovementDebugWidget::GetDrawVertexCount() const
{
    FUIDrawList List;Paint(List,1);return List.GetVertices().Num();
}

bool UMechaMovementDebugWidget::ActivateControl(int Index)
{
    if(!bPanelVisible||!bControlsOpen||Index<0||Index>=Buttons.Num()||!IsControlOnPage(Index))return false;
    // Keyboard activation must not depend on pointer coordinates or cached layout.
    if(!Buttons[Index]->OnClicked)return false;
    Buttons[Index]->OnClicked();return true;
}

bool UMechaMovementDebugWidget::IsControlOnPage(int Index) const
{
    return Index==8 || (bCombat?Index>=9:Index<8);
}

void UMechaMovementDebugWidget::SwitchPage()
{
    bCombat=!bCombat;
    SelectedControl=bCombat?9:0;
}

void UMechaMovementDebugWidget::HandleKeyboardInput()
{
    if(!bPanelVisible||!bControlsOpen||Buttons.Num()==0)return;
    auto* M=Robot();auto* PC=M?M->GetController():nullptr;
    if(!PC)return;
    const auto Pressed=[PC](EKeyCode Key)
    {
        return PC->IsKeyDown(static_cast<int32>(Key)) && FInputSystem::IsKeyPressed(Key);
    };
    if(Pressed(EKeyCode::Tab)){SwitchPage();return;}
    const int Step=Pressed(EKeyCode::Down)?1:(Pressed(EKeyCode::Up)?-1:0);
    if(Step)
    {
        const int Count=static_cast<int>(Buttons.Num());
        do {SelectedControl=(SelectedControl+Step+Count)%Count;}
        while(!IsControlOnPage(SelectedControl));
    }
    if(Pressed(EKeyCode::Enter))ActivateControl(SelectedControl);
}
