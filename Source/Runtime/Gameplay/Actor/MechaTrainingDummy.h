#pragma once
#include "GameFramework/Actor.h"
#include "MechaTrainingDummy.generated.h"
class UMechaDamageReceiverComponent;
class UTextRenderComponent;
UCLASS()
class AMechaTrainingDummy : public AActor
{
    GENERATED_BODY()
public:
    AMechaTrainingDummy();
    virtual void BeginPlay() override;
    virtual void Tick(float DT) override;
    void ResetDummy();
    bool IsDummyVisible() const;
    UMechaDamageReceiverComponent* Receiver=nullptr;
private:
    UTextRenderComponent* Label=nullptr;
    FTransform SpawnTransform;
};
