#pragma once
#include "GameFramework/Character.h"
#include "MechaCharacter.generated.h"
class UMechaSpringArmComponent;
class UMechaLockOnComponent;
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
class FMechaBoostEffects;
struct FMechaBoostAudioState;

UCLASS()
class AMechaCharacter : public ACharacter
{
    GENERATED_BODY()
public:
    AMechaCharacter();
    ~AMechaCharacter() override;
    int32 GetBoostFXMode() const;
    int32 GetBoostFXLiveParticles() const;
    int32 GetBoostFXEmittingNozzles() const;
    int32 GetBoostFXQuickStarts() const;
    int32 GetBoostFXAssaultStarts() const;
    bool IsBoostFXReady() const;
    FMechaBoostAudioState GetBoostAudioState() const;
    // Presentation only: scripted descent does not grant control or start movement abilities.
    void SetDropBoostPresentation(bool Enabled, const FVector& Direction);
    bool IsDropBoostPresentationActive() const;
    const FVector& GetDropBoostDirection() const { return DropBoostDirection; }
    UMechaHealthComponent* GetMechaHealth() const { return HealthComponent; }
    bool IsMechaDestroyed() const;
    // 기절 (보스 강공격, MechaGAS.lua가 State.Stunned에 맞춰 부른다): Seconds초 동안 이동·공격·부스트·배리어 입력을 막고
    // 기절 애니메이션을 튼다. 이미 기절 중이면 더 긴 쪽으로 늘린다. 0 이하면 바로 풀고 털고 일어나는 마무리만 남긴다
    void SetMechaStunned(float Seconds);
    bool IsMechaStunned() const { return StunTime > 0.0f; }
    float GetMechaStunRemaining() const { return StunTime; }
    bool TryDeployBarrier();
    bool CanDeployBarrier() const;
    bool CanOperate() const;
    float GetBarrierInterval() const { return BarrierInterval; }
    UMechaHUDWidget* GetMechaHUD() const { return HUDWidget; }
    bool IsBarrierKeyDown() const;
    AMechaBarrier* GetActiveBarrier() const;
    float GetBarrierCooldown() const { return BarrierCooldown; }
    // 1·2·3번 키 스킬 HUD 상태. 스킬은 Lua GAS(Mecha/MechaGAS.lua)에 있어서 거기서 매 Tick 채워 준다
    struct FSkillHUDState { float Cooldown = 0.0f, MaxCooldown = 0.0f; bool bReady = false; };
    void SetSkillHUDState(int Index, float Cooldown, float MaxCooldown, bool bReady)
    { if (Index >= 0 && Index < 3) SkillHUD[Index] = { std::max(Cooldown, 0.0f), std::max(MaxCooldown, 0.0f), bReady }; }
    const FSkillHUDState& GetSkillHUDState(int Index) const { return SkillHUD[std::clamp(Index, 0, 2)]; }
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
    UMechaLockOnComponent* GetMechaLockOn() const { return LockOnComponent; }
    UCameraComponent* GetMechaCamera() const { return CameraComponent; }
    bool TryMechaDashSlash();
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
    bool ApplyBoostViewTuning(float QuickFOV, float LaunchFOV, float CruiseFOV,
        float QuickBlur, float LaunchBlur, float CruiseBlur, float AttackTime, float ReleaseTime, float SettleTime);
    UMechaMovementComponent* GetMechaMovement() const;
    UMechaSpringArmComponent* GetMechaCameraArm() const { return SpringArmComponent; }
    bool ApplyCameraResponseTuning(float Slow, float Fast, float Forward, float Side, float Back, float Vertical, float Blend);
    void NotifyCameraBoost(float Duration);
    void ResetMechaCamera();
    UMechaAnimInstance* GetMechaAnimInstance() const;
private:
    FSkillHUDState SkillHUD[3];
    UMechaHealthComponent* HealthComponent=nullptr;
    UMechaHUDWidget* HUDWidget=nullptr;
    AMechaBarrier* ActiveBarrier=nullptr;
    float StunTime=0;
    float BarrierCooldown=0,BarrierMaxHealth=600,BarrierRadius=6,BarrierDuration=8,BarrierInterval=12;
    UMechaCombatComponent* CombatComponent=nullptr;
    UMechaLockOnComponent* LockOnComponent=nullptr;
    bool bDashInputNeedsRelease=true;
    bool bChargeInputNeedsRelease=true,bChargeF6=false,bChargeF7=false,bChargeF8=false;
    bool bHadCombatFocus=false,bAttackInputNeedsRelease=true;
    void UpdateDebugKeys();
    UMechaEnergyComponent* EnergyComponent=nullptr;
    UMechaMovementDebugWidget* DebugWidget=nullptr;
    FVector DebugStartLocation;
    FRotator DebugStartRotation;
    bool bDebugControlsOpen=false,bWasF2=false,bWasF3=false;
    bool bOldFreeLook=false,bOldCursorLocked=true;

    void EnsureVisualAssets();
    void UpdateMovementPresentation(float DeltaTime);
    void UpdateBoostView(float DeltaTime, bool bControlled);
    UMechaSpringArmComponent* SpringArmComponent = nullptr;
    UCameraComponent* CameraComponent = nullptr;
    float BaseCameraFOV = 75.0f;
    float BoostFOVOffset = 0.0f;
    float AssaultViewTime = 0.0f;
    FVector BoostBlur = FVector::ZeroVector;
    float QuickBoostFOV = 9.0f;
    float AssaultLaunchFOV = 11.0f;
    float AssaultCruiseFOV = 6.0f;
    float QuickBoostBlur = 0.055f;
    float AssaultLaunchBlur = 0.045f;
    float AssaultCruiseBlur = 0.016f;
    float BoostViewAttack = 0.08f;
    float BoostViewRelease = 0.25f;
    float AssaultViewSettle = 0.32f;
    UScriptComponent* ControllerScript = nullptr;
    UScriptComponent* GASScript = nullptr;
    UScriptComponent* HUDScript = nullptr;
    UAudioComponent* ThrusterAudio = nullptr;
    UAudioComponent* QuickBoostAudio = nullptr;
    UAudioComponent* LandingAudio = nullptr;
    FMechaBoostEffects* BoostEffects = nullptr;
    bool bDropBoostPresentation = false;
    FVector DropBoostDirection = FVector(0,0,-1);
    float LandingTime = 0.0f;
    FVector MeshRestLocation;
    FRotator MeshTilt;
};
