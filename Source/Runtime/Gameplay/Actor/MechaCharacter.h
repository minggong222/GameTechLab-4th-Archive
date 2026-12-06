#pragma once
#include "GameFramework/Character.h"
#include "MechaCharacter.generated.h"
class UMechaSpringArmComponent;
class UCameraComponent;
class UScriptComponent;
class UAudioComponent;
class UParticleSystemComponent;
class UMechaMovementComponent;
class UMechaAnimInstance;
class UMechaEnergyComponent;
class UMechaCombatComponent;
class UMechaMovementDebugWidget;
class UMechaHUDWidget;
class UMechaHealthComponent;
class AMechaBarrier;

UCLASS()
class AMechaCharacter : public ACharacter
{
    GENERATED_BODY()
public:
    AMechaCharacter();
    UMechaHealthComponent* GetMechaHealth() const { return HealthComponent; }
    bool IsMechaDestroyed() const;
    bool TryDeployBarrier();
    bool IsBarrierKeyDown() const;
    AMechaBarrier* GetActiveBarrier() const;
    float GetBarrierCooldown() const { return BarrierCooldown; }
    bool ApplyDefenseTuning(float HP,float ShieldHP,float Radius,float Duration,float Cooldown);
    void NotifyBarrierEnded(AMechaBarrier* Barrier);
    void HandleMechaDestroyed();
    virtual void BeginPlay() override;
    virtual void Tick(float DeltaTime) override;
    virtual bool UsesScriptMovementInput() const override { return true; }
    virtual void AddControllerYawInput(float Value) override {}
    virtual void AddControllerPitchInput(float Value) override {}
    virtual void Attack() override;
    UMechaCombatComponent* GetMechaCombat() const { return CombatComponent; }
    virtual void Jump() override;
    // Space release is handled by Lua thrust input; preserve vertical momentum.
    virtual void StopJumping() override {}
    virtual void EndPlay() override;
    bool TryMechaJump();
    bool TryMechaAssault();
    void StopMechaAssault(const FString& Reason);
    void SetMechaAscendHeld(bool Value);
    FVector ReadMechaActionInput() const;
    UMechaEnergyComponent* GetMechaEnergy() const { return EnergyComponent; }
    UMechaMovementDebugWidget* GetMovementDebugWidget() const { return DebugWidget; }
    bool IsDebugControlsOpen() const { return bDebugControlsOpen; }
    void SetDebugControlsOpen(bool Open);
    void DebugResetMovement();
    virtual void Landed(const FHitResult& Hit) override;
    void UpdateMoveIntent(float DeltaTime);
    FVector ReadMechaInput();
    bool IsQuickBoostKeyDown() const;
    bool RequestQuickBoost(const FVector& Direction);
    void SetMechaIntent(const FVector& Move, float Yaw);
    bool ApplyMovementTuning(float Speed, float Acceleration, float Braking, float TurnRate);
    bool ApplyCameraTuning(float Distance, float Height, float FOV);
    UMechaMovementComponent* GetMechaMovement() const;
    UMechaSpringArmComponent* GetMechaCameraArm() const { return SpringArmComponent; }
    bool ApplyCameraResponseTuning(float Slow, float Fast, float Forward, float Side, float Back, float Vertical, float Blend);
    void NotifyCameraBoost(float Duration);
    void ResetMechaCamera();
    UMechaAnimInstance* GetMechaAnimInstance() const;
private:
    UMechaHealthComponent* HealthComponent=nullptr;
    UMechaHUDWidget* HUDWidget=nullptr;
    AMechaBarrier* ActiveBarrier=nullptr;
    float BarrierCooldown=0,BarrierMaxHealth=600,BarrierRadius=6,BarrierDuration=8,BarrierInterval=12;
    UMechaCombatComponent* CombatComponent=nullptr;
    bool bChargeInputNeedsRelease=true,bChargeF6=false,bChargeF7=false,bChargeF8=false;
    bool bHadCombatFocus=false,bAttackInputNeedsRelease=true;
    bool CanOperate() const;
    void UpdateDebugKeys();
    UMechaEnergyComponent* EnergyComponent=nullptr;
    UMechaMovementDebugWidget* DebugWidget=nullptr;
    FVector DebugStartLocation;
    FRotator DebugStartRotation;
    bool bDebugControlsOpen=false,bWasF2=false,bWasF3=false;
    bool bOldFreeLook=false,bOldCursorLocked=true;

    void EnsureVisualAssets();
    void UpdateMovementPresentation(float DeltaTime);
    UMechaSpringArmComponent* SpringArmComponent = nullptr;
    UCameraComponent* CameraComponent = nullptr;
    UScriptComponent* ControllerScript = nullptr;
    UScriptComponent* GASScript = nullptr;
    UScriptComponent* HUDScript = nullptr;
    UAudioComponent* ThrusterAudio = nullptr;
    UAudioComponent* QuickBoostAudio = nullptr;
    UAudioComponent* LandingAudio = nullptr;
    UParticleSystemComponent* Thruster = nullptr;
    float LandingTime = 0.0f;
    FVector MeshRestLocation;
    FRotator MeshTilt;
};
