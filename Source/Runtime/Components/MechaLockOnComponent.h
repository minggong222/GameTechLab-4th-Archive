#pragma once
#include "ActorComponent.h"
#include "MechaLockOnComponent.generated.h"
class UMechaDamageReceiverComponent;

UCLASS()
class UMechaLockOnComponent : public UActorComponent
{
    GENERATED_BODY()
public:
    UPROPERTY(EditAnywhere)
    float AcquireDistance=25;
    UPROPERTY(EditAnywhere)
    float MaintainDistance=35;
    UPROPERTY(EditAnywhere)
    float OcclusionGrace=.7f;
    UPROPERTY(EditAnywhere)
    float CameraYawSpeed=240;
    UPROPERTY(EditAnywhere)
    float CameraPitchSpeed=120;
    UPROPERTY(EditAnywhere)
    float SwitchThreshold=28;
    void Update(float DT);
    bool Toggle();
    void Clear();
    bool SetTarget(AActor* Actor);
    bool SwitchTarget(int Direction);
    bool CycleTarget(int Steps);
    bool HandleWheelInput(float Delta);
    void ResetWheelInput() { WheelRemainder=0; }
    bool HandleLookInput(float X,float Y,float DT);
    AActor* GetTarget() const;
    UMechaDamageReceiverComponent* GetReceiver() const;
    FVector GetAimPoint() const;
    FVector AimFrom(const FVector& Origin,const FVector& Fallback) const;
    bool ProjectTarget(FVector2& NDC) const;
    bool ProjectPoint(const FVector& Point,FVector2& NDC) const { return Project(Point,NDC); }
    float GetOccludedTime() const { return OccludedTime; }
    float GetMovementYaw() const { return MovementYaw; }
    void HoldCamera(float Seconds);
private:
    bool HandleDirectionalSwitchInput(float X,float Y,float DT);
    float WheelRemainder=0;
    bool Eligible(UMechaDamageReceiverComponent* R) const;
    bool Visible(AActor* Actor,const FVector& Point) const;
    bool Project(const FVector& Point,FVector2& NDC) const;
    AActor* Target=nullptr;
    uint32 TargetUUID=0;
    float OccludedTime=0,SwitchCooldown=0,SwitchAccum=0,NeutralTime=0;
    float CameraHold=0,MovementYaw=0;
    bool bSwitchArmed=true,bWasMiddleDown=true,bInitialized=false;
};
