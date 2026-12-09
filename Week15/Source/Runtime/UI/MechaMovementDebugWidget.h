#pragma once
#include "UI/UserWidget.h"
#include "MechaMovementDebugWidget.generated.h"
class AMechaCharacter;
class UButton;
class UFont;
UCLASS()
class UMechaMovementDebugWidget : public UUserWidget
{
    GENERATED_BODY()
public:
    void SetPanelVisible(bool V) { bPanelVisible=V; }
    bool IsPanelVisible() const { return bPanelVisible; }
    void SetControlsOpen(bool V) { bControlsOpen=V; }
    virtual void Paint(FUIDrawList& List,float Opacity) const override;
    virtual void DrawWorldDebug(FLineBatcher& Batch) const override;
    virtual UWidget* HitTest(float X,float Y) override;
    int GetDrawVertexCount() const;
    bool ActivateControl(int Index);
    void HandleKeyboardInput();
protected:
    virtual void NativeConstruct() override;
    virtual void NativeTick(float DT) override;
private:
    AMechaCharacter* Robot() const;
    void AddWrapped(const FString& Text);
    bool IsControlOnPage(int Index) const;
    void SwitchPage();
    int SelectedControl=0;
    UFont* Font=nullptr;
    bool bCombat=false;
    bool bPanelVisible=false,bControlsOpen=false,bDetailed=false; // F3 opens diagnostics over the combat HUD.
    bool bCapsule=false,bDirections=false,bContact=false;
    float EnergyFraction=1;
    bool bWarning=false,bInfinite=false,bGround=true;
    TArray<FString> Rows;
    TArray<UButton*> Buttons;
};
