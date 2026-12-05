#include "EnginePCH.h"
#include "Gameplay/Actor/EnemySpawner.h"
#include "GameFramework/Character.h"
#include "GameFramework/Pawn.h"
#include "Components/SceneComponent.h"
#include "Components/BillboardComponent.h"
#include "Components/StaticMeshComponent.h"
#include "Components/CapsuleComponent.h"
#include "Components/SkeletalMeshComponent.h"
#include "Components/CharacterMovementComponent.h"
#include "Components/ScriptComponent.h"
#include "Asset/AssetManager.h"
#include "Render/Material.h"
#include "Render/SkeletalMesh.h"
#include "Engine/World.h"
#include "Engine/GameplayStatics.h"
#include "Engine/GameInstance.h"
#include "Collision/HitResult.h"
#include "Collision/CollisionQueryParams.h"
#include <cmath>

namespace
{
	// EnemyArena.scene의 적들과 같은 캡슐 (모든 일반 적이 같은 크기를 쓴다)
	constexpr float EnemyCapsuleHalfHeight = 1.5f;
	constexpr float EnemyCapsuleRadius = 0.85f;
	constexpr float PiValue = 3.14159265f;
}

AEnemySpawner::AEnemySpawner()
{
	PrimaryActorTick.bCanEverTick = true;
	SetActorEnableCollision(false);

	SceneRoot = CreateDefaultSubobject<USceneComponent>("DefaultSceneRoot");
	SetRootComponent(SceneRoot);

	BillboardComponent = CreateDefaultSubobject<UBillboardComponent>("BillboardComponent");
	BillboardComponent->SetupAttachment(SceneRoot);
	BillboardComponent->SetRelativeLocation(FVector(0.0f, 0.0f, 1.0f));
	BillboardComponent->SetEditorIcon(true);
	BillboardComponent->SetIconSize(1.5f);
	BillboardComponent->SetHiddenInGame(true);
	BillboardComponent->SetHiddenInDetails(true);
	BillboardComponent->bCastShadow = false;
	BillboardComponent->bReceiveShadow = false;

	UMaterial* Base = UAssetManager::GetAssetByPath<UMaterial>("BillboardMaterial");
	UTexture2D* Icon = UAssetManager::Get().LoadTexture("Engine/Icons/Toolbar/Simulate.png");
	if (Base && Icon)
	{
		if (UMaterial* IconMaterial = UMaterial::CreateInstance(Base))
		{
			IconMaterial->Textures[0] = Icon;
			BillboardComponent->SetMaterial(0, IconMaterial);
		}
	}

	ArrowComponent = CreateDefaultSubobject<UStaticMeshComponent>("ForwardArrowComponent");
	ArrowComponent->SetupAttachment(SceneRoot);
	ArrowComponent->SetEditorIcon(true);
	ArrowComponent->SetStaticMesh(UAssetManager::GetAssetByPath<UStaticMesh>("Arrow"));
	ArrowComponent->SetMaterial(0, UAssetManager::GetAssetByPath<UMaterial>("EditorArrowMaterial"));
	// Arrow 메시는 로컬 +Z 방향이므로 +X Forward에 맞춘다
	ArrowComponent->SetRelativeRotation(FRotator(90.0f, 0.0f, 0.0f));
	ArrowComponent->SetRelativeScale3D(FVector(0.35f, 0.35f, 0.7f));
	ArrowComponent->SetHiddenInGame(true);
	ArrowComponent->SetHiddenInDetails(true);
	ArrowComponent->SetCastShadow(false);
	ArrowComponent->SetReceiveShadow(false);
	// 에디터 표시용이라 적 생성 자리 검사(겹침·바닥 레이)에 걸리지 않게 한다
	ArrowComponent->SetCollisionEnabled(ECollisionEnabled::NoCollision);
}

