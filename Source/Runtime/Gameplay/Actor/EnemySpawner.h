#pragma once

#include "GameFramework/Actor.h"
#include "Script/LuaActorRef.h"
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

	// 생성 주기 (초). 한 번에 SpawnPerInterval마리씩 만든다
	UPROPERTY(EditAnywhere, meta=(ClampMin=0.1, Delta=0.1))
	float SpawnInterval = 3.0f;
	// 주기마다 만들 수
	UPROPERTY(EditAnywhere, meta=(ClampMin=1, ClampMax=20))
	int32 SpawnPerInterval = 1;
	// 이 스포너가 만들 전체 수. 0이면 끝없이 만든다
	UPROPERTY(EditAnywhere, meta=(ClampMin=0, ClampMax=500))
	int32 TotalSpawnCount = 5;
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
	// 활성화된 뒤 첫 생성까지 기다리는 시간 (초)
	UPROPERTY(EditAnywhere, meta=(ClampMin=0.0, Delta=0.1))
	float FirstSpawnDelay = 0.5f;
	// 스포너 위치에서 이 반경(m) 안의 빈 바닥에 흩어서 만든다
	UPROPERTY(EditAnywhere, meta=(ClampMin=0.0, Delta=0.1))
	float SpawnRadius = 3.0f;
	// 켜면 적이 플레이어를 바라보는 방향으로 나온다. 끄면 스포너 화살표 방향
	UPROPERTY(EditAnywhere)
	bool bFacePlayerOnSpawn = true;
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

	// 지금까지 만든 수 / 살아 있는 수 (디버그용, 플레이 중에만 의미 있음)
	int32 GetSpawnedCount() const { return SpawnedCount; }
	int32 GetAliveCount() const;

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

	bool IsPlayerInRange() const;
	bool IsGameValueReady() const;
	void SpawnBatch(int32 Count, bool bRespectMaxAlive);
	ACharacter* SpawnOne();
	bool FindSpawnLocation(FVector& OutLocation) const;
	void PruneDead();

	USceneComponent* SceneRoot = nullptr;
	UBillboardComponent* BillboardComponent = nullptr;
	UStaticMeshComponent* ArrowComponent = nullptr;

	TArray<FLuaActorRef> Alive;
	int32 SpawnedCount = 0;
	bool bActivated = false;
	bool bInitialSpawnDone = false;
	float SpawnTimer = 0.0f;
	uint32 RandomState = 0;
};
