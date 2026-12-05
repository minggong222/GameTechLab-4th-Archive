#pragma once

#include "ActorComponent.h"
#include "ScriptComponent.generated.h"

struct FLuaScriptInstance;

// Lua 스크립트 하나를 액터에 붙인다. 액터에 여러 개를 달 수 있고, 스크립트마다 environment가 따로다.
// 이 헤더에서 sol.hpp를 include하지 않도록 인스턴스는 포인터로 둔다.
UCLASS()
class UScriptComponent : public UActorComponent
{
	GENERATED_BODY()

public:
	UScriptComponent();
	virtual ~UScriptComponent() override;

	virtual void BeginPlay() override;
	virtual void EndPlay() override;
	virtual void TickComponent(float DeltaTime) override;

	const FString& GetScriptPath() const { return ScriptPath; }
	// 프로젝트 상대 경로로 정규화해서 저장한다. 플레이 중이면 스크립트를 바로 다시 시작한다.
	void SetScriptPath(const FString& InPath);

	// 함수가 없으면 무시한다.
	void CallScript(const char* Name, AActor* Other);
	bool TryCallScript(const char* Name, float X, float Y);
	// 실행 중인 스크립트 인스턴스. 시작 전이거나 경로가 비었으면 nullptr.
	FLuaScriptInstance* GetScriptInstance() const { return Instance; }

	// Lua Tick을 부르는 간격 (초). 0이면 매 프레임. 0보다 크면 그동안 모인 시간을 dt로 한 번에 넘긴다.
	// 저장하지 않는 런타임 값이다 (EnemySpawner가 플레이어에게서 먼 적을 느리게 돌리는 LOD에 쓴다).
	void SetTickInterval(float Seconds) { TickInterval = Seconds > 0.0f ? Seconds : 0.0f; }
	float GetTickInterval() const { return TickInterval; }

private:
	void StartScript();
	void StopScript();

	// "Content/Scripts/Foo.lua" 같은 프로젝트 상대 경로. 저장만 하고 프로퍼티 목록에는 내지 않는다.
	// 디테일 패널이 전용 입력란으로 SetScriptPath를 거쳐 바꾼다.
	UPROPERTY()
	FString ScriptPath;

	FLuaScriptInstance* Instance = nullptr;
	float TickInterval = 0.0f;
	float TickAccumulated = 0.0f;
};
