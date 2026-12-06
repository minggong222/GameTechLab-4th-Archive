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

namespace
{
    // EMechaHUDTex 순서와 같아야 한다.
    const char* const MechaHUDTexFiles[]=
    {
        "Target_Header","Target_HP_Track","Target_HP_Fill","Target_HP_Frame","Target_Sub_Track","Target_Sub_Fill","Target_Sub_Frame",
        "Mech_Status_Base","AP_Track","AP_Fill","AP_Frame","EN_Track","EN_Fill","EN_Frame",
        "Skill_Group_Backplate","Skill_Q_Shield","Skill_E_DashSlash","Skill_E_DashSlash_Disabled","Skill_RMB_Wave",
        "Skill_State_Ready","Skill_State_Cooldown","Skill_State_GroundOnly",
        "Mech_Reticle","Charge_UI_Stage01","Charge_UI_Stage02","Charge_UI_Stage03",
    };
    static_assert(sizeof(MechaHUDTexFiles)/sizeof(MechaHUDTexFiles[0])==int(EMechaHUDTex::Count));

    // 논리(1x) 크기. 에셋 README 기준.
    constexpr float Margin=48;
    constexpr float StatusW=380,StatusH=140,GaugeX=55,GaugeW=310,GaugeH=18,APY=44,ENY=110;
    constexpr float GroupW=480,GroupH=148,SlotW=160,SlotH=112,StateH=36,GroupGap=16;
    constexpr float TargetTop=74,TargetW=700,HeaderH=29,HPH=24,SubW=660,SubH=16;
    constexpr float ReticleSize=70;
    // Charge_UI_Stage0N: 460x400, 원호 중심이 (230,143)에 있다.
    constexpr float ChargeW=460,ChargeH=400,ChargePivotX=230,ChargePivotY=143;
}

