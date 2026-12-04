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

UCLASS()
class AMechaCharacter : public ACharacter
{
    GENERATED_BODY()
public:
    AMechaCharacter();
    virtual void BeginPlay() override;
    virtual void Tick(float DeltaTime) override;
    virtual bool UsesScriptMovementInput() const override { return true; }
    virtual void AddControllerYawInput(float Value) override {}
    virtual void AddControllerPitchInput(float Value) override {}
    virtual void Jump() override {} // Ground movement scope.
    virtual void Landed(const FHitResult& Hit) override;
    void UpdateMoveIntent(float DeltaTime);
    FVector ReadMechaInput();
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
    void EnsureVisualAssets();
    void UpdateMovementPresentation(float DeltaTime);
    UMechaSpringArmComponent* SpringArmComponent = nullptr;
    UCameraComponent* CameraComponent = nullptr;
    UScriptComponent* ControllerScript = nullptr;
    UAudioComponent* ThrusterAudio = nullptr;
    UAudioComponent* LandingAudio = nullptr;
    UParticleSystemComponent* Thruster = nullptr;
    float LandingTime = 0.0f;
    FVector MeshRestLocation;
    FRotator MeshTilt;
};
