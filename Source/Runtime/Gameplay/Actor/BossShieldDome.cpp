#include "EnginePCH.h"
#include "BossShieldDome.h"
#include "MechaBarrier.h"
#include "Components/StaticMeshComponent.h"
#include "Components/TextRenderComponent.h"
#include "Components/ScriptComponent.h"
#include "Asset/AssetManager.h"
#include "Render/Material.h"
#include "Render/MaterialInstance.h"
#include "Text/Font.h"
#include <algorithm>
#include <cmath>
ABossShieldDome::ABossShieldDome()
{
    PrimaryActorTick.bCanEverTick=true;
    Dome=CreateDefaultSubobject<UStaticMeshComponent>("BossShieldDome");
    Dome->SetupAttachment(GetRootComponent());
    Dome->SetCollisionEnabled(ECollisionEnabled::NoCollision);
    Dome->SetStaticMesh(BarrierVisual::BarrierMesh());
    Material=UMaterial::CreateDynamicInstance(BarrierVisual::BarrierMaterial());
    Dome->SetMaterial(0,Material);
    Label=CreateDefaultSubobject<UTextRenderComponent>("BossShieldReadout");
    Label->SetupAttachment(GetRootComponent());
    Label->SetFont(UAssetManager::GetAssetByPath<UFont>("Engine/Fonts/Pretendard.json"));
    Label->SetTextSize(.48f);
    SetActorEnableCollision(false);
    auto* Script=CreateDefaultSubobject<UScriptComponent>("BossShieldGAS");
    Script->SetScriptPath("Content/Scripts/Enemy/BossShield.lua");
    UpdateShield(6,1,0,false);
}
void ABossShieldDome::UpdateShield(float Radius,float Fraction,float Seconds,bool bHit)
{
    if(!std::isfinite(Radius)||!std::isfinite(Fraction)||!std::isfinite(Seconds))return;
    Radius=std::clamp(Radius,.1f,100.0f);HealthFraction=std::clamp(Fraction,0.0f,1.0f);
    Dome->SetRelativeScale3D(FVector(Radius,Radius,Radius));
    Label->SetRelativeLocation(FVector(0,0,Radius+.7f));
    Label->SetText(std::format("SWORD WAVE  {:.0f}%   {:.1f}s",HealthFraction*100,std::max(0.0f,Seconds)));
    if(bHit)Flash=.18f;
}
void ABossShieldDome::Tick(float DT)
{
    Super::Tick(DT);
    if(!std::isfinite(DT)||DT<=0)return;
    Flash=std::max(0.0f,Flash-DT);
    const FVector4 Color=Flash>0?FVector4(1,.95f,.7f,.5f):
        (HealthFraction>.66f?FVector4(.2f,.7f,1,.17f):
         HealthFraction>.33f?FVector4(.65f,.3f,1,.22f):FVector4(1,.15f,.1f,.27f));
    if(Material)Material->SetVectorParameterValue("BarrierColor",bCeiling?FVector4(.25f,.5f,1,.1f):Color);
}
void ABossShieldDome::ConfigureCeiling(float Radius)
{
    if(!std::isfinite(Radius)||Radius<=0)return;
    bCeiling=true;
    Dome->SetRelativeScale3D(FVector(Radius,Radius,.04f));
    Label->SetRelativeLocation(FVector(0,0,.5f));
    Label->SetText("CEILING ELECTRIC FIELD - DESCEND");
}