const AEnemySpawner::FEnemyPreset& AEnemySpawner::GetPreset(EEnemySpawnType Type)
{
	static const FEnemyPreset MeleeToiletMech{ "Content/Scripts/Enemy/MeleeToiletMech.lua",
		"FBX/EnemyToiletMech/EnemyToiletMech.fbx.bin", "Animations/EnemyToiletMech.animblueprint", 0.013f, -1.476f };
	static const FEnemyPreset MeleeSpider{ "Content/Scripts/Enemy/MeleeSpider.lua",
		"FBX/EnemySpider/EnemySpider.fbx.bin", "Animations/EnemySpider.animblueprint", 0.0037f, -1.476f, -90.0f };
	static const FEnemyPreset MeleeWarrior{ "Content/Scripts/Enemy/MeleeWarrior.lua",
		"FBX/EnemyWarrior/EnemyWarrior.fbx.bin", "Animations/EnemyWarrior.animblueprint", 0.003f, -1.476f };
	// EnemyTest.scene의 보스 Bull(배율 0.021, 캡슐 2.25)을 일반 적 캡슐(1.5)에 맞춰 2/3로 줄인 값
	static const FEnemyPreset MeleeBull{ "Content/Scripts/Enemy/MeleeBull.lua",
		"FBX/BossBull/BossBull.fbx.bin", "Animations/BossBull.animblueprint", 0.014f, -1.476f };
	static const FEnemyPreset RangedToiletMech{ "Content/Scripts/Enemy/RangedToiletMech.lua",
		"FBX/EnemyToiletMech/EnemyToiletMech.fbx.bin", "Animations/EnemyToiletMechRanged.animblueprint", 0.013f, -1.476f };
	static const FEnemyPreset RangedMech{ "Content/Scripts/Enemy/RangedMech.lua",
		"FBX/EnemyMech/EnemyMech.fbx.bin", "Animations/EnemyMech.animblueprint", 0.0035f, -1.476f };
	static const FEnemyPreset RangedDrone{ "Content/Scripts/Enemy/RangedDrone.lua",
		"FBX/EnemyDrone/EnemyDrone.fbx.bin", "Animations/EnemyDrone.animblueprint", 0.009f, -0.676f };
	static const FEnemyPreset Custom{};

	switch (Type)
	{
	case EEnemySpawnType::MeleeToiletMech:  return MeleeToiletMech;
	case EEnemySpawnType::MeleeSpider:      return MeleeSpider;
	case EEnemySpawnType::MeleeWarrior:     return MeleeWarrior;
	case EEnemySpawnType::MeleeBull:        return MeleeBull;
	case EEnemySpawnType::RangedToiletMech: return RangedToiletMech;
	case EEnemySpawnType::RangedMech:       return RangedMech;
	case EEnemySpawnType::RangedDrone:      return RangedDrone;
	default:                                return Custom;
	}
}

void AEnemySpawner::BeginPlay()
{
	Super::BeginPlay();

	Alive.Empty();
	SpawnedCount = 0;
	bActivated = false;
	bInitialSpawnDone = false;
	SpawnTimer = 0.0f;
	RandomState = GetUUID() * 2654435761u + 0x9E3779B9u;
	if (RandomState == 0)
		RandomState = 0x12345678u;
}

void AEnemySpawner::Tick(float DeltaTime)
{
	UWorld* World = GetWorld();
	if (!World || !World->IsGameWorld() || !HasBegunPlay())
		return;

	// 첫 Tick에 미리 만들어 둘 적 (BeginPlay보다 늦어서 다른 액터의 물리·플레이어가 준비된 뒤)
	if (!bInitialSpawnDone)
	{
		bInitialSpawnDone = true;
		if (InitialSpawnCount > 0)
			SpawnBatch(InitialSpawnCount, false);
	}

	const bool bUnlimited = TotalSpawnCount <= 0;
	if (!bUnlimited && SpawnedCount >= TotalSpawnCount)
		return;

	if (!bActivated)
	{
		if (!IsGameValueReady() || !IsPlayerInRange())
			return;
		bActivated = true;
		SpawnTimer = FirstSpawnDelay;
	}

	SpawnTimer -= DeltaTime;
	if (SpawnTimer > 0.0f)
		return;

	SpawnTimer += std::max(0.1f, SpawnInterval);
	if (SpawnTimer < 0.0f)
		SpawnTimer = 0.0f;
	SpawnBatch(std::max(1, SpawnPerInterval), true);
}

bool AEnemySpawner::IsPlayerInRange() const
{
	if (ActivationRadius <= 0.0f)
		return true;

	const APawn* Player = GetWorld() ? GetWorld()->GetPlayerPawn() : nullptr;
	if (!Player)
		return false;

	FVector Offset = Player->GetActorLocation() - GetActorLocation();
	Offset.Z = 0.0f;
	return Offset.SizeSquared() <= ActivationRadius * ActivationRadius;
}