FMechaHUDLayout FMechaHUDLayout::FromRect(const FUIRect& R)
{
    FMechaHUDLayout L;
    L.Scale=std::min(R.W/1920.f,R.H/1080.f);
    L.CenterX=R.X+R.W*.5f;L.CenterY=R.Y+R.H*.5f;
    L.LeftX=R.X+Margin*L.Scale;L.BottomY=R.Y+R.H-(Margin+GroupH)*L.Scale;
    L.SkillsX=R.X+R.W-(Margin+GroupW)*L.Scale;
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
    for(int I=0;I<int(EMechaHUDTex::Count);++I)
        Textures[I]=UAssetManager::Get().LoadTexture(std::format("Content/Textures/UI/MechaHUD/{}.png",MechaHUDTexFiles[I]),false);
}
void UMechaHUDWidget::NativeTick(float DT)
{
    if(!std::isfinite(DT)||DT<=0)return;
    Clock+=DT;
    auto* Game=UGameplayStatics::GetGameInstance(GetOwningWorld());
    if(!Game||Game->GetValue("BossActive",0)<1){ShownBossHealth=-1;return;}
    const float Target=std::clamp(float(Game->GetValue("BossHealth",1)),0.f,1.f);
    ShownBossHealth=ShownBossHealth<0?Target:ShownBossHealth+(Target-ShownBossHealth)*std::min(1.f,DT*8);
}
void UMechaHUDWidget::Paint(FUIDrawList& List,float Opacity) const
{
    auto* W=GetOwningWorld();auto* PC=W?W->GetPlayerController():nullptr;auto* M=PC?Cast<AMechaCharacter>(PC->GetPawn()):nullptr;
    if(!Font||!ShouldDraw(M))return;
    const auto& R=GetCachedRect();if(R.W<=0||R.H<=0)return;
    const auto L=FMechaHUDLayout::FromRect(R);const float S=L.Scale;
    auto* C=M->GetMechaCombat();auto* V=M->GetMechaMovement();auto* H=M->GetMechaHealth();auto* E=M->GetMechaEnergy();
    auto* Game=UGameplayStatics::GetGameInstance(W);
    const auto& Style=C->GetHUDSettings();
    // 에셋 팔레트: 크림 / 주황 / 회색, 상태 강조는 시안·빨강
    const FLinearColor White(.88f,.95f,1,1),Cream(.95f,.90f,.78f,1),Orange(1,.62f,.13f,1),Muted(.62f,.62f,.60f,1),
        Cyan(.32f,.90f,1,1),Amber(1,.70f,.30f,1),Red(1,.25f,.18f,1);

    auto Tex=[&](EMechaHUDTex Id){return Textures[int(Id)];};
    // 논리 좌표(Width/Height는 1x)로 이미지를 그린다. Crop: 왼쪽부터 보여줄 가로 비율.
    auto Image=[&](EMechaHUDTex Id,float X,float Y,float Width,float Height,float Crop=1,FLinearColor Tint=FLinearColor(1,1,1,1))
    {
        auto* T=Tex(Id);Crop=std::clamp(Crop,0.f,1.f);
        if(!T||Crop<=0)return;
        Tint.A*=Opacity;List.AddImageUV({X,Y,Width*S*Crop,Height*S},T,0,0,Crop,1,Tint);
    };
    auto Rect=[&](float X,float Y,float Width,float Height,FLinearColor Color)
    {Color.A*=Opacity;List.AddRect({X,Y,Width*S,Height*S},Color);};
    auto Line=[&](float X,float Y,float A,float B,float Width,FLinearColor Color)
    {
        List.AddLine({X,Y},{A,B},(Width+1.4f)*S,FLinearColor(0,0,0,.55f*Opacity));
        Color.A*=Opacity;List.AddLine({X,Y},{A,B},Width*S,Color);
    };
    auto Text=[&](float X,float Y,float Width,const FString& Value,float Size,FLinearColor Color,int Justify=0,float Height=28)
    {
        List.AddText({X+S,Y+S,Width*S,Height*S},Value,*Font,Size*S,FLinearColor(0,0,0,.85f*Opacity),Justify);
        Color.A*=Opacity;List.AddText({X,Y,Width*S,Height*S},Value,*Font,Size*S,Color,Justify);
    };
    auto Arc=[&](float X,float Y,float Radius,float Start,float End,float Width,FLinearColor Color)
    {
        List.AddArc({X,Y},Radius*S,Start,End,(Width+1.4f)*S,FLinearColor(0,0,0,.35f*Opacity));
        Color.A*=Opacity;List.AddArc({X,Y},Radius*S,Start,End,Width*S,Color);
    };
    // Track -> 잘린 Fill -> Frame 순서
    auto Gauge=[&](EMechaHUDTex Track,float X,float Y,float Width,float Height,float Ratio,FLinearColor Tint=FLinearColor(1,1,1,1))
    {
        Image(Track,X,Y,Width,Height);
        Image(EMechaHUDTex(int(Track)+1),X,Y,Width,Height,Ratio,Tint);
        Image(EMechaHUDTex(int(Track)+2),X,Y,Width,Height);
    };

    // ── 기체 상태 (좌하단): AP 10칸 / EN 연속
    {
        const float HP=H->MaxHealth>0?H->Health/H->MaxHealth:0,EN=E->GetMaximum()>0?E->GetCurrent()/E->GetMaximum():0;
        const float X=L.LeftX,Y=R.Y+R.H-(Margin+StatusH)*S;
        Image(EMechaHUDTex::StatusBase,X,Y,StatusW,StatusH);
        Gauge(EMechaHUDTex::APTrack,X+GaugeX*S,Y+APY*S,GaugeW,GaugeH,HP,HP<=.25f?FLinearColor(1,.45f,.4f,1):FLinearColor(1,1,1,1));
        Gauge(EMechaHUDTex::ENTrack,X+GaugeX*S,Y+ENY*S,GaugeW,GaugeH,EN,EN<.18f?FLinearColor(1,.75f,.45f,1):FLinearColor(1,1,1,1));
        Text(X+90*S,Y+10*S,150,std::format("{:04.0f}",H->Health),24,HP<=.25f?Red:Cream);
        Text(X+215*S,Y+12*S,150,std::format("/ {:.0f}",H->MaxHealth),16,Muted,2);
        Text(X+90*S,Y+76*S,150,std::format("{:03.0f}",E->GetCurrent()),24,EN<.18f?Amber:Cream);
        Text(X+215*S,Y+78*S,150,std::format("/ {:.0f}",E->GetMaximum()),16,Muted,2);
    }

    const bool Operate=M->CanOperate()&&!PC->UsesFreeCursorInput();
    const FString CommonBlock=M->IsMechaDestroyed()?"SYSTEM DOWN":M->IsMechaStunned()?"기절 중":"조작 불가";
    enum class EState{Ready,Cooldown,GroundOnly,Active,Blocked};
    // 상태 줄(160x36): READY / CD / 지상 전용은 에셋, 나머지는 같은 모양으로 직접 그린다.
    auto StateRow=[&](float A,float Y,EState State,const FString& Value,FLinearColor Color)
    {
        if(State==EState::Ready){Image(EMechaHUDTex::StateReady,A,Y,SlotW,StateH);return;}
        if(State==EState::GroundOnly){Image(EMechaHUDTex::StateGroundOnly,A,Y,SlotW,StateH);return;}
        if(State==EState::Cooldown)
        {
            Image(EMechaHUDTex::StateCooldown,A,Y,SlotW,StateH);
            Text(A+46*S,Y+4*S,100,Value,20,Cream,0);
            return;
        }
        Rect(A+2*S,Y+3*S,4,30,Color);
        Text(A+18*S,Y+4*S,140,Value,17,Color,0);
    };
    // 쿨다운 동안 슬롯 위를 남은 비율만큼 어둡게 덮는다.
    auto CooldownShade=[&](float A,float Y,float Remain)
    {
        Remain=std::clamp(Remain,0.f,1.f);
        if(Remain>0)Rect(A+4*S,Y+(4+(SlotH-8)*(1-Remain))*S,SlotW-8,(SlotH-8)*Remain,FLinearColor(0,0,0,.38f));
    };

    // ── Q / E / RMB 스킬 (우하단)
    const float GX=L.SkillsX,GY=L.BottomY;
    Image(EMechaHUDTex::SkillBackplate,GX,GY,GroupW,GroupH);
    for(int I=0;I<3;++I)
    {
        const float A=GX+I*SlotW*S;
        const float CD=I==0?M->GetBarrierCooldown():I==1?C->GetDashCooldown():C->GetChargeCooldown();
        const float MaxCD=I==0?M->GetBarrierInterval():I==1?C->DashCooldown:C->ChargeCooldown;
        EState State=EState::Ready;FString Value;FLinearColor Color=Cyan;
        if(I==0&&M->GetActiveBarrier())
        {
            auto* B=M->GetActiveBarrier();State=EState::Active;
            Value=std::format("전개 {:.1f}s · {:.0f}%",B->GetRemaining(),B->GetMaximum()>0?B->GetHealth()/B->GetMaximum()*100:0);
        }
        else if(I==1&&C->IsDashSkill())
        {State=EState::Active;Value=C->GetDashPhase()==1?"준비 동작":C->GetDashPhase()==2?"돌진 중":"후딜";}
        else if(I==2&&C->IsChargeSkill())
        {State=EState::Active;Value=C->IsCharging()?std::format("CHARGE {}",C->GetChargeStage()):"발사 · 후딜";}
        else if(CD>0)
        {State=EState::Cooldown;Value=std::format("{:.1f}s",CD);}
        else
        {
            const bool Available=Operate&&(I==0?M->CanDeployBarrier():I==1?C->CanStartDashSlash():C->CanStartCharge());
            if(!Available)
            {
                Color=Muted;
                if(Operate&&I==1&&!V->IsMovingOnGround())State=EState::GroundOnly;
                else
                {
                    State=EState::Blocked;
                    Value=!Operate?CommonBlock:(I!=0&&(V->IsQuickBoosting()||V->IsAssaultBoosting()||V->IsAttackGliding()))?"부스트 중":
                        C->IsAttacking()?"다른 동작 중":"사용 불가";
                }
            }
        }
        const auto Slot=I==0?EMechaHUDTex::SkillQ:I==2?EMechaHUDTex::SkillRMB:
            (State==EState::Blocked||State==EState::GroundOnly)?EMechaHUDTex::SkillEDisabled:EMechaHUDTex::SkillE;
        Image(Slot,A,GY,SlotW,SlotH,1,State==EState::Blocked&&I!=1?FLinearColor(1,1,1,.45f):FLinearColor(1,1,1,1));
        if(State==EState::Cooldown&&MaxCD>0)CooldownShade(A,GY,CD/MaxCD);
        StateRow(A,GY+SlotH*S,State,Value,Color);
    }

    // ── 1 / 2 / 3 스킬: 같은 판 모양으로 한 줄 위 (아이콘은 선으로 그린다. 쿨다운은 Lua GAS가 SetMechaSkillHUD로 채운다)
    {
        auto* Anim=M->GetMechaAnimInstance();
        const int Playing=Anim?Anim->GetPlayingSkill():0;
        const float SY=GY-(GroupH+GroupGap)*S;
        Image(EMechaHUDTex::SkillBackplate,GX,SY,GroupW,GroupH);
        for(int I=0;I<3;++I)
        {
            const float A=GX+I*SlotW*S;
            const auto& Skill=M->GetSkillHUDState(I);
            EState State=EState::Ready;FString Value;FLinearColor Color=Cyan;
            if(Playing==I+1){State=EState::Active;Value=std::format("발동 중  {:.1f}s",Anim->GetSkillRemaining());}
            else if(Skill.Cooldown>0){State=EState::Cooldown;Value=std::format("{:.1f}s",Skill.Cooldown);}
            else if(!(Operate&&Skill.bReady))
            {
                Color=Muted;
                if(Operate&&M->IsFalling())State=EState::GroundOnly;
                else
                {
                    State=EState::Blocked;
                    Value=!Operate?CommonBlock:(V->IsQuickBoosting()||V->IsAssaultBoosting())?"부스트 중":
                        (C->IsAttacking()||Playing)?"다른 동작 중":"사용 불가";
                }
            }
            const float Fade=State==EState::Blocked||State==EState::GroundOnly?.45f:1.f;
            // 키 배지 (Q/E 슬롯과 같은 자리)
            Rect(A+10*S,SY+7*S,30,22,FLinearColor(.45f,.45f,.44f,.85f*Fade));
            Rect(A+10*S,SY+7*S,30,1.2f,FLinearColor(Cream.R,Cream.G,Cream.B,.8f*Fade));
            Rect(A+10*S,SY+27.8f*S,30,1.2f,FLinearColor(Cream.R,Cream.G,Cream.B,.8f*Fade));
            Text(A+10*S,SY+4*S,30,std::format("{}",I+1),17,FLinearColor(Cream.R,Cream.G,Cream.B,Fade),1);
            const FLinearColor IconColor(Cream.R,Cream.G,Cream.B,.95f*Fade);
            const float OX=A+62*S,OY=SY+30*S;
            auto IconLine=[&](float AX,float AY,float BX,float BY){Line(OX+AX*S,OY+AY*S,OX+BX*S,OY+BY*S,2.f,IconColor);};
            if(I==0)
            {
                Arc(OX+17*S,OY+18*S,14,.5f,5.6f,2.f,IconColor);IconLine(28,7,31,15);IconLine(31,15,23,13);
                IconLine(10,26,24,10);
            }
            else if(I==1)
            {
                IconLine(17,1,17,24);IconLine(12,6,22,6);IconLine(17,24,14,19);IconLine(17,24,20,19);
                IconLine(2,30,32,30);IconLine(4,24,0,34);IconLine(30,24,34,34);IconLine(9,34,7,37);IconLine(25,34,27,37);
            }
            else
            {
                IconLine(3,6,25,28);IconLine(30,4,8,30);IconLine(2,22,34,14);
            }
            Text(A,SY+80*S,SlotW,I==0?"회전 베기":I==1?"대지 강타":"검풍 난무",19,FLinearColor(Cream.R,Cream.G,Cream.B,Fade),1);
            if(State==EState::Cooldown&&Skill.MaxCooldown>0)CooldownShade(A,SY,Skill.Cooldown/Skill.MaxCooldown);
            StateRow(A,SY+SlotH*S,State,Value,Color);
        }
    }

    // ── 타깃 (보스) 상단 중앙: HP + 아래 보조 게이지(그로기)
    if(Game&&Game->GetValue("BossActive",0)>=1&&ShownBossHealth>=0)
    {
        const float X=L.CenterX-TargetW*.5f*S,Y=R.Y+TargetTop*S;
        // 헤더 이미지의 "TARGET" 글자 부분(가운데 40~60%)은 잘라내고 보스 이름을 같은 톤으로 쓴다
        if(auto* HeaderTex=Tex(EMechaHUDTex::TargetHeader))
        {
            const FLinearColor Tint(1,1,1,Opacity);
            List.AddImageUV({X,Y,TargetW*.4f*S,HeaderH*S},HeaderTex,0,0,.4f,1,Tint);
            List.AddImageUV({X+TargetW*.6f*S,Y,TargetW*.4f*S,HeaderH*S},HeaderTex,.6f,0,1,1,Tint);
        }
        Text(X,Y+2*S,TargetW,"D A V I D",22,Cream,1);
        const bool Enraged=Game->GetValue("BossPhase",1)>=2,Stunned=Game->GetValue("BossStunned",0)>=1;
        Gauge(EMechaHUDTex::TargetHPTrack,X,Y+(HeaderH+6)*S,TargetW,HPH,ShownBossHealth,
            Enraged?FLinearColor(1,.55f,.85f,1):FLinearColor(1,1,1,1));
        const float SubY=Y+(HeaderH+6+HPH+6)*S;
        Gauge(EMechaHUDTex::TargetSubTrack,L.CenterX-SubW*.5f*S,SubY,SubW,SubH,
            std::clamp(float(Game->GetValue("BossGroggy",0)),0.f,1.f),Stunned?FLinearColor(1.6f,1.6f,1.6f,1):FLinearColor(1,1,1,1));
        FString Notice;
        auto Add=[&](const char* Part){if(!Notice.empty())Notice+="  ·  ";Notice+=Part;};
        if(Enraged)Add("ENRAGED");
        if(Stunned)Add("STUNNED");
        if(Game->GetValue("BossShield",0)>=1)Add("USE SWORD WAVES");
        if(Game->GetValue("BossCeilingWarning",0)>=1)Add("DANGER: DESCEND");
        if(!Notice.empty())Text(L.CenterX-TargetW*.5f*S,SubY+(SubH+4)*S,TargetW,Notice,16,Enraged||Stunned?Orange:Amber,1);
    }

    // ── 조준선: 화면 중앙은 피격/처치에 따라 움직이거나 색이 바뀌지 않는다.
    const float CX=L.CenterX,CY=L.CenterY,Radius=Style.ReticleRadius;
    for(int I=0;I<4;++I)
    {
        const float A=I*PI*.5f+.08f,B=(I+1)*PI*.5f-.08f;
        Arc(CX,CY,Radius,A,B,Style.ReticleWidth,FLinearColor(Cream.R,Cream.G,Cream.B,Style.ReticleOpacity));
        if(C->GetRingEmphasisRemaining()>0)Arc(CX,CY,Radius,A,B,Style.ReticleWidth+1,Cream);
    }
    Image(EMechaHUDTex::Reticle,CX-ReticleSize*.5f*S,CY-ReticleSize*.5f*S,ReticleSize,ReticleSize);
    if(C->IsCharging())
    {
        const int Stage=std::clamp(C->GetChargeStage(),1,3);
        Image(EMechaHUDTex(int(EMechaHUDTex::Charge1)+Stage-1),CX-ChargePivotX*S,CY-ChargePivotY*S,ChargeW,ChargeH);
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
    // ── 보스 데미지 숫자: 튀어나오듯 커졌다 줄고, 위로 떠오르며 사라짐
    for(const auto& P:C->GetDamagePopups())
    {
        FVector2 N;if(!M->GetMechaLockOn()->ProjectPoint(P.Position,N))continue;
        const float T=std::clamp(P.Age/UMechaCombatComponent::DamagePopupLife,0.f,1.f);
        const float Pop=T<.12f?(P.bStrong?2.f:1.75f)-(P.bStrong?1.f:.75f)*(T/.12f):1.f;
        const float Rise=58.f*(1.f-(1.f-T)*(1.f-T));
        const float Alpha=(T<.62f?1.f:1.f-(T-.62f)/.38f)*Opacity;
        const float Size=(P.bStrong?42.f:32.f)*Pop*S;
        const float PX=R.X+(N.X*.5f+.5f)*R.W+P.OffsetX*S,PY=R.Y+(.5f-N.Y*.5f)*R.H-(40.f+Rise)*S;
        const FString Value=std::format("{}",int64(std::floor(P.Damage)));
        const float BoxW=260*S,BoxH=Size*1.5f;
        FLinearColor Body=P.Age<.06f?FLinearColor(1,1,1,1):P.bStrong?Orange:Cream;Body.A=Alpha;
        for(int I:{-1,1})for(int J:{-1,1})
            List.AddText({PX-BoxW*.5f+I*2*S,PY-BoxH*.5f+J*2*S,BoxW,BoxH},Value,*Font,Size,FLinearColor(.08f,.05f,.02f,.9f*Alpha),1);
        List.AddText({PX-BoxW*.5f,PY-BoxH*.5f,BoxW,BoxH},Value,*Font,Size,Body,1);
    }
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
