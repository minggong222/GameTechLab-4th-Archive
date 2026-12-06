#include "EnginePCH.h"
#include "MechaCharacter.h"
#include "MechaBarrier.h"
#include "GundamCharacter.h"
#include "Components/MechaHealthComponent.h"
#include "UI/MechaHUDWidget.h"
#include "Components/MechaCombatComponent.h"
#include "Components/MechaLockOnComponent.h"
#include "Components/MechaEnergyComponent.h"
#include "UI/MechaMovementDebugWidget.h"
#include "Gameplay/Animation/MechaAnimInstance.h"
#include "Components/MechaMovementComponent.h"
#include "Components/CapsuleComponent.h"
#include "Components/SkeletalMeshComponent.h"
#include "Components/ScriptComponent.h"
#include "Components/MechaSpringArmComponent.h"
#include "GameFramework/PlayerController.h"
#include "GameFramework/GameMode.h"
#include "Engine/World.h"
#include "Camera/CameraComponent.h"
#include "Asset/AssetManager.h"
#include "Core/Misc/Paths.h"
#include "Render/SkeletalMesh.h"
#include "Components/AudioComponent.h"
#include "Components/ParticleSystemComponent.h"
#include "Render/RenderResourceManager.h"
#include "Render/Texture2D.h"
#include "Render/Material.h"
#include <algorithm>
#include <cmath>

