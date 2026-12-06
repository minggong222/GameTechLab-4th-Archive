#include "EnginePCH.h"
#include "MechaHUDWidget.h"
#include "Components/MechaCombatComponent.h"
#include "Components/MechaLockOnComponent.h"
#include "Components/MechaMovementComponent.h"
#include "Components/MechaHealthComponent.h"
#include "Components/MechaEnergyComponent.h"
#include "Gameplay/Actor/MechaCharacter.h"
#include "Gameplay/Actor/MechaBarrier.h"
#include "Gameplay/Animation/MechaAnimInstance.h"
#include "Engine/World.h"
#include "Engine/GameInstance.h"
#include "Engine/GameplayStatics.h"
#include "GameFramework/PlayerController.h"
#include "GameFramework/GameMode.h"
#include "Asset/AssetManager.h"
#include "Text/Font.h"
#include <algorithm>
#include <cmath>

FMechaHUDLayout FMechaHUDLayout::FromRect(const FUIRect& R)
{
    FMechaHUDLayout L;
    L.Scale=std::min(R.W/1920.f,R.H/1080.f);
    L.CenterX=R.X+R.W*.5f;L.CenterY=R.Y+R.H*.5f;
    L.LeftX=R.X+72*L.Scale;L.BottomY=R.Y+R.H-182*L.Scale;
    L.SkillsX=R.X+R.W-772*L.Scale;
    return L;
}
bool UMechaHUDWidget::ShouldDraw(AMechaCharacter* M)
{
    auto* W=M?M->GetWorld():nullptr;auto* PC=W?W->GetPlayerController():nullptr;
    if(!PC||PC->GetPawn()!=M||PC->IsCinematicInputBlocked())return false;
    auto* Game=UGameplayStatics::GetGameInstance(W);
    return (!Game||Game->GetValue("CinematicActive",0)<=0)&&(!W->GetGameMode()||W->GetGameMode()->AllowsPlayerControllerInput());
}
void UMechaHUDWidget::NativeConstruct()
{
    Font=UAssetManager::GetAssetByPath<UFont>("Engine/Fonts/Pretendard.json");Visibility=int32(EUIVisibility::HitTestInvisible);
}
void UMechaHUDWidget::NativeTick(float DT) { if(std::isfinite(DT)&&DT>0)Clock+=DT; }
void UMechaHUDWidget::Paint(FUIDrawList& List,float Opacity) const
{
    auto* W=GetOwningWorld();auto* PC=W?W->GetPlayerController():nullptr;auto* M=PC?Cast<AMechaCharacter>(PC->GetPawn()):nullptr;
    if(!Font||!ShouldDraw(M))return;
    const auto& R=GetCachedRect();if(R.W<=0||R.H<=0)return;
    const auto L=FMechaHUDLayout::FromRect(R);const float S=L.Scale;
    auto* C=M->GetMechaCombat();auto* V=M->GetMechaMovement();auto* H=M->GetMechaHealth();auto* E=M->GetMechaEnergy();
    const auto& Style=C->GetHUDSettings();
    const FLinearColor White(.88f,.95f,1,1),Muted(.57f,.67f,.72f,1),Cyan(.32f,.90f,1,1),Amber(1,.70f,.30f,1),Red(1,.20f,.16f,1);
    auto Rect=[&](float X,float Y,float Width,float Height,FLinearColor Color)
    {Color.A*=Opacity;List.AddRect({X,Y,Width*S,Height*S},Color);};
    auto Line=[&](float X,float Y,float A,float B,float Width,FLinearColor Color)
    {
        List.AddLine({X,Y},{A,B},(Width+1.4f)*S,FLinearColor(0,0,0,.55f*Opacity));
        Color.A*=Opacity;List.AddLine({X,Y},{A,B},Width*S,Color);
    };
    auto Text=[&](float X,float Y,float Width,const FString& Value,float Size,FLinearColor Color,int Justify=0)
    {
        List.AddText({X+S,Y+S,Width*S,28*S},Value,*Font,Size*S,FLinearColor(0,0,0,.85f*Opacity),Justify);
        Color.A*=Opacity;List.AddText({X,Y,Width*S,28*S},Value,*Font,Size*S,Color,Justify);
    };
    auto Bar=[&](float X,float Y,float Width,float Ratio,FLinearColor Color)
    {Rect(X,Y,Width,4,FLinearColor(.12f,.17f,.20f,.65f));Rect(X,Y,Width*std::clamp(Ratio,0.f,1.f),4,Color);};
    auto Arc=[&](float X,float Y,float Radius,float Start,float End,float Width,FLinearColor Color)
    {
        List.AddArc({X,Y},Radius*S,Start,End,(Width+1.4f)*S,FLinearColor(0,0,0,.35f*Opacity));
        Color.A*=Opacity;List.AddArc({X,Y},Radius*S,Start,End,Width*S,Color);
    };
    const float HP=H->MaxHealth>0?H->Health/H->MaxHealth:0,EN=E->GetMaximum()>0?E->GetCurrent()/E->GetMaximum():0;
    const auto HPColor=HP<=.25f?Red:White;const auto ENColor=EN<.18f?Amber:Cyan;
    const float X=L.LeftX,Y=L.BottomY;
    Rect(X-12*S,Y-10*S,354,140,FLinearColor(.01f,.025f,.035f,.24f));
    Text(X,Y,40,"AP",22,Muted);Text(X+50*S,Y-3*S,116,std::format("{:04.0f}",H->Health),32,HPColor);
    Text(X+170*S,Y,155,std::format("/ {:.0f}",H->MaxHealth),20,Muted);Bar(X,Y+43*S,330,HP,HPColor);
    Text(X,Y+66*S,40,"EN",22,Muted);Text(X+50*S,Y+64*S,116,std::format("{:03.0f}",E->GetCurrent()),28,ENColor);
    Text(X+170*S,Y+66*S,155,std::format("/ {:.0f}",E->GetMaximum()),20,Muted);Bar(X,Y+109*S,330,EN,ENColor);

    const bool Operate=M->CanOperate()&&!PC->UsesFreeCursorInput();
    const FString CommonBlock=M->IsMechaDestroyed()?"SYSTEM DOWN":M->IsMechaStunned()?"기절 중":"조작 불가";
    for(int I=0;I<3;++I)
    {
        const float A=L.SkillsX+I*240*S;
        Rect(A-10*S,Y-10*S,230,122,FLinearColor(.01f,.025f,.035f,.24f));
        if(I>0)Line(A-20*S,Y,A-20*S,Y+98*S,.7f,FLinearColor(.55f,.65f,.70f,.4f));
        auto IconLine=[&](float AX,float AY,float BX,float BY){Line(A+AX*S,Y+AY*S,A+BX*S,Y+BY*S,1.5f,White);};
        if(I==0)
        {
            IconLine(2,6,15,2);IconLine(15,2,28,6);IconLine(28,6,26,22);IconLine(26,22,15,33);IconLine(15,33,4,22);IconLine(4,22,2,6);
        }
        else if(I==1)
        {
            IconLine(3,29,24,3);IconLine(24,3,30,2);IconLine(30,2,29,8);IconLine(29,8,8,34);
            IconLine(2,23,14,33);IconLine(5,30,0,36);IconLine(23,24,36,24);IconLine(31,19,36,24);IconLine(36,24,31,29);
        }
        else
        {
            Arc(A+3*S,Y+18*S,16,-1.3f,1.3f,1.5f,White);Arc(A+9*S,Y+18*S,16,-1.3f,1.3f,1.5f,White);
        }
        Text(A+45*S,Y,175,I==0?"[Q]  쉴드":I==1?"[E]  돌진베기":"[RMB]  검기",20,White);
        FString Status,Detail;FLinearColor Color=White;float Ratio=1;
        const float CD=I==0?M->GetBarrierCooldown():I==1?C->GetDashCooldown():C->GetChargeCooldown();
        Detail=std::format("CD {:.1f}s",CD);
        if(I==0&&M->GetActiveBarrier())
        {
            auto* B=M->GetActiveBarrier();Status=std::format("전개 중  {:.1f}s",B->GetRemaining());Color=Cyan;
            Ratio=B->GetMaximum()>0?B->GetHealth()/B->GetMaximum():0;Detail+=std::format(" · {:.0f}%",Ratio*100);
        }
        else if(I==1&&C->IsDashSkill())
        {Status=C->GetDashPhase()==1?"준비 동작":C->GetDashPhase()==2?"돌진 중":"후딜";Color=Cyan;}
        else if(I==2&&C->IsChargeSkill())
        {Status=C->IsCharging()?std::format("CHARGE {}",C->GetChargeStage()):"발사 · 후딜";Color=Cyan;Ratio=C->IsCharging()?C->GetChargeProgress():0;}
        else if(CD>0)
        {Status=std::format("{:.1f}s",CD);Color=Amber;const float Max=I==0?M->GetBarrierInterval():I==1?C->DashCooldown:C->ChargeCooldown;Ratio=Max>0?1-CD/Max:0;}
        else
        {
            const bool Available=Operate&&(I==0?M->CanDeployBarrier():I==1?C->CanStartDashSlash():C->CanStartCharge());
            Status=Available?"READY":!Operate?CommonBlock:I==1&&!V->IsMovingOnGround()?"지상 전용":
                (I!=0&&(V->IsQuickBoosting()||V->IsAssaultBoosting()||V->IsAttackGliding()))?"부스트 중":C->IsAttacking()?"다른 동작 중":"사용 불가";
            if(!Available){Color=Muted;Ratio=0;}
        }
        Text(A+45*S,Y+35*S,175,Status,19,Color);Text(A+45*S,Y+64*S,175,Detail,15,Muted);
        if(I==2&&C->IsCharging())
        {
            for(int J=0;J<3;++J)Bar(A+J*76*S,Y+96*S,68,C->GetChargeStage()>J?1.f:0.f,Cyan);
        }
        else Bar(A,Y+96*S,220,Ratio,Color);
    }

    // 1·2·3번 키 스킬: 위 카드 줄과 같은 칸에 한 줄 위로 (쿨다운은 Lua GAS가 SetMechaSkillHUD로 채운다)
    {
        auto* Anim=M->GetMechaAnimInstance();
        const int Playing=Anim?Anim->GetPlayingSkill():0;
        const float SY=Y-140*S;
        for(int I=0;I<3;++I)
        {
            const float A=L.SkillsX+I*240*S;
            Rect(A-10*S,SY-10*S,230,122,FLinearColor(.01f,.025f,.035f,.24f));
            if(I>0)Line(A-20*S,SY,A-20*S,SY+98*S,.7f,FLinearColor(.55f,.65f,.70f,.4f));
            auto IconLine=[&](float AX,float AY,float BX,float BY){Line(A+AX*S,SY+AY*S,A+BX*S,SY+BY*S,1.5f,White);};
            if(I==0)
            {
                // 회전 베기: 도는 화살표 원 + 칼
                Arc(A+17*S,SY+18*S,14,.5f,5.6f,1.5f,White);IconLine(28,7,31,15);IconLine(31,15,23,13);
                IconLine(10,26,24,10);
            }
            else if(I==1)
            {
                // 대지 강타: 내리꽂는 칼 + 땅 + 퍼지는 충격
                IconLine(17,1,17,24);IconLine(12,6,22,6);IconLine(17,24,14,19);IconLine(17,24,20,19);
                IconLine(2,30,32,30);IconLine(4,24,0,34);IconLine(30,24,34,34);IconLine(9,34,7,37);IconLine(25,34,27,37);
            }
            else
            {
                // 검풍 난무: 엇갈리는 베기 세 줄
                IconLine(3,6,25,28);IconLine(30,4,8,30);IconLine(2,22,34,14);
            }
            Text(A+45*S,SY,175,I==0?"[1]  회전 베기":I==1?"[2]  대지 강타":"[3]  검풍 난무",20,White);
            const auto& State=M->GetSkillHUDState(I);
            FString Status;FLinearColor Color=White;float Ratio=1;
            const FString Detail=std::format("CD {:.1f}s",State.Cooldown);
            if(Playing==I+1)
            {Status=std::format("발동 중  {:.1f}s",Anim->GetSkillRemaining());Color=Cyan;}
            else if(State.Cooldown>0)
            {Status=std::format("{:.1f}s",State.Cooldown);Color=Amber;Ratio=State.MaxCooldown>0?1-State.Cooldown/State.MaxCooldown:0;}
            else
            {
                const bool Available=Operate&&State.bReady;
                Status=Available?"READY":!Operate?CommonBlock:M->IsFalling()?"지상 전용":
                    (V->IsQuickBoosting()||V->IsAssaultBoosting())?"부스트 중":(C->IsAttacking()||Playing)?"다른 동작 중":"사용 불가";
                if(!Available){Color=Muted;Ratio=0;}
            }
            Text(A+45*S,SY+35*S,175,Status,19,Color);Text(A+45*S,SY+64*S,175,Detail,15,Muted);
            Bar(A,SY+96*S,220,Ratio,Color);
        }
    }

    // Screen center never moves or changes color in response to damage/kill events.
    const float CX=L.CenterX,CY=L.CenterY,Radius=Style.ReticleRadius;
    for(int I=0;I<4;++I)
    {
        const float A=I*PI*.5f+.08f,B=(I+1)*PI*.5f-.08f;
        Arc(CX,CY,Radius,A,B,Style.ReticleWidth,FLinearColor(White.R,White.G,White.B,Style.ReticleOpacity));
        if(C->GetRingEmphasisRemaining()>0)Arc(CX,CY,Radius,A,B,Style.ReticleWidth+1,White);
    }
    for(int Sign:{-1,1})
    {
        Line(CX+Sign*12*S,CY,CX+Sign*20*S,CY,1.4f,White);
        Line(CX,CY+Sign*12*S,CX,CY+Sign*20*S,1.4f,White);
    }
    Rect(CX-2.5f*S,CY-2.5f*S,5,5,FLinearColor(0,0,0,.75f));
    Rect(CX-1.5f*S,CY-1.5f*S,3,3,White);
    if(C->IsCharging())
    {
        for(int I=0;I<3;++I)
        {
            const float A=.25f+I*.88f,B=A+.76f;
            Arc(CX,CY,Radius+10,A,B,3,C->GetChargeStage()>=3-I?Cyan:FLinearColor(.4f,.5f,.55f,.3f));
        }
        Text(CX-140*S,CY+(Radius+27)*S,280,std::format("{}단계 충전",C->GetChargeStage()),20,Cyan,1);
    }
    const auto Feedback=C->GetHitFeedback();
    if(C->GetHitFeedbackRemaining()>0&&Feedback>=EMechaFeedback::Hit)
    {
        const float Size=Feedback==EMechaFeedback::Kill?Style.KillSize:Feedback==EMechaFeedback::StrongHit?Style.StrongHitSize:Style.HitSize;
        const auto Color=Feedback==EMechaFeedback::Kill?Red:White;
        for(int I:{-1,1})for(int J:{-1,1})
            Line(CX+I*Style.MarkerGap*S,CY+J*Style.MarkerGap*S,CX+I*(Style.MarkerGap+Size)*S,CY+J*(Style.MarkerGap+Size)*S,Style.MarkerWidth,Color);
    }
    else if(Feedback==EMechaFeedback::Blocked)
        Text(CX-80*S,CY+(Radius+27)*S,160,"BLOCK",17,Amber,1);
    auto* Lock=M->GetMechaLockOn();FVector2 Point;
    if(Lock->GetOccludedTime()<=0&&Lock->ProjectTarget(Point))
    {
        const float TX=R.X+(Point.X*.5f+.5f)*R.W,TY=R.Y+(.5f-Point.Y*.5f)*R.H;
        for(int I:{-1,1})for(int J:{-1,1})
        {
            Line(TX+I*22*S,TY+J*22*S,TX+I*14*S,TY+J*22*S,1.5f,Cyan);
            Line(TX+I*22*S,TY+J*22*S,TX+I*22*S,TY+J*14*S,1.5f,Cyan);
        }
        Text(TX-55*S,TY-53*S,110,"LOCK",15,Cyan,1);
    }
}
