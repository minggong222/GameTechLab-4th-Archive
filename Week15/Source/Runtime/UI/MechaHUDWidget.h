#pragma once
#include "UI/UserWidget.h"
#include "MechaHUDWidget.generated.h"
class UFont;
class UTexture2D;
class AMechaCharacter;
struct FMechaHUDLayout
{
    float Scale=1,CenterX=0,CenterY=0,LeftX=0,BottomY=0,SkillsX=0;
    static FMechaHUDLayout FromRect(const FUIRect& R);
};
// Content/Textures/UI/MechaHUD 의 PNG (2x 해상도, 좌표는 1x 논리 단위로 쓴다)
enum class EMechaHUDTex : int
{
    TargetHeader,TargetHPTrack,TargetHPFill,TargetHPFrame,TargetSubTrack,TargetSubFill,TargetSubFrame,
    StatusBase,APTrack,APFill,APFrame,ENTrack,ENFill,ENFrame,
    SkillBackplate,SkillQ,SkillE,SkillEDisabled,SkillRMB,StateReady,StateCooldown,StateGroundOnly,
    Reticle,Charge1,Charge2,Charge3,
    Count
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
    UTexture2D* Textures[int(EMechaHUDTex::Count)]={};
    float Clock=0;
    float ShownBossHealth=-1;
};