AMechaCharacter::AMechaCharacter()
{
    PrimaryActorTick.bCanEverTick = true;
    PrimaryActorTick.TickGroup = ETickingGroup::PostPhysics;
    bUseControllerRotationYaw = false;
    // Replace the base movement rather than ticking two movement components.
    DestroyComponent(CharacterMovementComponent);
    CharacterMovementComponent = CreateDefaultSubobject<UMechaMovementComponent>("MechaMovementComponent");
    CombatComponent=CreateDefaultSubobject<UMechaCombatComponent>("MechaCombat");
    LockOnComponent=CreateDefaultSubobject<UMechaLockOnComponent>("MechaLockOn");
    HealthComponent=CreateDefaultSubobject<UMechaHealthComponent>("MechaHealth");
    EnergyComponent=CreateDefaultSubobject<UMechaEnergyComponent>("MechaEnergyComponent");
    CapsuleComponent->CapsuleHalfHeight = 2.0f;
    CapsuleComponent->CapsuleRadius = 0.85f;
    SpringArmComponent = CreateDefaultSubobject<UMechaSpringArmComponent>("SpringArmComponent");
    SpringArmComponent->SetupAttachment(CapsuleComponent);
    SpringArmComponent->bUsePawnControlRotation = true;
    SpringArmComponent->TargetArmLength = 3.8f;
    SpringArmComponent->TargetOffset = FVector(0.0f, 0.0f, 2.5f);
    SpringArmComponent->bEnableCameraLag = true;
    SpringArmComponent->CameraLagSpeed = 12.0f;
    SpringArmComponent->CameraLagMaxDistance = 1.0f;
    SpringArmComponent->bEnableCameraRotationLag = false;
    SpringArmComponent->bDoCollisionTest = true;
    SpringArmComponent->ProbeSize = 0.25f;
    CameraComponent = CreateDefaultSubobject<UCameraComponent>("CameraComponent");
    CameraComponent->SetupAttachment(SpringArmComponent);
    CameraComponent->SetExternalInputManaged(true);
    CameraComponent->SetFieldOfView(BaseCameraFOV);
    ControllerScript = CreateDefaultSubobject<UScriptComponent>("MechaControllerScript");
    // Movement ticks this script explicitly before consuming its command.
    ControllerScript->PrimaryComponentTick.bCanEverTick = false;
    ControllerScript->SetScriptPath("Content/Scripts/MechaController.lua");
    // 전투는 Lua GAS가 센다: ASC(체력·피격·공격/스킬 어빌리티)와 보스·점령 HUD를 메카마다 붙인다.
    GASScript = CreateDefaultSubobject<UScriptComponent>("MechaGASScript");
    GASScript->SetScriptPath("Content/Scripts/Mecha/MechaGAS.lua");
    HUDScript = CreateDefaultSubobject<UScriptComponent>("MechaHUDScript");
    HUDScript->SetScriptPath("Content/Scripts/Player/PlayerHUD.lua");
    ThrusterAudio = CreateDefaultSubobject<UAudioComponent>("ThrusterAudio");
    ThrusterAudio->SetupAttachment(CapsuleComponent);
    ThrusterAudio->SoundPath = "Audio/MechaThruster.wav";
    ThrusterAudio->bLooping = true;
    ThrusterAudio->VolumeMultiplier = 0.0f;
    LandingAudio = CreateDefaultSubobject<UAudioComponent>("LandingAudio");
    LandingAudio->SetupAttachment(CapsuleComponent);
    LandingAudio->SoundPath = "Audio/MechaLanding.wav";
    LandingAudio->VolumeMultiplier = 0.4f;
    QuickBoostAudio = CreateDefaultSubobject<UAudioComponent>("QuickBoostAudio");
    QuickBoostAudio->SetupAttachment(CapsuleComponent);
    QuickBoostAudio->SoundPath = "Audio/MechaQuickBoost.wav";
    QuickBoostAudio->VolumeMultiplier = 0.4f;
    Thruster = CreateDefaultSubobject<UParticleSystemComponent>("MechaThruster");
    Thruster->SetupAttachment(CapsuleComponent);
    Thruster->SetRelativeLocation(FVector(-0.55f, 0.0f, 0.4f));
    Thruster->SetRelativeScale3D(FVector(2.0f, 2.0f, 2.0f));
    Thruster->SetAutoActivate(false);
    EnsureVisualAssets();
}
UMechaMovementComponent* AMechaCharacter::GetMechaMovement() const
{
    return Cast<UMechaMovementComponent>(CharacterMovementComponent);
}
void AMechaCharacter::EnsureVisualAssets()
{
    if (!FPaths::HasProject() || SkeletalMeshComponent->GetSkeletalMesh()) return;
    auto* Mesh = UAssetManager::GetAssetByPath<USkeletalMesh>("FBX/RadiantGleam_Fixed/RadiantGleam_Fixed.fbx.bin");
    if (!Mesh) { KRS_LOG(Error, "[Mecha] RadiantGleam_Fixed mesh could not be loaded"); return; }
    SkeletalMeshComponent->SetSkeletalMesh(Mesh);
    const auto& LODs = Mesh->GetRenderData().LODRenderData;
    if (LODs.IsEmpty()) return;
    const FBox& Bounds = LODs[0].BindAABB;
    const float SourceHeight = Bounds.Max.Z - Bounds.Min.Z;
    if (!std::isfinite(SourceHeight) || SourceHeight <= SMALL_NUMBER) return;
    const float Scale = CapsuleComponent->CapsuleHalfHeight * 2.0f / SourceHeight;
    SkeletalMeshComponent->SetRelativeScale3D(FVector(Scale, Scale, Scale));
    MeshRestLocation = FVector(-(Bounds.Min.X + Bounds.Max.X) * 0.5f * Scale,
        -(Bounds.Min.Y + Bounds.Max.Y) * 0.5f * Scale,
        -CapsuleComponent->CapsuleHalfHeight - Bounds.Min.Z * Scale);
    SkeletalMeshComponent->SetRelativeLocation(MeshRestLocation);
    KRS_LOG(Info, "[Mecha] RadiantGleam loaded: bones={}, source height={}, scale={}", Mesh->GetNumBones(), SourceHeight, Scale);
}
void AMechaCharacter::BeginPlay()
{
    EnsureVisualAssets();
    if (FPaths::HasProject())
    {
        // 강하 충격파·추진기 파티클(BoostShockwave, FootThruster ...)이 건담 머티리얼을 쓴다: 건담이 없는 씬에서도 등록
        AGundamCharacter::EnsureParticleMaterials();
        if (!UAssetManager::FindLoadedAsset("MechaThrusterGlow"))
        {
            if (auto* Texture = UAssetManager::GetAssetByPath<UTexture2D>("Engine/Textures/BeamGlow.png"))
            {
                auto* Material = NewObject<UMaterial>();
                Material->PSOType = EPSOType::Particle_Additive;
                Material->Shader = FRenderResourceManager::GetShaderProgram("EngineResources/Shaders/ParticleSpriteShader.hlsl");
                Material->Textures.Add(Texture);
                Material->BlendState = EBlendState::Additive;
                Material->DepthStencilState = EDepthStencilState::ReadOnly;
                Material->SamplerState = ESamplerState::LinearClamp;
                UAssetManager::Get().RegisterAsset("MechaThrusterGlow", Material);
            }
        }
        if (auto* Effect = UAssetManager::LoadParticleSystem("Particles/MechaThruster.particle"))
            Thruster->InitializeSystem(Effect);
    }
    if (!SkeletalMeshComponent->GetAnimInstance())
        SkeletalMeshComponent->SetAnimInstance(NewObject<UMechaAnimInstance>(SkeletalMeshComponent));
    Super::BeginPlay();
    // The mesh is constructed before movement, but both tick in PrePhysics.
    // Append animation after movement so its pose uses this frame's attack time.
    auto& AnimationTick = SkeletalMeshComponent->PrimaryComponentTick;
    if (AnimationTick.IsTickFunctionRegistered())
    {
        const bool bWasEnabled = AnimationTick.IsTickFunctionEnabled();
        AnimationTick.UnRegisterTickFunction();
        AnimationTick.RegisterTickFunction(GetWorld()->GetTickTaskManager());
        AnimationTick.SetTickFunctionEnable(bWasEnabled);
    }
    GetMechaMovement()->SetFacingIntent(GetActorRotation().Yaw);
    DebugStartLocation=GetActorLocation();DebugStartRotation=GetActorRotation();

}
void AMechaCharacter::UpdateMoveIntent(float DeltaTime)
{
    LockOnComponent->Update(DeltaTime);
    if(IsMechaDestroyed()){GetMechaMovement()->StopMovementImmediately();return;}
    DWORD Foreground=0;GetWindowThreadProcessId(GetForegroundWindow(),&Foreground);
    const bool InputAllowed=CanOperate()&&Foreground==GetCurrentProcessId()&&!GetController()->UsesFreeCursorInput();
    if(!InputAllowed)
    {
        if(bHadCombatFocus)CombatComponent->Cancel("조작 중단");
        bDashInputNeedsRelease=true;
        bChargeInputNeedsRelease=true;bAttackInputNeedsRelease=true;CombatComponent->SetAttackHeld(false);CombatComponent->SetChargeHardwareHeld(false);
    }
    else
    {
        const bool DashDown=GetController()->IsKeyDown('E');
        if(!DashDown)bDashInputNeedsRelease=false;
        if(DashDown&&!bDashInputNeedsRelease){bDashInputNeedsRelease=true;TryMechaDashSlash();}
        if(CombatComponent->IsDashSkill()){bAttackInputNeedsRelease=true;bChargeInputNeedsRelease=true;}
        const bool ChargeDown=GetController()->IsKeyDown(VK_RBUTTON);
        if(!ChargeDown)bChargeInputNeedsRelease=false;
        CombatComponent->SetChargeHardwareHeld(ChargeDown&&!bChargeInputNeedsRelease);
        const bool Down=GetController()->IsKeyDown(VK_LBUTTON);
        if(!Down)bAttackInputNeedsRelease=false;
        const bool WasHeld=CombatComponent->IsAttackHeld();
        CombatComponent->SetAttackHeld(Down&&!bAttackInputNeedsRelease);
        // A fresh click during an attack uses the same buffered combo input as scripts.
        if(!WasHeld&&CombatComponent->IsAttackHeld()&&CombatComponent->IsAttacking())
            CombatComponent->RequestAttack();
    }
    bHadCombatFocus=InputAllowed;
    if (ControllerScript) ControllerScript->TickComponent(DeltaTime);
    CombatComponent->Update(DeltaTime);
}
FVector AMechaCharacter::ReadMechaInput()
{
    APlayerController* PC = GetController();
    DWORD ForegroundProcess = 0;
    GetWindowThreadProcessId(GetForegroundWindow(), &ForegroundProcess);
    if (IsMechaDestroyed() || IsMechaStunned() || bDebugControlsOpen || !PC || PC->GetPawn() != this || ForegroundProcess != GetCurrentProcessId() || PC->UsesFreeCursorInput() ||
        (GetWorld()->GetGameMode() && !GetWorld()->GetGameMode()->AllowsPlayerControllerInput()))
        return FVector(0.0f, 0.0f, GetActorRotation().Yaw);
    float Forward = float(PC->IsKeyDown('W')) - float(PC->IsKeyDown('S'));
    float Right = float(PC->IsKeyDown('D')) - float(PC->IsKeyDown('A'));
    PC->ControlRotation.Pitch = std::clamp(PC->ControlRotation.Pitch, -45.0f, 60.0f);
    return FVector(Forward, Right, LockOnComponent->GetTarget()?LockOnComponent->GetMovementYaw():PC->ControlRotation.Yaw);
}
void AMechaCharacter::SetMechaIntent(const FVector& Move, float Yaw)
{
    GetMechaMovement()->SetMoveIntent(IsMechaDestroyed()||IsMechaStunned()?FVector::ZeroVector:Move);
    if(LockOnComponent->GetTarget()&&!GetMechaMovement()->IsAssaultBoosting())
    {const FVector D=LockOnComponent->GetAimPoint()-GetActorLocation();Yaw=FMath::RadiansToDegrees(std::atan2(D.Y,D.X));}
    GetMechaMovement()->SetFacingIntent(Yaw);
}
bool AMechaCharacter::ApplyMovementTuning(float Speed, float Acceleration, float Braking, float TurnRate)
{
    if (!std::isfinite(Speed) || !std::isfinite(Acceleration) || !std::isfinite(Braking) || !std::isfinite(TurnRate) ||
        Speed <= 0 || Acceleration <= 0 || Braking <= 0 || TurnRate <= 0) return false;
    auto* Move = GetMechaMovement();
    Move->CruiseSpeed = Speed;
    Move->MaxAcceleration = Acceleration;
    Move->BrakingDecelerationWalking = Braking;
    Move->FacingRate = TurnRate;
    return true;
}
bool AMechaCharacter::ApplyCameraTuning(float Distance, float Height, float FOV)
{
    if (!std::isfinite(Distance) || !std::isfinite(Height) || !std::isfinite(FOV) || Distance <= 0 || FOV < 30 || FOV > 120) return false;
    SpringArmComponent->TargetArmLength = Distance;
    SpringArmComponent->TargetOffset = FVector(0.0f, 0.0f, Height);
    BaseCameraFOV = FOV;
    CameraComponent->SetFieldOfView(BaseCameraFOV + BoostFOVOffset);
    return true;
}
bool AMechaCharacter::ApplyBoostViewTuning(float QuickFOV, float LaunchFOV, float CruiseFOV,
    float QuickBlur, float LaunchBlur, float CruiseBlur, float AttackTime, float ReleaseTime, float SettleTime)
{
    const auto InRange = [](float Value, float Min, float Max) { return Value >= Min && Value <= Max; };
    if (!InRange(QuickFOV, 0.0f, 30.0f) || !InRange(LaunchFOV, 0.0f, 30.0f) || !InRange(CruiseFOV, 0.0f, 30.0f) ||
        !InRange(QuickBlur, 0.0f, 0.15f) || !InRange(LaunchBlur, 0.0f, 0.15f) || !InRange(CruiseBlur, 0.0f, 0.15f) ||
        !InRange(AttackTime, 0.01f, 2.0f) || !InRange(ReleaseTime, 0.01f, 2.0f) || !InRange(SettleTime, 0.01f, 2.0f))
        return false;
    QuickBoostFOV = QuickFOV;
    AssaultLaunchFOV = LaunchFOV;
    AssaultCruiseFOV = CruiseFOV;
    QuickBoostBlur = QuickBlur;
    AssaultLaunchBlur = LaunchBlur;
    AssaultCruiseBlur = CruiseBlur;
    BoostViewAttack = AttackTime;
    BoostViewRelease = ReleaseTime;
    AssaultViewSettle = SettleTime;
    return true;
}
void AMechaCharacter::Landed(const FHitResult& Hit)
{
    Super::Landed(Hit);
    if (auto* Pose = GetMechaAnimInstance()) Pose->RequestLanding();
    LandingAudio->Play();
}
void AMechaCharacter::Tick(float DeltaTime)
{
    Super::Tick(DeltaTime);
    BarrierCooldown=std::max(0.0f,BarrierCooldown-DeltaTime);
    if(StunTime>0)
    {
        StunTime=std::max(0.0f,StunTime-DeltaTime);
        if(StunTime<=0)KRS_LOG(Info,"[Mecha] Stun ended");
    }
    auto* PC=GetController();
    const bool Controlled=PC&&PC->GetPawn()==this&&GetWorld()->GetPlayerController()==PC;
    if(Controlled&&!HUDWidget)
    {
        HUDWidget=NewObject<UMechaHUDWidget>(this);HUDWidget->SetOwningWorld(GetWorld());
        HUDWidget->OnDestroyed=[this]{HUDWidget=nullptr;};HUDWidget->AddToViewport(10);
    }
    if(!Controlled&&HUDWidget)HUDWidget->Destroy();
    UpdateDebugKeys();
    CombatComponent->UpdateBlade(DeltaTime);
    UpdateMovementPresentation(DeltaTime);
    UpdateBoostView(DeltaTime, Controlled);
}
void AMechaCharacter::UpdateBoostView(float DeltaTime, bool bControlled)
{
    if (!bControlled || IsMechaDestroyed())
    {
        BoostFOVOffset = 0.0f;
        AssaultViewTime = 0.0f;
        BoostBlur = FVector::ZeroVector;
        CameraComponent->SetFieldOfView(BaseCameraFOV);
        CameraComponent->SetBoostBlur(BoostBlur);
        return;
    }
    if (DeltaTime <= 0.0f) return;

    const auto* Move = GetMechaMovement();
    const bool bQuick = Move->IsQuickBoosting();
    const bool bAssault = Move->IsAssaultBoosting();
    const auto SmoothStep = [](float T)
    {
        T = std::clamp(T, 0.0f, 1.0f);
        return T * T * (3.0f - 2.0f * T);
    };
    float TargetFOV = 0.0f;
    float TargetBlur = 0.0f;
    float ReferenceSpeed = 1.0f;
    if (bAssault)
    {
        const float Settle = SmoothStep(AssaultViewTime / AssaultViewSettle);
        TargetFOV = FMath::Lerp(AssaultLaunchFOV, AssaultCruiseFOV, Settle);
        TargetBlur = FMath::Lerp(AssaultLaunchBlur, AssaultCruiseBlur, Settle);
        ReferenceSpeed = Move->GetAssaultSpeed();
        AssaultViewTime = std::min(AssaultViewTime + DeltaTime, AssaultViewSettle);
    }
    else
    {
        AssaultViewTime = 0.0f;
    }
    if (bQuick)
    {
        const float Remaining = Move->GetQuickBoostRemaining() / Move->GetQuickBoostDuration();
        const float Pulse = SmoothStep(Remaining / 0.60f);
        TargetFOV = std::max(TargetFOV, FMath::Lerp(TargetFOV, QuickBoostFOV, Pulse));
        TargetBlur = std::max(TargetBlur, FMath::Lerp(TargetBlur, QuickBoostBlur, Pulse));
        ReferenceSpeed = Move->CruiseSpeed * CmToWorld;
    }

    const FVector Velocity = Move->Velocity;
    const float SpeedWeight = SmoothStep(Velocity.Size() / std::max(ReferenceSpeed * 0.65f, 0.01f));
    const FVector BlurTarget = Velocity.GetSafeNormal() * (TargetBlur * SpeedWeight);
    const auto ResponseAlpha = [DeltaTime](float Time) { return 1.0f - std::exp(-3.0f * DeltaTime / Time); };
    BoostFOVOffset = FMath::Lerp(BoostFOVOffset, TargetFOV,
        ResponseAlpha(TargetFOV > BoostFOVOffset ? BoostViewAttack : BoostViewRelease));
    // Reduce the smear quickly when collision cuts speed, even during an active boost.
    const float BlurResponse = bQuick || bAssault ? BoostViewAttack : BoostViewRelease;
    BoostBlur += (BlurTarget - BoostBlur) * ResponseAlpha(BlurResponse);
    if (BoostFOVOffset < 0.01f) BoostFOVOffset = 0.0f;
    if (BoostBlur.SizeSquared() < 0.00000025f) BoostBlur = FVector::ZeroVector;
    CameraComponent->SetFieldOfView(BaseCameraFOV + BoostFOVOffset);
    CameraComponent->SetBoostBlur(BoostBlur);
}
void AMechaCharacter::UpdateMovementPresentation(float DeltaTime)
{
    if (DeltaTime <= 0) return;
    const float Speed = std::max(GetMechaMovement()->CruiseSpeed * CmToWorld, 0.01f);
    // Bone animation owns lean and landing compression. Keep the mesh/capsule alignment unchanged.
    SkeletalMeshComponent->SetRelativeRotation(FRotator(0,0,0));
    SkeletalMeshComponent->SetRelativeLocation(MeshRestLocation);
    const bool bBoosting = !IsMechaDestroyed() && (CombatComponent->IsDashTravel() || GetMechaMovement()->IsQuickBoosting() || GetMechaMovement()->IsAssaultBoosting() || GetMechaMovement()->IsAscending());
    const float Scale = bBoosting ? 3.2f : 2.0f;
    Thruster->SetRelativeScale3D(FVector(Scale,Scale,Scale));
    if (bBoosting)
    {
        const FVector Dir=CombatComponent->IsDashTravel()?CombatComponent->GetDashDirection():GetMechaMovement()->IsAscending() ? FVector(0,0,1) : GetMechaMovement()->GetDriveDirection();
        const FQuat Local=GetActorQuat().Inverse();
        const FVector LocalDir=Local.RotateVector(Dir);
        FRotator JetRotation;JetRotation.LookDirection(LocalDir);
        Thruster->SetRelativeRotation(JetRotation);
    }
    else Thruster->SetRelativeRotation(FRotator(0,0,0));
    const float Ratio = bBoosting ? 1.0f : std::clamp(GetMechaMovement()->GetPlanarSpeed() / Speed, 0.0f, 1.0f);
    if (Ratio > 0.02f)
    {
        if (!ThrusterAudio->IsPlaying()) ThrusterAudio->Play();
        ThrusterAudio->SetVolumeMultiplier(0.25f * Ratio);
        ThrusterAudio->SetPitchMultiplier(0.8f + Ratio * 0.4f);
        if (!Thruster->IsActive()) Thruster->Activate();
    }
    else
    {
        if (ThrusterAudio->IsPlaying()) ThrusterAudio->Stop();
        if (Thruster->IsActive()) Thruster->Deactivate();
    }
}