bool AEnemySpawner::IsGameValueReady() const
{
	if (ActivationGameValue.empty())
		return true;
	const UGameInstance* GameInstance = UGameplayStatics::GetGameInstance(GetWorld());
	return GameInstance && GameInstance->GetValue(ActivationGameValue, 0.0) >= 1.0;
}

int32 AEnemySpawner::GetAliveCount() const
{
	int32 Count = 0;
	for (const FLuaActorRef& Ref : Alive)
	{
		const AActor* Actor = Ref.Get();
		if (Actor && Actor->HasTag("Enemy"))
			++Count;
	}
	return Count;
}

void AEnemySpawner::PruneDead()
{
	// 지워졌거나 Lua가 "Enemy" 태그를 뗀(죽은) 적은 살아 있는 수에서 뺀다
	for (int32 Index = Alive.Num() - 1; Index >= 0; --Index)
	{
		const AActor* Actor = Alive[Index].Get();
		if (!Actor || !Actor->HasTag("Enemy"))
			Alive.RemoveAt(Index);
	}
}

void AEnemySpawner::SpawnBatch(int32 Count, bool bRespectMaxAlive)
{
	PruneDead();

	for (int32 Index = 0; Index < Count; ++Index)
	{
		if (TotalSpawnCount > 0 && SpawnedCount >= TotalSpawnCount)
			return;
		if (bRespectMaxAlive && MaxAlive > 0 && Alive.Num() >= MaxAlive)
			return;

		ACharacter* Enemy = SpawnOne();
		if (!Enemy)
			return;
		Alive.Add(FLuaActorRef::Make(Enemy));
		++SpawnedCount;
	}
}

bool AEnemySpawner::FindSpawnLocation(FVector& OutLocation) const
{
	UWorld* World = GetWorld();
	const FVector Origin = GetActorLocation();
	uint32 State = RandomState;
	auto NextFloat = [&State]()
	{
		State ^= State << 13;
		State ^= State >> 17;
		State ^= State << 5;
		return static_cast<float>(State & 0xFFFFFF) / static_cast<float>(0x1000000);
	};

	const float Scale = std::max(0.3f, ScaleMultiplier);
	const float HalfHeight = EnemyCapsuleHalfHeight * Scale;
	const float Radius = EnemyCapsuleRadius * Scale;
	const FCollisionQueryParams Params(this);
	constexpr int32 MaxTries = 10;
	for (int32 Try = 0; Try < MaxTries; ++Try)
	{
		// 마지막 시도는 스포너 자리 그대로
		FVector Candidate = Origin;
		if (Try < MaxTries - 1 && SpawnRadius > 0.0f)
		{
			const float Angle = NextFloat() * 2.0f * PiValue;
			const float Distance = std::sqrt(NextFloat()) * SpawnRadius;
			Candidate.X += std::cos(Angle) * Distance;
			Candidate.Y += std::sin(Angle) * Distance;
		}

		// 스포너 높이에서 아래로 바닥을 찾는다. 벽 속이나 다른 적과 겹치는 자리는 버린다
		const FVector Probe = Candidate + FVector(0.0f, 0.0f, std::max(HalfHeight, Radius + 0.1f));
		if (World->OverlapBlockingTest(Probe, Radius, ECollisionChannel::Pawn, Params))
			continue;

		FHitResult Hit;
		const FRay Down{ Probe, FVector(0.0f, 0.0f, -1.0f) };
		if (World->RaycastSingle(Down, Hit, 20.0f, ECollisionChannel::Visibility, Params))
		{
			OutLocation = FVector(Candidate.X, Candidate.Y, Hit.ImpactPoint.Z + HalfHeight + 0.05f);
			const_cast<AEnemySpawner*>(this)->RandomState = State;
			return true;
		}
	}

	const_cast<AEnemySpawner*>(this)->RandomState = State;
	return false;
}

