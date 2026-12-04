#include "EnginePCH.h"
#include "MechaCharacter.h"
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
    CameraComponent->SetFieldOfView(75.0f);
    ControllerScript = CreateDefaultSubobject<UScriptComponent>("MechaControllerScript");
    // Movement ticks this script explicitly before consuming its command.
    ControllerScript->PrimaryComponentTick.bCanEverTick = false;
    ControllerScript->SetScriptPath("Content/Scripts/MechaController.lua");
    ThrusterAudio = CreateDefaultSubobject<UAudioComponent>("ThrusterAudio");
    ThrusterAudio->SetupAttachment(CapsuleComponent);
    ThrusterAudio->SoundPath = "Audio/MechaThruster.wav";
    ThrusterAudio->bLooping = true;
    ThrusterAudio->VolumeMultiplier = 0.0f;
    LandingAudio = CreateDefaultSubobject<UAudioComponent>("LandingAudio");
    LandingAudio->SetupAttachment(CapsuleComponent);
    LandingAudio->SoundPath = "Audio/MechaLanding.wav";
    LandingAudio->VolumeMultiplier = 0.4f;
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
    Super::BeginPlay();
    GetMechaMovement()->SetFacingIntent(GetActorRotation().Yaw);
}
void AMechaCharacter::UpdateMoveIntent(float DeltaTime)
{
    if (ControllerScript) ControllerScript->TickComponent(DeltaTime);
}
FVector AMechaCharacter::ReadMechaInput()
{
    APlayerController* PC = GetController();
    DWORD ForegroundProcess = 0;
    GetWindowThreadProcessId(GetForegroundWindow(), &ForegroundProcess);
    if (!PC || PC->GetPawn() != this || ForegroundProcess != GetCurrentProcessId() || PC->UsesFreeCursorInput() ||
        (GetWorld()->GetGameMode() && !GetWorld()->GetGameMode()->AllowsPlayerControllerInput()))
        return FVector(0.0f, 0.0f, GetActorRotation().Yaw);
    float Forward = float(PC->IsKeyDown('W')) - float(PC->IsKeyDown('S'));
    float Right = float(PC->IsKeyDown('D')) - float(PC->IsKeyDown('A'));
    PC->ControlRotation.Pitch = std::clamp(PC->ControlRotation.Pitch, -45.0f, 60.0f);
    return FVector(Forward, Right, PC->ControlRotation.Yaw);
}
void AMechaCharacter::SetMechaIntent(const FVector& Move, float Yaw)
{
    GetMechaMovement()->SetMoveIntent(Move);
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
    CameraComponent->SetFieldOfView(FOV);
    return true;
}
void AMechaCharacter::Landed(const FHitResult& Hit)
{
    Super::Landed(Hit);
    LandingTime = 0.25f;
    LandingAudio->Play();
}
void AMechaCharacter::Tick(float DeltaTime)
{
    Super::Tick(DeltaTime);
    UpdateMovementPresentation(DeltaTime);
}
void AMechaCharacter::UpdateMovementPresentation(float DeltaTime)
{
    if (DeltaTime <= 0) return;
    const FVector Velocity = GetVelocity();
    const auto Rotation = GetActorQuat();
    const float Speed = std::max(GetMechaMovement()->CruiseSpeed * CmToWorld, 0.01f);
    const float TargetPitch = std::clamp(Velocity.Dot(Rotation.GetForwardVector()) / Speed, -1.0f, 1.0f) * 7.0f;
    const float TargetRoll = -std::clamp(Velocity.Dot(Rotation.GetRightVector()) / Speed, -1.0f, 1.0f) * 7.0f;
    const float Alpha = 1.0f - std::exp(-10.0f * DeltaTime);
    MeshTilt.Pitch += (TargetPitch - MeshTilt.Pitch) * Alpha;
    MeshTilt.Roll += (TargetRoll - MeshTilt.Roll) * Alpha;
    SkeletalMeshComponent->SetRelativeRotation(MeshTilt);
    LandingTime = std::max(0.0f, LandingTime - DeltaTime);
    const float LandingDip = 0.12f * std::sin(LandingTime / 0.25f * 3.14159265f);
    SkeletalMeshComponent->SetRelativeLocation(MeshRestLocation - FVector(0, 0, LandingDip));
    const float Ratio = std::clamp(GetMechaMovement()->GetPlanarSpeed() / Speed, 0.0f, 1.0f);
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
