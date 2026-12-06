#pragma once
#include "UI/UserWidget.h"
#include "MechaHUDWidget.generated.h"
class UFont;
class AMechaCharacter;
struct FMechaHUDLayout
{
    float Scale=1,CenterX=0,CenterY=0,LeftX=0,BottomY=0,SkillsX=0;
    static FMechaHUDLayout FromRect(const FUIRect& R);
};
UCLASS()
class UMechaHUDWidget : public UUserWidget
{
    GENERATED_BODY()
public:
    static bool ShouldDraw(AMechaCharacter* Mecha);
    virtual void Paint(FUIDrawList& List,float Opacity) const override;
    virtual UWidget* HitTest(float X,float Y) override { return nullptr; }
protected:
    virtual void NativeConstruct() override;
    virtual void NativeTick(float DT) override;
private:
    UFont* Font=nullptr;
    float Clock=0;
};