bool AMechaCharacter::ApplyCameraResponseTuning(float Slow, float Fast, float Forward, float Side, float Back, float Vertical, float Blend)
{
    return SpringArmComponent->ApplyResponseTuning(Slow, Fast, Forward, Side, Back, Vertical, Blend);
}
void AMechaCharacter::NotifyCameraBoost(float Duration) { SpringArmComponent->NotifyBoost(Duration); }
void AMechaCharacter::ResetMechaCamera() { SpringArmComponent->ResetCameraLag(); }

UMechaAnimInstance* AMechaCharacter::GetMechaAnimInstance() const
{
    return Cast<UMechaAnimInstance>(SkeletalMeshComponent->GetAnimInstance());
}

bool AMechaCharacter::IsQuickBoostKeyDown() const
{
    const auto* PC=GetController();
    DWORD Process=0; GetWindowThreadProcessId(GetForegroundWindow(),&Process);
    return !IsMechaDestroyed() && !IsMechaStunned() && !bDebugControlsOpen && PC && PC->GetPawn()==this && Process==GetCurrentProcessId() && !PC->UsesFreeCursorInput() &&
        (!GetWorld()->GetGameMode() || GetWorld()->GetGameMode()->AllowsPlayerControllerInput()) &&
        PC->IsKeyDown(static_cast<int32>(EKeyCode::Shift));
}
bool AMechaCharacter::RequestQuickBoost(const FVector& Direction)
{
    if (IsMechaDestroyed() || IsMechaStunned() || bDebugControlsOpen || !GetController() || GetController()->GetPawn()!=this ||
        (GetWorld()->GetGameMode() && !GetWorld()->GetGameMode()->AllowsPlayerControllerInput())) return false;
    if (!CombatComponent->CanEvade()) return false;
    if (!GetMechaMovement()->TryQuickBoost(Direction)) return false;
    if(CombatComponent->IsAttacking())CombatComponent->Cancel("퀵부스트로 회복 취소");
    NotifyCameraBoost(GetMechaMovement()->GetQuickBoostDuration()+0.05f);
    QuickBoostAudio->Play();
    return true;
}

