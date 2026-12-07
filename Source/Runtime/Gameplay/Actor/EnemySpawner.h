#pragma once

#include "GameFramework/Actor.h"
#include "Script/LuaActorRef.h"
#include "Collision/CollisionTypes.h"
#include "EnemySpawner.generated.h"

class USceneComponent;
class UBillboardComponent;
class UStaticMeshComponent;
class ACharacter;

// 스포너가 만들 적 종류. 메시·애님 블루프린트·Lua 두뇌 스크립트를 한 묶음으로 고른다 (EnemyArena.scene과 같은 설정).
// Custom은 아래 *Override 칸에 적은 경로만 쓴다.
UENUM()
enum class EEnemySpawnType : uint8
{
	MeleeToiletMech,
	MeleeSpider,
	MeleeWarrior,
	MeleeBull,          // BossBull 메시 + 일반 근접 두뇌(MeleeBull.lua). 크기는 ScaleMultiplier로 키운다
	RangedToiletMech,
	RangedMech,
	RangedDrone,
	Custom
};

// 플레이어가 ActivationRadius 안에 들어오면 SpawnInterval마다 적을 SpawnPerInterval마리씩,
// 모두 TotalSpawnCount마리가 될 때까지 만든다. 동시에 살아 있는 수는 MaxAlive를 넘지 않는다.
// 적 AI·체력·데미지는 붙는 Lua 스크립트(Content/Scripts/Enemy/*.lua, GAS)가 맡는다. 스포너는 생성만 한다.
// 만들어진 적은 "Enemy" 태그가 붙고, 죽으면 Lua가 "Enemy"를 떼므로 그때 살아 있는 수에서 빠진다.
// 오브젝트 풀링(bUsePooling): 죽은 적은 지우지 않고 CorpseTime 뒤에 숨겨 두었다가(스크립트 정지, 충돌·Tick 끔)
// 다음 생성 때 다시 쓴다. 다시 쓸 때는 위치를 옮기고 애님 블루프린트와 Lua 스크립트를 처음부터 다시 시작한다.
// 풀에 든 적은 "Pooled" 태그가 붙어 있어 Lua(EnemyCore)가 죽을 때 SetLifeSpan으로 지우지 않는다.
// PoolPrewarmCount만큼은 플레이 시작과 함께 숨긴 채 미리 만들어 풀에 넣어 둔다 (전투 중 첫 생성 끊김 방지).
// 거리 LOD: 플레이어에게서 LODDistance보다 먼 적은 Lua Tick과 애니메이션을 드물게 갱신한다 (쫓는 중이면 내비 경로 이동은 엔진이 매 프레임 하므로 계속 따라온다).
UCLASS()
class AEnemySpawner : public AActor
{
	GENERATED_BODY()

public:
	AEnemySpawner();

	virtual void BeginPlay() override;
	virtual void Tick(float DeltaTime) override;

	// 만들 적
	UPROPERTY(EditAnywhere)
	EEnemySpawnType EnemyType = EEnemySpawnType::MeleeToiletMech;
	// 켜면 한 마리씩 만들 때마다 MixChance 확률로 EnemyType 대신 MixEnemyType을 만든다 (근접·원거리를 섞어서 내보낼 때).
	// *Override 경로는 EnemyType으로 만들 때만 쓴다. MixEnemyType이 Custom이면 섞지 않는다
	UPROPERTY(EditAnywhere)
	bool bMixEnemyTypes = false;
	UPROPERTY(EditAnywhere)
	EEnemySpawnType MixEnemyType = EEnemySpawnType::RangedToiletMech;
	UPROPERTY(EditAnywhere, meta=(ClampMin=0.0, ClampMax=1.0, Delta=0.05))
	float MixChance = 0.5f;

	// 생성 주기 (초). 한 번에 SpawnPerInterval마리씩 만든다
	UPROPERTY(EditAnywhere, meta=(ClampMin=0.1, Delta=0.1))
	float SpawnInterval = 3.0f;
	// 주기마다 만들 수
	UPROPERTY(EditAnywhere, meta=(ClampMin=1, ClampMax=20))
	int32 SpawnPerInterval = 1;
	// 이 스포너가 만들 전체 수. 0이면 끝없이 만든다
	UPROPERTY(EditAnywhere, meta=(ClampMin=0, ClampMax=500))
	int32 TotalSpawnCount = 0;
	// 동시에 살아 있을 수 있는 최대 수. 0이면 제한 없음
	UPROPERTY(EditAnywhere, meta=(ClampMin=0, ClampMax=100))
	int32 MaxAlive = 3;

	// 플레이 시작과 함께 미리 만들어 둘 수. 거리·게임 값 조건과 MaxAlive를 보지 않고 바로 만든다.
	// TotalSpawnCount에 포함된다. 나머지는 아래 ActivationRadius 조건대로 주기마다 만든다
	UPROPERTY(EditAnywhere, meta=(ClampMin=0, ClampMax=100))
	int32 InitialSpawnCount = 0;

