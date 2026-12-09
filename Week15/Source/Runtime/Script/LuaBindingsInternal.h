#pragma once

#include <sol/sol.hpp>

class AActor;
class UWorld;
struct FLuaActorRef;
struct FLuaWidgetRef;

// LuaBindings.cpp 분할 파일들이 공유하는 내부 헬퍼 및 등록 함수
namespace LuaBindingsDetail
{
	AActor* OwnerFromEnv(sol::this_environment& ThisEnv);
	UWorld* WorldFromEnv(sol::this_environment& ThisEnv, const char* FuncName);
	void AddPendingDestroy(const FLuaActorRef& Ref);
	void TrackClickBinding(AActor* Owner, const FLuaWidgetRef& Button);
	void ReleaseAnimGraphBindings(AActor* Owner);

	void RegisterAudio(sol::state& Lua);
	void RegisterGameplay(sol::state& Lua);
	void RegisterWidget(sol::state& Lua);
	void RegisterMath(sol::state& Lua);
	void RegisterActor(sol::state& Lua);
	void RegisterComponent(sol::state& Lua);
	void RegisterInput(sol::state& Lua);
	void RegisterCoroutine(sol::state& Lua);
	void RegisterCameraAction(sol::state& Lua);
	void RegisterAnimation(sol::state& Lua);
	void RegisterZombie(sol::state& Lua);
	// LuaBindingsGameplay.cpp: 태그, 캐릭터 이동, SendMessage, 범위 탐색, 스폰, 수명, 데칼, require
	void RegisterGameplayActor(sol::state& Lua); // RegisterActor 다음에 불러야 한다 (Actor usertype에 멤버를 더한다)
	void RegisterGameplayWorld(sol::state& Lua);
	void FlushTimedDestroy(UWorld* World);
}
