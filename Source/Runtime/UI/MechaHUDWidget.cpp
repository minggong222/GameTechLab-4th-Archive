#include "EnginePCH.h"
#include "MechaHUDWidget.h"
#include "Components/MechaCombatComponent.h"
#include "Gameplay/Actor/MechaCharacter.h"
#include "Gameplay/Actor/MechaBarrier.h"
#include "Components/MechaHealthComponent.h"
#include "Components/MechaEnergyComponent.h"
#include "Engine/World.h"
#include "GameFramework/PlayerController.h"
#include "Asset/AssetManager.h"
#include "Text/Font.h"
#include <algorithm>
#include <cmath>
void UMechaHUDWidget::NativeConstruct()
{
    Font=UAssetManager::GetAssetByPath<UFont>("Engine/Fonts/Pretendard.json");Visibility=int32(EUIVisibility::HitTestInvisible);
}
void UMechaHUDWidget::NativeTick(float DT) { if(std::isfinite(DT)&&DT>0)Clock+=DT; }
void UMechaHUDWidget::Paint(FUIDrawList& List,float Opacity) const
{
    auto* W=GetOwningWorld();auto* PC=W?W->GetPlayerController():nullptr;auto* M=PC?Cast<AMechaCharacter>(PC->GetPawn()):nullptr;
    if(!M||!Font)return;
    const auto& R=GetCachedRect();const float S=GetCachedScale();if(S<=0||R.W<=0||R.H<=0)return;
    const float X=R.X+56*S,Y=R.Y+R.H-192*S;
    auto* H=M->GetMechaHealth();auto* E=M->GetMechaEnergy();
    const float HP=std::clamp(H->Health/H->MaxHealth,0.0f,1.0f),EN=std::clamp(E->GetCurrent()/E->GetMaximum(),0.0f,1.0f);
    auto Rect=[&](float A,float B,float Width,float Height,FLinearColor C){C.A*=Opacity;List.AddRect({X+A*S,Y+B*S,Width*S,Height*S},C);};
    auto Text=[&](float A,float B,float Width,float Height,const FString& Value,float Size,FLinearColor C){C.A*=Opacity;List.AddText({X+A*S,Y+B*S,Width*S,Height*S},Value,*Font,Size*S,C,0);};
    const FLinearColor White(.88f,.95f,1,1),Muted(.55f,.68f,.75f,1),Red(1,.3f,.22f,.65f+.35f*std::abs(std::sin(Clock*5)));
    const auto HPColor=HP<=.25f?Red:White;
    Rect(-14,-8,354,142,FLinearColor(.015f,.025f,.035f,.6f));Rect(-14,-8,3,142,HPColor);
    Text(0,0,42,36,"AP",22,Muted);Text(48,-5,200,46,std::format("{:04.0f}",H->Health),40,HPColor);
    Text(232,8,94,28,std::format("/ {:.0f}",H->MaxHealth),17,Muted);
    Rect(0,47,320,9,FLinearColor(.2f,.27f,.3f,.7f));Rect(0,47,320*HP,9,HPColor);
    Text(0,65,34,24,"EN",17,Muted);
    const auto ENColor=EN<.18f?FLinearColor(1,.55f,.2f,.5f+.5f*std::abs(std::sin(Clock*8))):FLinearColor(.65f,.85f,.94f,1);
    Rect(40,74,280,5,FLinearColor(.2f,.27f,.3f,.7f));Rect(40,74,280*EN,5,ENColor);
    const auto* C=M->GetMechaCombat();
    const FVector RGB=C->GetChargeColor();
    const FLinearColor ChargeColor(RGB.X,RGB.Y,RGB.Z,1);
    Text(0,-66,330,25,C->IsCharging()?std::format("검기 {}단계  |  우클릭을 놓아 발사",C->GetChargeStage()):C->GetChargeCooldown()>0?std::format("검기 재사용  {:.1f}s",C->GetChargeCooldown()):"검기 준비  |  우클릭 유지",17,ChargeColor);
    Rect(0,-33,320,8,FLinearColor(.15f,.2f,.3f,.8f));
    Rect(0,-33,320*(C->IsCharging()?C->GetChargeProgress():0),8,ChargeColor);
    const float Mark=std::clamp(C->ChargeStage2Time/std::max(.001f,C->ChargeStage3Time),0.f,1.f);
    Rect(320*Mark,-36,2,14,White);
    FString Status=H->IsDestroyed()?"SYSTEM DOWN":M->GetBarrierCooldown()>0?std::format("BARRIER  {:.1f}s",M->GetBarrierCooldown()):"BARRIER  READY";
    if(auto* B=M->GetActiveBarrier())Status=std::format("BARRIER  ACTIVE  {:.1f}s",B->GetRemaining());
    Text(0,101,30,24,"Q",18,White);Text(40,101,280,24,Status,17,H->IsDestroyed()?Red:Muted);
}
