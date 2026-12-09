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
#include "Components/PathFollowingComponent.h"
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

	Enemies.Empty();
	SpawnedCount = 0;
	bActivated = false;
	bInitialSpawnDone = false;
	bPlayerPassed = false;
	bHasApproachDir = false;
	SpawnTimer = 0.0f;
	LODTimer = 0.0f;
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
		if (bUsePooling)
			PrewarmPool();
	}

	UpdatePool(DeltaTime);

	// 플레이어가 스포너를 지나간 뒤로는 더 만들지 않는다
	if (bStopWhenPlayerPasses && !bPlayerPassed)
		UpdatePassState();
	if (bPlayerPassed)
		return;

	const bool bUnlimited = TotalSpawnCount <= 0;
	if (!bUnlimited && SpawnedCount >= TotalSpawnCount)
		return;

	if (!bActivated)
	{
		if (!IsGameValueReady() || !IsPlayerInRange())
			return;
		bActivated = true;
		SpawnTimer = FirstSpawnDelay;
		if (ActivationBurstCount > 0)
		{
			KRS_LOG(Info, "[EnemySpawner] {}: activated, burst {}", GetName(), ActivationBurstCount);
			SpawnBatch(ActivationBurstCount, false);
		}
	}
	else if (bPauseWhenPlayerAway && !IsPlayerInRange())
	{
		return; // 플레이어가 구역을 떠나 있는 동안은 쉰다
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

void AEnemySpawner::UpdatePassState()
{
	const APawn* Player = GetWorld() ? GetWorld()->GetPlayerPawn() : nullptr;
	if (!Player)
		return;

	FVector Offset = Player->GetActorLocation() - GetActorLocation();
	Offset.Z = 0.0f;

	if (!IsPlayerInRange())
	{
		bHasApproachDir = false; // 지나가기 전에 구역을 벗어났다. 다시 들어올 때 방향을 새로 잡는다
		return;
	}

	if (!bHasApproachDir)
	{
		// 스포너 바로 위에서 방향을 잡으면 흔들리므로 조금 떨어져 있을 때만 잡는다
		const float Distance = Offset.Size();
		if (Distance <= PassDistance + 0.5f)
			return;
		ApproachDir = FVector(-Offset.X / Distance, -Offset.Y / Distance, 0.0f);
		bHasApproachDir = true;
		return;
	}

	const float Along = Offset.X * ApproachDir.X + Offset.Y * ApproachDir.Y;
	if (Along > PassDistance)
	{
		bPlayerPassed = true;
		KRS_LOG(Info, "[EnemySpawner] {}: player passed the spawner, spawning stopped.", GetName());
	}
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
	for (const FPooledEnemy& Entry : Enemies)
	{
		if (Entry.State == EPoolState::Active || Entry.State == EPoolState::Waking)
			++Count;
	}
	return Count;
}

int32 AEnemySpawner::SpawnRemainingNow(int32 Count)
{
	Count = std::max(0, Count);
	TotalSpawnCount = SpawnedCount + Count;
	bActivated = true; // 활성화 순간의 ActivationBurstCount를 따로 또 만들지 않게
	const int32 Before = SpawnedCount;
	SpawnBatch(Count, false);
	return SpawnedCount - Before;
}

int32 AEnemySpawner::GetPooledCount() const
{
	int32 Count = 0;
	for (const FPooledEnemy& Entry : Enemies)
	{
		if (Entry.State == EPoolState::Parked)
			++Count;
	}
	return Count;
}

void AEnemySpawner::SpawnBatch(int32 Count, bool bRespectMaxAlive)
{
	for (int32 Index = 0; Index < Count; ++Index)
	{
		if (TotalSpawnCount > 0 && SpawnedCount >= TotalSpawnCount)
			return;
		if (bRespectMaxAlive && MaxAlive > 0 && GetAliveCount() >= MaxAlive)
			return;

		FVector Location;
		FRotator Rotation;
		if (!PickSpawnTransform(Location, Rotation))
			return;

		const EEnemySpawnType Type = PickEnemyType();

		// 풀에서 쉬는 같은 종류의 적이 있으면 먼저 다시 쓴다
		if (bUsePooling && ReuseFromPool(Type, Location, Rotation))
		{
			++SpawnedCount;
			continue;
		}

		ACharacter* Enemy = SpawnOne(Type, Location, Rotation);
		if (!Enemy)
			return;
		FPooledEnemy Entry;
		Entry.Ref = FLuaActorRef::Make(Enemy);
		Entry.Type = Type;
		Entry.State = EPoolState::Active;
		Enemies.Add(Entry);
		++SpawnedCount;
	}
}

// 이번에 만들 종류. 섞기를 켜 두면 MixChance 확률로 MixEnemyType
EEnemySpawnType AEnemySpawner::PickEnemyType()
{
	if (!bMixEnemyTypes || MixEnemyType == EEnemySpawnType::Custom || MixChance <= 0.0f)
		return EnemyType;
	uint32 State = RandomState;
	State ^= State << 13;
	State ^= State >> 17;
	State ^= State << 5;
	RandomState = State;
	const float Roll = static_cast<float>(State & 0xFFFFFF) / static_cast<float>(0x1000000);
	return Roll < MixChance ? MixEnemyType : EnemyType;
}

// *Override 경로는 기본 종류(EnemyType)에만 쓴다
FString AEnemySpawner::GetScriptPath(EEnemySpawnType Type) const
{
	if (Type == EnemyType && !ScriptOverride.empty())
		return ScriptOverride;
	return FString(GetPreset(Type).Script);
}

// 살아 움직이는 적의 태그. "Hunt"는 Lua EnemyCore가 보고 처음부터 플레이어를 쫓는다
FString AEnemySpawner::GetActiveTags() const
{
	FString Tags = bUsePooling ? "Enemy, Pooled" : "Enemy";
	if (bHuntPlayer)
		Tags += ", Hunt";
	return Tags;
}

FString AEnemySpawner::GetAnimBlueprintPath(EEnemySpawnType Type) const
{
	if (Type == EnemyType && !AnimBlueprintOverride.empty())
		return AnimBlueprintOverride;
	return FString(GetPreset(Type).AnimBlueprint);
}

bool AEnemySpawner::PickSpawnTransform(FVector& OutLocation, FRotator& OutRotation) const
{
	if (!FindSpawnLocation(OutLocation))
	{
		KRS_LOG(Warning, "[EnemySpawner] {}: no free floor near the spawner, retrying next interval.", GetName());
		return false;
	}

	OutRotation = FRotator(0.0f, GetActorRotation().Yaw, 0.0f);
	if (bFacePlayerOnSpawn)
	{
		if (const APawn* Player = GetWorld()->GetPlayerPawn())
		{
			const FVector ToPlayer = Player->GetActorLocation() - OutLocation;
			if (ToPlayer.X * ToPlayer.X + ToPlayer.Y * ToPlayer.Y > 0.01f)
				OutRotation.Yaw = std::atan2(ToPlayer.Y, ToPlayer.X) * 180.0f / PiValue;
		}
	}
	return true;
}

// ---------- 오브젝트 풀 ----------

void AEnemySpawner::UpdatePool(float DeltaTime)
{
	// 거리 LOD는 0.25초마다 다시 정한다
	bool bUpdateLOD = false;
	FVector PlayerLocation;
	const FVector* PlayerLocationPtr = nullptr;
	LODTimer -= DeltaTime;
	if (LODTimer <= 0.0f)
	{
		LODTimer = 0.25f;
		bUpdateLOD = true;
		if (const APawn* Player = GetWorld()->GetPlayerPawn())
		{
			PlayerLocation = Player->GetActorLocation();
			PlayerLocationPtr = &PlayerLocation;
		}
	}

	for (int32 Index = Enemies.Num() - 1; Index >= 0; --Index)
	{
		FPooledEnemy& Entry = Enemies[Index];
		ACharacter* Enemy = Cast<ACharacter>(Entry.Ref.Get());
		if (!Enemy)
		{
			Enemies.RemoveAt(Index); // 다른 곳에서 지워졌다
			continue;
		}

		switch (Entry.State)
		{
		case EPoolState::Active:
			// Lua가 죽을 때 "Enemy"를 떼고 "Dead"를 붙인다
			if (Enemy->HasTag("Dead") || !Enemy->HasTag("Enemy"))
			{
				if (!bUsePooling)
				{
					Enemies.RemoveAt(Index); // 풀링을 안 하면 Lua의 SetLifeSpan이 지운다
					continue;
				}
				Entry.State = EPoolState::Corpse;
				Entry.Timer = CorpseTime;
			}
			if (bUpdateLOD)
				UpdateLOD(Entry, Enemy, PlayerLocationPtr);
			break;
		case EPoolState::Corpse:
			if (bUpdateLOD)
				UpdateLOD(Entry, Enemy, PlayerLocationPtr);
			Entry.Timer -= DeltaTime;
			if (Entry.Timer <= 0.0f)
				ParkEnemy(Entry, Enemy);
			break;
		case EPoolState::Parking:
			FinishParking(Enemy);
			Entry.State = EPoolState::Parked;
			break;
		case EPoolState::Waking:
			FinishWaking(Entry, Enemy);
			Entry.State = EPoolState::Active;
			break;
		case EPoolState::Parked:
			break;
		}
	}
}

// 1단계: 스크립트를 멈추고, 래그돌을 풀고, 숨기고, Tick과 메시 충돌 응답을 끈다
void AEnemySpawner::ParkEnemy(FPooledEnemy& Entry, ACharacter* Enemy)
{
	if (UScriptComponent* Script = Cast<UScriptComponent>(Enemy->FindComponentByName(FName("LuaScript"))))
		Script->SetScriptPath(FString()); // EndPlay를 부르고 인스턴스를 지운다

	Enemy->StopRagdoll(); // 캡슐 충돌·이동 Tick을 되돌린다 (캡슐은 다음 프레임에 끈다)

	if (UCharacterMovementComponent* Movement = Enemy->GetCharacterMovement())
	{
		Movement->StopMovementImmediately();
		Movement->SetComponentTickEnabled(false);
	}
	if (USkeletalMeshComponent* Mesh = Enemy->GetSkeletalMeshComponent())
	{
		if (!Entry.bMeshResponsesSaved)
		{
			Entry.MeshResponses = Mesh->GetCollisionResponseToChannels();
			Entry.bMeshResponsesSaved = true;
		}
		// 뼈 바디가 숨은 채 총알·적에 맞지 않게 모든 채널을 무시한다
		Mesh->SetCollisionResponseToAllChannels(ECollisionResponse::Ignore);
		Mesh->SetComponentTickEnabled(false);
	}
	if (USceneComponent* Root = Enemy->GetRootComponent())
		Root->SetHiddenInGame(true, true);

	Enemy->SetTags("Pooled");
	Entry.State = EPoolState::Parking;
}

// 2단계 (다음 프레임): 캡슐 충돌을 끈다. 미리 만든 적은 BeginPlay가 끝난 이 때 Tick을 끈다
void AEnemySpawner::FinishParking(ACharacter* Enemy)
{
	if (UCharacterMovementComponent* Movement = Enemy->GetCharacterMovement())
		Movement->SetComponentTickEnabled(false);
	if (USkeletalMeshComponent* Mesh = Enemy->GetSkeletalMeshComponent())
		Mesh->SetComponentTickEnabled(false);

	if (UCapsuleComponent* Capsule = Enemy->GetCapsuleComponent())
	{
		Capsule->bGenerateOverlapEvents = false;
		Capsule->SetCollisionEnabled(ECollisionEnabled::NoCollision);
	}
}

// 다시 쓰기 1단계: 충돌이 꺼진 채로 옮기고, 애님을 처음부터 다시 만들고, 보이게 한다
bool AEnemySpawner::ReuseFromPool(EEnemySpawnType Type, const FVector& Location, const FRotator& Rotation)
{
	for (FPooledEnemy& Entry : Enemies)
	{
		if (Entry.State != EPoolState::Parked || Entry.Type != Type)
			continue;
		ACharacter* Enemy = Cast<ACharacter>(Entry.Ref.Get());
		if (!Enemy)
			continue;

		if (USceneComponent* Root = Enemy->GetRootComponent())
			Root->SetWorldLocationAndRotation(Location, Rotation, false, ETeleportType::TeleportPhysics);

		if (USkeletalMeshComponent* Mesh = Enemy->GetSkeletalMeshComponent())
		{
			// 사망 상태에 멈춘 상태 머신을 새로 만든다
			const FString AnimPath = GetAnimBlueprintPath(Entry.Type);
			if (!AnimPath.empty() && !Mesh->SetAnimBlueprint(AnimPath))
				KRS_LOG(Warning, "[EnemySpawner] {}: cannot reload anim blueprint {} ({})", GetName(), AnimPath,
					Mesh->GetAnimBlueprintError());
			Mesh->SetComponentTickEnabled(true);
		}
		if (UCharacterMovementComponent* Movement = Enemy->GetCharacterMovement())
		{
			Movement->StopMovementImmediately();
			Movement->SetComponentTickEnabled(true);
		}
		if (USceneComponent* Root = Enemy->GetRootComponent())
			Root->SetHiddenInGame(false, true);

		Entry.State = EPoolState::Waking;
		return true;
	}
	return false;
}

// 다시 쓰기 2단계 (다음 프레임): 충돌을 켜고 Lua 스크립트를 처음부터 시작한다 (BeginPlay → Core.Setup)
void AEnemySpawner::FinishWaking(FPooledEnemy& Entry, ACharacter* Enemy)
{
	if (UCapsuleComponent* Capsule = Enemy->GetCapsuleComponent())
	{
		Capsule->SetCollisionEnabled(ECollisionEnabled::QueryAndPhysics);
		Capsule->bGenerateOverlapEvents = true;
		// 죽을 때 Lua SetBlocksPawns(false)로 끈 것을 되돌린다 (적끼리는 계속 Destructible Ignore)
		Capsule->SetCollisionResponseToChannel(ECollisionChannel::Pawn, ECollisionResponse::Block);
		Capsule->SetCollisionResponseToChannel(ECollisionChannel::Destructible, ECollisionResponse::Ignore);
	}
	if (USkeletalMeshComponent* Mesh = Enemy->GetSkeletalMeshComponent())
	{
		Mesh->ResetPreviewDissolve();
		if (Entry.bMeshResponsesSaved)
			Mesh->SetCollisionResponseToChannels(Entry.MeshResponses);
	}

	SetLowDetail(Entry, Enemy, false); // 다음 LOD 갱신 때 거리로 다시 정한다
	Enemy->SetTags(GetActiveTags());
	if (UScriptComponent* Script = Cast<UScriptComponent>(Enemy->FindComponentByName(FName("LuaScript"))))
		Script->SetScriptPath(GetScriptPath(Entry.Type));
}

void AEnemySpawner::PrewarmPool()
{
	int32 Count = PoolPrewarmCount;
	if (Count < 0)
		Count = std::max(MaxAlive > 0 ? MaxAlive : SpawnPerInterval, ActivationBurstCount) - InitialSpawnCount;
	if (TotalSpawnCount > 0)
		Count = std::min(Count, TotalSpawnCount - SpawnedCount);

	const FRotator Rotation(0.0f, GetActorRotation().Yaw, 0.0f);
	for (int32 Index = 0; Index < Count; ++Index)
	{
		FPooledEnemy Entry;
		Entry.Type = PickEnemyType(); // 섞을 때는 미리 만드는 적도 비율대로 나눈다 (모자라는 종류는 그때 새로 만든다)
		ACharacter* Enemy = SpawnOne(Entry.Type, GetActorLocation(), Rotation, &Entry);
		if (!Enemy)
			return;
		Entry.Ref = FLuaActorRef::Make(Enemy);
		Entry.State = EPoolState::Parking; // 다음 프레임 FinishParking이 Tick을 끄고 Parked가 된다
		Enemies.Add(Entry);
	}
}

// ---------- 거리 LOD ----------

void AEnemySpawner::UpdateLOD(FPooledEnemy& Entry, ACharacter* Enemy, const FVector* PlayerLocation)
{
	bool bLowDetail = false;
	if (LODDistance > 0.0f && PlayerLocation)
		bLowDetail = (Enemy->GetActorLocation() - *PlayerLocation).SizeSquared() > LODDistance * LODDistance;
	if (bLowDetail != Entry.bLowDetail)
		SetLowDetail(Entry, Enemy, bLowDetail);
}

void AEnemySpawner::SetLowDetail(FPooledEnemy& Entry, ACharacter* Enemy, bool bLowDetail)
{
	Entry.bLowDetail = bLowDetail;
	if (UScriptComponent* Script = Cast<UScriptComponent>(Enemy->FindComponentByName(FName("LuaScript"))))
		Script->SetTickInterval(bLowDetail ? LODScriptInterval : 0.0f);
	if (USkeletalMeshComponent* Mesh = Enemy->GetSkeletalMeshComponent())
		Mesh->SetAnimUpdateRate(bLowDetail ? LODAnimRate : 1);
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

// ParkedEntry를 주면 풀에 넣을 적을 숨긴 채 만든다 (충돌·스크립트 없이). 꺼 둔 메시 충돌 응답을 거기에 저장한다
ACharacter* AEnemySpawner::SpawnOne(EEnemySpawnType Type, const FVector& Location, const FRotator& Rotation, FPooledEnemy* ParkedEntry)
{
	const bool bParked = ParkedEntry != nullptr;
	UWorld* World = GetWorld();
	const FEnemyPreset& Preset = GetPreset(Type);
	const FString Script = GetScriptPath(Type);
	const FString MeshPath = (Type == EnemyType && !SkeletalMeshOverride.empty()) ? SkeletalMeshOverride : FString(Preset.SkeletalMesh);
	const FString AnimPath = GetAnimBlueprintPath(Type);
	if (Script.empty() || MeshPath.empty())
	{
		KRS_LOG(Warning, "[EnemySpawner] {}: script or skeletal mesh is empty (EnemyType Custom needs the override paths).",
			GetName());
		return nullptr;
	}

	const FTransform Transform(Rotation, Location);
	ACharacter* Enemy = Cast<ACharacter>(World->SpawnActorDeferred(ACharacter::StaticClass(), NAME_None, &Transform));
	if (!Enemy)
		return nullptr;

	const float SizeScale = std::max(0.3f, ScaleMultiplier);
	Enemy->SetTags(bParked ? FString("Pooled") : GetActiveTags());
	Enemy->bUseControllerRotationYaw = false;
	Enemy->bUseControllerRotationPitch = false;
	Enemy->bUseControllerRotationRoll = false;

	if (UCapsuleComponent* Capsule = Enemy->GetCapsuleComponent())
	{
		Capsule->CapsuleHalfHeight = EnemyCapsuleHalfHeight * SizeScale;
		Capsule->CapsuleRadius = EnemyCapsuleRadius * SizeScale;
		Capsule->bGenerateOverlapEvents = !bParked;
		if (bParked)
			Capsule->SetCollisionEnabled(ECollisionEnabled::NoCollision);
		// 적끼리 캡슐이 서로 막으면 좁은 통로에서 꽉 낀다. 쓰지 않던 Destructible 채널을 '스포너 적' 타입으로 쓰고
		// 서로 무시한다. 플레이어·벽·총알(Weapon)·스폰 검사(Pawn 채널)에는 그대로 막힌다. 간격은 Lua 분리 조향이 맡는다
		Capsule->SetCollisionObjectType(ECollisionChannel::Destructible);
		Capsule->SetCollisionResponseToChannel(ECollisionChannel::Destructible, ECollisionResponse::Ignore);
	}

	if (UCharacterMovementComponent* Movement = Enemy->GetCharacterMovement())
	{
		Movement->bOrientRotationToMovement = true;
		Movement->RotationRate = FRotator(0.0f, 360.0f, 0.0f);
		Movement->MaxWalkSpeed = 380.0f; // Lua 두뇌가 MoveSpeed 어트리뷰트로 다시 덮는다
		// EnemyArena.scene의 적들과 같은 PhysX 지면 이동. 이걸 꺼 두면 내비 에이전트가 계단 높이 0·경사 44.8도로 잡혀
		// MaxStepHeight가 0보다 큰 내비메시 프리셋(Zombie 0.15m)에 맞지 않아 경로 이동이 안 된다 (NoCompatiblePreset)
		Movement->bUsePhysXGroundMovement = true;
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
		// 다른 적의 캡슐 이동 스윕이 이 적의 뼈 바디에 걸리지 않게 한다 (CharacterMesh는 이미 Pawn을 무시한다)
		Mesh->SetCollisionResponseToChannel(ECollisionChannel::Destructible, ECollisionResponse::Ignore);
		if (bParked)
		{
			ParkedEntry->MeshResponses = Mesh->GetCollisionResponseToChannels();
			ParkedEntry->bMeshResponsesSaved = true;
			Mesh->SetCollisionResponseToAllChannels(ECollisionResponse::Ignore);
		}
	}

	// 내비메시 경로 이동(Lua MoveToLocation)에 필요하다. 없으면 MoveToLocation이 바로 QueryFailed를 돌려준다.
	// EnemyArena.scene의 적들처럼 기본값(AutoMatch, 캡슐 크기로 프리셋 선택)을 쓴다
	Enemy->AddComponent(UPathFollowingComponent::StaticClass(), FName("PathFollowing"));

	// SpawnActor(Lua)와 같은 순서: 스크립트 컴포넌트를 붙인 뒤 등록해야 BeginPlay에서 스크립트가 시작된다
	if (UScriptComponent* ScriptComponent = Cast<UScriptComponent>(
		Enemy->AddComponent(UScriptComponent::StaticClass(), FName("LuaScript"))))
	{
		if (!bParked)
			ScriptComponent->SetScriptPath(Script); // 풀에 넣을 적은 다시 쓸 때 FinishWaking이 시작한다
	}

	World->FinishSpawningActor(Enemy);
	if (bParked)
	{
		if (UCharacterMovementComponent* Movement = Enemy->GetCharacterMovement())
			Movement->SetComponentTickEnabled(false);
		if (USkeletalMeshComponent* Mesh = Enemy->GetSkeletalMeshComponent())
			Mesh->SetComponentTickEnabled(false);
		if (USceneComponent* Root = Enemy->GetRootComponent())
			Root->SetHiddenInGame(true, true);
	}
	return Enemy;
}
