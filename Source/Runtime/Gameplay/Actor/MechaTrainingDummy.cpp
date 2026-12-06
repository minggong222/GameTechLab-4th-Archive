#include "EnginePCH.h"
#include "MechaTrainingDummy.h"
#include "Components/MechaDamageReceiverComponent.h"
#include "Components/StaticMeshComponent.h"
#include "Components/TextRenderComponent.h"
#include "Asset/AssetManager.h"
#include "Text/Font.h"
#include <algorithm>
AMechaTrainingDummy::AMechaTrainingDummy()
{
    PrimaryActorTick.bCanEverTick=true;
    auto* Body=CreateDefaultSubobject<UStaticMeshComponent>("DummyBody");SetRootComponent(Body);
    Body->SetStaticMesh(UAssetManager::GetAssetByPath<UStaticMesh>("Cube"));
    Body->SetCollisionEnabled(ECollisionEnabled::NoCollision);
    Receiver=CreateDefaultSubobject<UMechaDamageReceiverComponent>("MeleeReceiver");
    Label=CreateDefaultSubobject<UTextRenderComponent>("DummyLabel");Label->SetupAttachment(Body);
    Label->SetRelativeLocation(FVector(0,0,1.5f));Label->SetTextSize(.18f);
    Label->SetFont(UAssetManager::GetAssetByPath<UFont>("Engine/Fonts/Pretendard.json"));
}
void AMechaTrainingDummy::BeginPlay()
{
    Super::BeginPlay();SpawnTransform=GetActorTransform();
    // Match the scaled unit cube: the melee scene uses robot-height targets.
    Receiver->HurtHalfHeight=std::max(Receiver->HurtRadius,std::abs(SpawnTransform.Scale.Z)*.5f);
}
void AMechaTrainingDummy::ResetDummy()
{
    Receiver->Reset();GetRootComponent()->SetWorldTransform(SpawnTransform.GetLocalMatrix(),false);GetRootComponent()->SetVisibility(true,true);SetActorEnableCollision(true);
}
bool AMechaTrainingDummy::IsDummyVisible() const {return GetRootComponent()->IsVisible()&&Label->IsVisible();}
void AMechaTrainingDummy::Tick(float DT)
{
    const bool Alive=Receiver->Health>0;GetRootComponent()->SetVisibility(Alive,true);SetActorEnableCollision(Alive);
    Receiver->Flash=std::max(0.0f,Receiver->Flash-DT);
    Label->SetText(std::format("{}  HP {:.0f}/{:.0f} | HIT {} | -{:.0f} {}",GetName(),Receiver->Health,Receiver->MaxHealth,Receiver->HitCount,Receiver->LastDamage,Receiver->Health<=0?"DEAD":(Receiver->Flash>0?"HIT":"")));
}