	// 플레이어가 이 거리(m, 수평) 안에 들어오면 생성을 시작한다. 0이면 플레이 시작과 함께 시작
	UPROPERTY(EditAnywhere, meta=(ClampMin=0.0, Delta=0.5))
	float ActivationRadius = 25.0f;
	// 비워 두지 않으면 GetGameValue(이 이름)가 1 이상이 될 때까지 기다린다 (ActivationRadius 조건과 함께).
	// 예: 점령이 끝나면 Lua에서 SetGameValue("DropZoneCaptured", 1)
	UPROPERTY(EditAnywhere)
	FString ActivationGameValue;
	// 활성화되는 순간(예: 점령 완료) MaxAlive와 상관없이 한꺼번에 만들 수. TotalSpawnCount에 포함된다.
	// 그 뒤로는 살아 있는 수가 MaxAlive 아래로 내려갈 때마다 주기대로 채운다
	UPROPERTY(EditAnywhere, meta=(ClampMin=0, ClampMax=100))
	int32 ActivationBurstCount = 0;
	// 켜면 만든 적이 처음부터 플레이어를 대상으로 삼아 끝까지 쫓는다 (적 액터에 "Hunt" 태그, Lua EnemyCore가 읽는다)
	UPROPERTY(EditAnywhere)
	bool bHuntPlayer = false;
	// 활성화된 뒤 첫 생성까지 기다리는 시간 (초)
	UPROPERTY(EditAnywhere, meta=(ClampMin=0.0, Delta=0.1))
	float FirstSpawnDelay = 0.5f;
	// 스포너 위치에서 이 반경(m) 안의 빈 바닥에 흩어서 만든다
	UPROPERTY(EditAnywhere, meta=(ClampMin=0.0, Delta=0.1))
	float SpawnRadius = 3.0f;
	// 켜면 적이 플레이어를 바라보는 방향으로 나온다. 끄면 스포너 화살표 방향
	UPROPERTY(EditAnywhere)
	bool bFacePlayerOnSpawn = true;
	// 켜면 플레이어가 ActivationRadius 밖으로 나가 있는 동안은 새로 만들지 않는다 (활성화된 뒤에도).
	// TotalSpawnCount = 0(끝없이)과 함께 쓰면 플레이어가 있는 구역에서만 계속 나온다
	UPROPERTY(EditAnywhere)
	bool bPauseWhenPlayerAway = true;
	// 켜면 플레이어가 스포너 위치를 지나간 뒤로는 더 만들지 않는다 (이미 나온 적은 그대로 둔다).
	// 플레이어가 ActivationRadius 안에 들어온 방향을 기억해 두고, 스포너를 지나 그 방향으로 PassDistance(m)만큼 더 가면 지나간 것으로 본다.
	// 지나가기 전에 구역을 벗어나면 다시 들어올 때 방향을 새로 잡는다
	UPROPERTY(EditAnywhere)
	bool bStopWhenPlayerPasses = true;
	UPROPERTY(EditAnywhere, meta=(ClampMin=0.0, Delta=0.5))
	float PassDistance = 2.0f;
	// 죽은 적을 지우지 않고 숨겨 두었다가 다시 쓴다
	UPROPERTY(EditAnywhere)
	bool bUsePooling = true;
	// 풀링할 때 시체(래그돌·사망 애니메이션)를 남겨 두는 시간 (초). 그 뒤 숨겨서 풀에 넣는다
	UPROPERTY(EditAnywhere, meta=(ClampMin=0.5, Delta=0.5))
	float CorpseTime = 2.0f;
	// 풀링할 때 플레이 시작과 함께 숨긴 채 미리 만들어 둘 수 (메시·애님 로드와 액터 생성을 전투 중이 아니라 시작할 때 한다).
	// -1이면 max(MaxAlive, ActivationBurstCount) - InitialSpawnCount (MaxAlive가 0이면 SpawnPerInterval 대신). 0이면 미리 만들지 않는다
	UPROPERTY(EditAnywhere, meta=(ClampMin=-1, ClampMax=100))
	int32 PoolPrewarmCount = -1;

	// 거리 LOD: 플레이어에게서 이 거리(m)보다 먼 적은 Lua AI를 LODScriptInterval초마다, 애니메이션을 LODAnimRate 프레임마다 갱신한다.
	// 0이면 끈다. 적의 loseRadius(근접 35, 원거리 40)보다 크게 둬야 쫓아오던 적의 움직임이 끊기지 않는다
	UPROPERTY(EditAnywhere, meta=(ClampMin=0.0, Delta=1.0))
	float LODDistance = 45.0f;
	UPROPERTY(EditAnywhere, meta=(ClampMin=0.0, ClampMax=1.0, Delta=0.05))
	float LODScriptInterval = 0.25f;
	UPROPERTY(EditAnywhere, meta=(ClampMin=1, ClampMax=10))
	int32 LODAnimRate = 4;

	// 적 크기 배율. 메시·캡슐을 함께 키운다 (Bull을 크게 쓸 때 등)
	UPROPERTY(EditAnywhere, meta=(ClampMin=0.3, ClampMax=4.0, Delta=0.05))
	float ScaleMultiplier = 1.0f;