bool AMechaCharacter::CanOperate() const
{
    return !IsMechaDestroyed() && !IsMechaStunned() && !bDebugControlsOpen && GetController() && GetController()->GetPawn()==this &&
        (!GetWorld()->GetGameMode()||GetWorld()->GetGameMode()->AllowsPlayerControllerInput());
}
void AMechaCharacter::Attack() { if(CanOperate())CombatComponent->RequestAttack(); }
void AMechaCharacter::Jump() {TryMechaJump();}
bool AMechaCharacter::TryMechaDashSlash() { return CanOperate()&&CombatComponent->RequestDashSlash(); }
bool AMechaCharacter::TryMechaJump() {return CanOperate() && !CombatComponent->IsAttacking() && GetMechaMovement()->TryJump();}
void AMechaCharacter::SetMechaAscendHeld(bool Value) {GetMechaMovement()->SetAscendHeld(CanOperate()&&!CombatComponent->IsDashSkill()&&Value);}
bool AMechaCharacter::TryMechaAssault()
{
    if(!CanOperate()||(CombatComponent->IsAttacking()&&!CombatComponent->IsCharging())||!GetMechaMovement()->TryAssaultBoost())return false;
    if(CombatComponent->IsCharging())CombatComponent->Cancel("어썰트 부스트로 충전 취소");
    NotifyCameraBoost(0.25f);QuickBoostAudio->Play();return true;
}
void AMechaCharacter::StopMechaAssault(const FString& Reason) {GetMechaMovement()->StopAssaultBoost(Reason);}
FVector AMechaCharacter::ReadMechaActionInput() const
{
    DWORD Process=0;GetWindowThreadProcessId(GetForegroundWindow(),&Process);
    if(!CanOperate()||Process!=GetCurrentProcessId()||GetController()->UsesFreeCursorInput())return FVector::ZeroVector;
    return FVector(float(GetController()->IsKeyDown(VK_SPACE)),float(GetController()->IsKeyDown(VK_CONTROL)),float(GetController()->IsKeyDown('S')));
}
void AMechaCharacter::SetDebugControlsOpen(bool Open)
{
    auto* PC=GetController();if(!PC&&!Open&&GetWorld())PC=GetWorld()->GetPlayerController();
    if(!PC||Open==bDebugControlsOpen)return;
    if(Open)
    {
        CombatComponent->Cancel("디버그 조작 중");
        bOldFreeLook=PC->UsesFreeCursorInput();bOldCursorLocked=PC->GetCursorMode()==ECursorMode::Locked;
        GetMechaMovement()->StopMovementImmediately();
        // Keyboard controls keep PIE input focused without requiring a viewport click.
        PC->SetPlayerMouseMode(EPlayerMouseMode::Default);PC->SetCursorMode(ECursorMode::Locked);
    }
    else
    {
        PC->SetPlayerMouseMode(bOldFreeLook?EPlayerMouseMode::RightDragLook:EPlayerMouseMode::Default);
        PC->SetCursorMode(bOldCursorLocked?ECursorMode::Locked:ECursorMode::Free);
    }
    bDebugControlsOpen=Open;
    if(DebugWidget)DebugWidget->SetControlsOpen(Open);
}
void AMechaCharacter::UpdateDebugKeys()
{
    auto* PC=GetController();
    if(!PC || PC->GetPawn()!=this || GetWorld()->GetPlayerController()!=PC)
    {
        if(DebugWidget){SetDebugControlsOpen(false);DebugWidget->Destroy();}
        return;
    }
    if(!DebugWidget)
    {
        DebugWidget=NewObject<UMechaMovementDebugWidget>(this);
        DebugWidget->SetOwningWorld(GetWorld());
        DebugWidget->OnDestroyed=[this]{DebugWidget=nullptr;};
        DebugWidget->AddToViewport(100);
    }
    DWORD Process=0;GetWindowThreadProcessId(GetForegroundWindow(),&Process);
    if(Process!=GetCurrentProcessId())return;
    const bool F6=PC->IsKeyDown(VK_F6),F7=PC->IsKeyDown(VK_F7),F8=PC->IsKeyDown(VK_F8);
    if(F6&&!bChargeF6)CombatComponent->DebugChargeHit(true);
    if(F7&&!bChargeF7)CombatComponent->DebugChargeHit(false);
    if(F8&&!bChargeF8)CombatComponent->DebugResetChargeCooldown();
    bChargeF6=F6;bChargeF7=F7;bChargeF8=F8;
    const bool F2=PC->IsKeyDown(VK_F2),F3=PC->IsKeyDown(VK_F3);
    if(F3&&!bWasF3)
    {
        DebugWidget->SetPanelVisible(!DebugWidget->IsPanelVisible());
        if(!DebugWidget->IsPanelVisible())SetDebugControlsOpen(false);
    }
    if(F2&&!bWasF2)
    {
        DebugWidget->SetPanelVisible(true);SetDebugControlsOpen(!bDebugControlsOpen);
    }
    bWasF2=F2;bWasF3=F3;
    DebugWidget->HandleKeyboardInput();
    if(GetMechaMovement()->IsAssaultBoosting())NotifyCameraBoost(0.1f);
}
void AMechaCharacter::DebugResetMovement()
{
    LockOnComponent->Clear();
    CombatComponent->DebugResetDashCooldown();
    CombatComponent->Cancel("시작 위치 복귀");
    GetMechaMovement()->StopMovementImmediately();
    GetRootComponent()->SetWorldLocationAndRotation(DebugStartLocation,DebugStartRotation,false);
    GetMechaMovement()->SetMovementMode(ECharacterMovementMode::Walking);
    if(GetController())GetController()->ControlRotation=DebugStartRotation;
    ResetMechaCamera();
}
void AMechaCharacter::EndPlay()
{
    CombatComponent->Cancel("종료");
    SetDebugControlsOpen(false);
    if(DebugWidget)DebugWidget->Destroy();
    if(HUDWidget)HUDWidget->Destroy();
    if(auto* B=GetActiveBarrier())B->Collapse();
    Super::EndPlay();
}

