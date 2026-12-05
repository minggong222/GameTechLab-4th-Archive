#pragma once
#include "UI/UserWidget.h"
#include "MechaHUDWidget.generated.h"
class UFont;
UCLASS()
class UMechaHUDWidget : public UUserWidget
{
    GENERATED_BODY()
public:
    virtual void Paint(FUIDrawList& List,float Opacity) const override;
    virtual UWidget* HitTest(float X,float Y) override { return nullptr; }
protected:
    virtual void NativeConstruct() override;
    virtual void NativeTick(float DT) override;
private:
    UFont* Font=nullptr;
    float Clock=0;
};