	// 비워 두면 EnemyType 기본값을 쓴다. Custom이면 셋 다 채운다
	UPROPERTY(EditAnywhere)
	FString ScriptOverride;
	UPROPERTY(EditAnywhere)
	FString SkeletalMeshOverride;
	UPROPERTY(EditAnywhere)
	FString AnimBlueprintOverride;

	// 지금까지 만든 수 / 살아 있는 수 / 풀에서 쉬는 수 (디버그용, 플레이 중에만 의미 있음)
	int32 GetSpawnedCount() const { return SpawnedCount; }
	bool HasPlayerPassed() const { return bPlayerPassed; }
	int32 GetAliveCount() const;
	// 지금 Count마리를 MaxAlive·활성화 조건과 상관없이 한꺼번에 만들고, 그 뒤로는 더 만들지 않는다
	// (TotalSpawnCount = 지금까지 만든 수 + Count). 자리가 없어 못 만든 수는 평소 주기대로 채운다. 실제로 만든 수를 돌려준다.
	// Lua: spawner:SpawnRemainingNow(count) — 웨이브를 넘기기 위해 남은 적을 한 번에 내보낼 때 (DropZoneWaveGates)
	int32 SpawnRemainingNow(int32 Count);
	int32 GetPooledCount() const;

private:
	struct FEnemyPreset
	{
		const char* Script = "";
		const char* SkeletalMesh = "";
		const char* AnimBlueprint = "";
		float MeshScale = 0.01f;
		float MeshOffsetZ = -1.476f;
		float MeshYaw = 0.0f;      // 메시 정면이 +X가 아닐 때 돌리는 각도 (거미는 +Y가 정면이라 -90)
	};
	static const FEnemyPreset& GetPreset(EEnemySpawnType Type);

	// 풀 항목 상태. 충돌을 끄고 켜는 일과 위치를 옮기는 일은 서로 다른 프레임에 한다
	// (같은 프레임에 캡슐 충돌을 껐다 켜면서 bounds가 바뀌면 PhysX broad phase assert가 난다. ACharacter::StartRagdoll 참고)
	enum class EPoolState : uint8
	{
		Active,     // 살아서 움직이는 중 (Lua 실행 중)
		Corpse,     // 죽어서 시체로 남아 있는 중 (CorpseTime)
		Parking,    // 이번 프레임에 래그돌을 풀고 숨겼다. 다음 프레임에 캡슐 충돌을 끈다
		Parked,     // 풀에서 쉬는 중. 다시 쓸 수 있다
		Waking,     // 이번 프레임에 옮기고 보이게 했다. 다음 프레임에 충돌을 켜고 스크립트를 시작한다
	};
	struct FPooledEnemy
	{
		FLuaActorRef Ref;
		EEnemySpawnType Type = EEnemySpawnType::MeleeToiletMech; // 이 적을 만든 종류 (풀에서 같은 종류끼리만 다시 쓴다)
		EPoolState State = EPoolState::Active;
		float Timer = 0.0f;
		FCollisionResponseContainer MeshResponses;
		bool bMeshResponsesSaved = false;
		bool bLowDetail = false;    // 거리 LOD가 걸려 있는지
	};

	bool IsPlayerInRange() const;
	bool IsGameValueReady() const;
	void UpdatePassState();
	void SpawnBatch(int32 Count, bool bRespectMaxAlive);
	ACharacter* SpawnOne(EEnemySpawnType Type, const FVector& Location, const FRotator& Rotation, FPooledEnemy* ParkedEntry = nullptr);
	EEnemySpawnType PickEnemyType();
	void PrewarmPool();
	void UpdateLOD(FPooledEnemy& Entry, ACharacter* Enemy, const FVector* PlayerLocation);
	void SetLowDetail(FPooledEnemy& Entry, ACharacter* Enemy, bool bLowDetail);
	bool PickSpawnTransform(FVector& OutLocation, FRotator& OutRotation) const;
	bool FindSpawnLocation(FVector& OutLocation) const;
	bool ReuseFromPool(EEnemySpawnType Type, const FVector& Location, const FRotator& Rotation);
	void UpdatePool(float DeltaTime);
	void ParkEnemy(FPooledEnemy& Entry, ACharacter* Enemy);
	void FinishParking(ACharacter* Enemy);
	void FinishWaking(FPooledEnemy& Entry, ACharacter* Enemy);
	FString GetScriptPath(EEnemySpawnType Type) const;
	FString GetActiveTags() const;
	FString GetAnimBlueprintPath(EEnemySpawnType Type) const;

	USceneComponent* SceneRoot = nullptr;
	UBillboardComponent* BillboardComponent = nullptr;
	UStaticMeshComponent* ArrowComponent = nullptr;

	TArray<FPooledEnemy> Enemies;
	int32 SpawnedCount = 0;
	bool bActivated = false;
	bool bInitialSpawnDone = false;
	bool bPlayerPassed = false;
	bool bHasApproachDir = false;
	FVector ApproachDir;        // 플레이어가 다가온 방향 (수평, 단위 벡터)
	float SpawnTimer = 0.0f;
	float LODTimer = 0.0f;
	uint32 RandomState = 0;
};