ACharacter* AEnemySpawner::SpawnOne()
{
	UWorld* World = GetWorld();
	const FEnemyPreset& Preset = GetPreset(EnemyType);
	const FString Script = !ScriptOverride.empty() ? ScriptOverride : FString(Preset.Script);
	const FString MeshPath = !SkeletalMeshOverride.empty() ? SkeletalMeshOverride : FString(Preset.SkeletalMesh);
	const FString AnimPath = !AnimBlueprintOverride.empty() ? AnimBlueprintOverride : FString(Preset.AnimBlueprint);
	if (Script.empty() || MeshPath.empty())
	{
		KRS_LOG(Warning, "[EnemySpawner] {}: script or skeletal mesh is empty (EnemyType Custom needs the override paths).",
			GetName());
		return nullptr;
	}

	FVector Location;
	if (!FindSpawnLocation(Location))
	{
		KRS_LOG(Warning, "[EnemySpawner] {}: no free floor near the spawner, retrying next interval.", GetName());
		return nullptr;
	}

	FRotator Rotation(0.0f, GetActorRotation().Yaw, 0.0f);
	if (bFacePlayerOnSpawn)
	{
		if (const APawn* Player = World->GetPlayerPawn())
		{
			const FVector ToPlayer = Player->GetActorLocation() - Location;
			if (ToPlayer.X * ToPlayer.X + ToPlayer.Y * ToPlayer.Y > 0.01f)
				Rotation.Yaw = std::atan2(ToPlayer.Y, ToPlayer.X) * 180.0f / PiValue;
		}
	}

	const FTransform Transform(Rotation, Location);
	ACharacter* Enemy = Cast<ACharacter>(World->SpawnActorDeferred(ACharacter::StaticClass(), NAME_None, &Transform));
	if (!Enemy)
		return nullptr;

	const float SizeScale = std::max(0.3f, ScaleMultiplier);
	Enemy->SetTags("Enemy");
	Enemy->bUseControllerRotationYaw = false;
	Enemy->bUseControllerRotationPitch = false;
	Enemy->bUseControllerRotationRoll = false;

	if (UCapsuleComponent* Capsule = Enemy->GetCapsuleComponent())
	{
		Capsule->CapsuleHalfHeight = EnemyCapsuleHalfHeight * SizeScale;
		Capsule->CapsuleRadius = EnemyCapsuleRadius * SizeScale;
		Capsule->bGenerateOverlapEvents = true;
	}

	if (UCharacterMovementComponent* Movement = Enemy->GetCharacterMovement())
	{
		Movement->bOrientRotationToMovement = true;
		Movement->RotationRate = FRotator(0.0f, 360.0f, 0.0f);
		Movement->MaxWalkSpeed = 380.0f; // Lua 두뇌가 MoveSpeed 어트리뷰트로 다시 덮는다
	}

	if (USkeletalMeshComponent* Mesh = Enemy->GetSkeletalMeshComponent())
	{
		const float Scale = (Preset.MeshScale > 0.0f ? Preset.MeshScale : 0.01f) * SizeScale;
		Mesh->SetRelativeLocation(FVector(0.0f, 0.0f, Preset.MeshOffsetZ * SizeScale));
		Mesh->SetRelativeScale3D(FVector(Scale, Scale, Scale));
		Mesh->SetRelativeRotation(FRotator(0.0f, Preset.MeshYaw, 0.0f));
		if (USkeletalMesh* SkeletalMesh = UAssetManager::GetAssetByPath<USkeletalMesh>(MeshPath))
			Mesh->SetSkeletalMesh(SkeletalMesh);
		else
			KRS_LOG(Warning, "[EnemySpawner] {}: cannot load skeletal mesh {}", GetName(), MeshPath);
		if (!AnimPath.empty() && !Mesh->SetAnimBlueprint(AnimPath))
			KRS_LOG(Warning, "[EnemySpawner] {}: cannot load anim blueprint {} ({})", GetName(), AnimPath,
				Mesh->GetAnimBlueprintError());
	}

	// SpawnActor(Lua)와 같은 순서: 스크립트 컴포넌트를 붙인 뒤 등록해야 BeginPlay에서 스크립트가 시작된다
	if (UScriptComponent* ScriptComponent = Cast<UScriptComponent>(
		Enemy->AddComponent(UScriptComponent::StaticClass(), FName("LuaScript"))))
	{
		ScriptComponent->SetScriptPath(Script);
	}

	World->FinishSpawningActor(Enemy);
	return Enemy;
}
