#pragma once
#include "CharacterMovementComponent.h"
#include "MechaMovementComponent.generated.h"

UCLASS()
class UMechaMovementComponent : public UCharacterMovementComponent
{
    GENERATED_BODY()
public:
    UMechaMovementComponent();
    virtual void TickComponent(float DeltaTime) override;
    void SetMoveIntent(const FVector& Direction);
    void SetFacingIntent(float Yaw);
    float GetPlanarSpeed() const;
    FVector GetPlanarAcceleration() const { return PlanarAcceleration; }
    float CruiseSpeed = 1200.0f; // cm/s; Velocity remains m/s.
    float FacingRate = 450.0f;
    float FacingDeadZone = 10.0f;
protected:
    virtual bool SweepGroundCapsule(const FVector& Start, const FVector& Delta, FHitResult& OutHit) const override;
    virtual bool MoveWithGeometrySweep(const FVector& Delta, const FRotator& Rotation, FHitResult& OutHit) override;
    virtual bool FindGeometryFloor(const FVector& Center, float Distance, FHitResult& OutFloor) const override;
    virtual bool TryGeometryStepUp(const FVector& Remaining, const FHitResult& OldFloor, const FRotator& Rotation) override;
private:
    // TEMP: throttle Output Log collision diagnostics per robot (seconds).
    float DiagnosticCooldown = 0.0f;
    mutable bool bStepSupport = false;
    mutable float StepTop = 0.0f;
    FVector StepDirection;
    void UpdateFacingRotation(float DeltaTime);
    FVector MoveIntent;
    FVector PlanarAcceleration;
    float FacingYaw = 0.0f;
};
