#pragma once
#include "CharacterMovementComponent.h"
#include "Collision/CollisionQueryParams.h"
#include "Math/Box.h"
#include <optional>
#include "MechaMovementComponent.generated.h"

class UMechaEnergyComponent;

UCLASS()
class UMechaMovementComponent : public UCharacterMovementComponent
{
    GENERATED_BODY()
public:
    UMechaMovementComponent();
    virtual void BeginPlay() override;
    virtual void TickComponent(float DeltaTime) override;
    std::optional<float> GetArenaCeilingHeight(const FVector& Position) const;
    // 보스 아레나 안쪽(벽 안쪽 면) 박스. Position이 박스 XY 안에 있을 때만 돌려준다. 카메라를 벽 밖으로 못 나가게 할 때 쓴다.
    std::optional<FBox> GetArenaCameraBounds(const FVector& Position) const;
    void SetMoveIntent(const FVector& Direction);
    bool MoveDash(const FVector& Direction,float Distance,float DT);
    void SetFacingIntent(float Yaw);
    bool TryJump();
    void SetAscendHeld(bool Value) { bAscendHeld=Value; if(!Value)bRiseExhausted=false; }
    bool TryAssaultBoost();
    bool ConfigureAssaultFlight(bool Enabled, float Clearance, float VerticalSpeed, float VerticalAcceleration);
    void SetAssaultDescentHeld(bool Held) { bAssaultDescentHeld = Held; }
    void StopAssaultBoost(const FString& Reason);
    void InterruptBoostsForEmp();
    void BeginAttackGlide();
    bool IsAttackGliding() const { return bAttackGliding; }
    FVector GetAttackGlideDirection() const { return AttackGlideDirection; }
    float GetAttackGlideElapsed() const { return AttackGlideElapsed; }
    float GetAttackGlideEntrySpeed() const { return AttackGlideEntrySpeed; }
    UPROPERTY(EditAnywhere)
    float AttackGlideDuration=.7f;
    bool IsAssaultBoosting() const { return bAssaultBoosting; }
    bool IsAscending() const { return bAscending; }
    bool IsBraking() const { return bBraking; }
    float GetAssaultSpeed() const { return AssaultSpeed; }
    FVector GetDriveDirection() const { return bAssaultBoosting ? AssaultDirection : (bQuickBoosting ? QuickBoostDirection : MoveIntent); }
    FVector GetMoveIntent() const { return MoveIntent; }
    FString GetDriveLabel() const;
    const FString& GetLastMessage() const { return LastMessage; }
    bool IsMessageError() const { return bMessageError && MessageTime>0; }
    const TArray<FString>& GetHistory() const { return History; }
    void ClearHistory() { History.Reset(); LastMessage="없음"; MessageTime=0; }
    bool ApplyFlightTuning(float Jump,float Thrust,float MaxRise,float Air,float Assault,float Accel,float Turn,float Brake);
    float GetFloorAngle() const { return DebugFloorAngle; }
    bool HasDebugFloor() const { return bDebugFloor; }
    FVector LastContactNormal, LastContactPoint;
    float ContactTime=0;
    int RecoveryCount=0;
    bool TryQuickBoost(const FVector& Direction);
    bool ApplyQuickBoostTuning(float Multiplier, float Duration, float Cooldown);
    bool IsQuickBoosting() const { return bQuickBoosting; }
    float GetQuickBoostCooldown() const { return QuickBoostCooldown; }
    float GetQuickBoostPeakSpeed() const { return CruiseSpeed*CmToWorld*QuickBoostMultiplier; }
    float GetQuickBoostRemaining() const { return bQuickBoosting?std::max(0.0f,QuickBoostDuration-QuickBoostElapsed):0.0f; }
    float GetQuickBoostDuration() const { return QuickBoostDuration; }
    FVector GetQuickBoostDirection() const { return QuickBoostDirection; }
    virtual void StopMovementImmediately() override;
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
    std::optional<FBox> ArenaCeilingBounds;
    std::optional<FBox> ArenaCameraBounds;
    void EnforceArenaCeiling();
    UMechaEnergyComponent* Energy() const;
    bool bDashMoving=false;
    FCollisionQueryParams DashQuery;
    void UpdateFlight(float DT);
    void ApplyRiseThrust(float DT);
    void UpdateAttackGlide(float DT);
    bool bAttackGliding=false;
    float AttackGlideElapsed=0,AttackGlideEntrySpeed=0;
    FVector AttackGlideDirection;
    void UpdateAssault(float DT);
    void UpdateBraking(float DT);
    bool Reject(const FString& Reason);
    void Record(const FString& Message,bool Error=false);
    bool bRiseExhausted=false;
    bool bAscendHeld=false,bAscending=false,bAssaultBoosting=false,bBraking=false,bAssaultBlocked=false;
    float RiseAcceleration=22,MaxRiseSpeed=10,AssaultSpeed=36,AssaultAcceleration=90,AssaultTurnRate=90,BrakeAcceleration=80;
    bool bIndependentAssaultFlight = false;
    bool bAssaultDescentHeld = false;
    float AssaultGroundClearance = 0.8f;
    float AssaultVerticalSpeed = 5.0f;
    float AssaultVerticalAcceleration = 16.0f;
    float AssaultCurrentSpeed=0;
    FVector AssaultDirection;
    FString LastMessage="없음", PreviousDriveLabel="일반 이동";
    float MessageTime=0;
    bool bMessageError=false,bDebugFloor=false;
    float DebugFloorAngle=0;
    TArray<FString> History;

    void UpdateQuickBoost(float DeltaTime);
    void FinishQuickBoost();
    bool bQuickBoosting = false;
    float QuickBoostMultiplier = 2.5f;
    float QuickBoostDuration = 0.3f;
    float QuickBoostInterval = 0.5f;
    float QuickBoostElapsed = 0.0f;
    float QuickBoostCooldown = 0.0f;
    float QuickBoostStartSpeed = 0.0f;
    FVector QuickBoostDirection;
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