bool AMechaCharacter::IsMechaDestroyed() const { return HealthComponent&&HealthComponent->IsDestroyed(); }
void AMechaCharacter::SetMechaStunned(float Seconds)
{
    if(!std::isfinite(Seconds))return;
    auto* Pose=GetMechaAnimInstance();
    if(Seconds<=0.0f||IsMechaDestroyed())
    {
        if(StunTime>0){StunTime=0;KRS_LOG(Info,"[Mecha] Stun cleared");}
        if(Pose)Pose->StartStun(0.0f);
        return;
    }
    if(StunTime<=0)KRS_LOG(Info,"[Mecha] Stunned for {:.2f}s",Seconds);
    StunTime=std::max(StunTime,Seconds);
    // 하던 공격·충전·돌진·상승을 끊는다 (입력은 IsMechaStunned 동안 CanOperate/ReadMechaInput이 막는다)
    CombatComponent->Cancel("기절");
    CombatComponent->SetAttackHeld(false);CombatComponent->SetChargeHardwareHeld(false);
    bAttackInputNeedsRelease=bChargeInputNeedsRelease=true;
    GetMechaMovement()->StopAssaultBoost("기절");
    GetMechaMovement()->SetAscendHeld(false);
    if(Pose)Pose->StartStun(Seconds);
}
AMechaBarrier* AMechaCharacter::GetActiveBarrier() const
{
    return ActiveBarrier&&IsValid(ActiveBarrier)&&!GetWorld()->IsPendingDestroy(ActiveBarrier)&&ActiveBarrier->IsDeployed()?ActiveBarrier:nullptr;
}
bool AMechaCharacter::ApplyDefenseTuning(float HP,float ShieldHP,float Radius,float Duration,float Cooldown)
{
    for(float V:{HP,ShieldHP,Radius,Duration,Cooldown})if(!std::isfinite(V)||V<=0)return false;
    if(Radius<2.5f||Radius>30)return false;
    HealthComponent->Configure(HP);BarrierMaxHealth=ShieldHP;BarrierRadius=Radius;BarrierDuration=Duration;BarrierInterval=Cooldown;return true;
}
bool AMechaCharacter::IsBarrierKeyDown() const
{
    DWORD Process=0;GetWindowThreadProcessId(GetForegroundWindow(),&Process);
    return CanOperate()&&Process==GetCurrentProcessId()&&!GetController()->UsesFreeCursorInput()&&GetController()->IsKeyDown('Q');
}
bool AMechaCharacter::TryDeployBarrier()
{
    if(!CanOperate()||CombatComponent->IsDashSkill()||BarrierCooldown>0||GetActiveBarrier())return false;
    const bool bSphere=!GetMechaMovement()->IsMovingOnGround();
    FVector Center=GetActorLocation();
    if(!bSphere)Center.Z-=CapsuleComponent->GetScaledCapsuleHalfHeight();
    FTransform Transform;Transform.Location=Center;
    auto* B=Cast<AMechaBarrier>(GetWorld()->SpawnActorDeferred(AMechaBarrier::StaticClass(),NAME_None,&Transform));
    if(!B)return false;
    if(!B->Initialize(this,BarrierRadius,BarrierMaxHealth,BarrierDuration,bSphere)){B->Destroy();return false;}
    ActiveBarrier=B;GetWorld()->FinishSpawningActor(B);BarrierCooldown=BarrierInterval;return true;
}
void AMechaCharacter::NotifyBarrierEnded(AMechaBarrier* Barrier) { if(ActiveBarrier==Barrier)ActiveBarrier=nullptr; }
void AMechaCharacter::HandleMechaDestroyed()
{
    CombatComponent->Cancel("로봇 파괴");GetMechaMovement()->StopMovementImmediately();
    SetDebugControlsOpen(false);if(auto* B=GetActiveBarrier())B->Collapse();
    KRS_LOG(Info,"[Mecha] Robot destroyed; gameplay input disabled");
}
