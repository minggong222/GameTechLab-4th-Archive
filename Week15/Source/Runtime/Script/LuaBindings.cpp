#include "EnginePCH.h"
#include "LuaBindings.h"
#include "LuaBindingsInternal.h"

#include "GameFramework/Actor.h"
#include "GameFramework/Pawn.h"
#include "Script/LuaActorRef.h"
#include "Script/LuaScriptInstance.h"
#include "Script/LuaWidgetRef.h"
#include "Script/CoroutineScheduler.h"
#include "Engine/World.h"
#include "Engine/GameplayStatics.h"
#include "Engine/GameInstance.h"
#include "UI/UserWidget.h"
#include "UI/Button.h"
#include "UI/TextBlock.h"
#include "UI/ProgressBar.h"
#include "UI/Image.h"
#include "Engine/Engine.h"
#include "Audio/AudioDevice.h"
#include "Asset/AssetManager.h"
#include "Audio/SoundWave.h"
#include "GameFramework/PlayerController.h"
#include "Input/MouseCapture.h"
#include <cmath>
#include <fstream>
#include <filesystem>
#include "Core/Misc/Paths.h"

namespace
{
	struct FLuaClickBinding { AActor* Owner; FLuaWidgetRef Button; };
	TArray<FLuaClickBinding> ClickBindings;
	TArray<FLuaActorRef> PendingDestroies;
}

namespace LuaBindingsDetail
{
	AActor* OwnerFromEnv(sol::this_environment& ThisEnv)
	{
		if (!ThisEnv)
			return nullptr;

		sol::environment& Env = ThisEnv;
		sol::optional<FLuaActorRef> Ref = Env["obj"];
		return Ref
			? Ref->Get()
			: nullptr;
	}

	UWorld* WorldFromEnv(sol::this_environment& ThisEnv, const char* FuncName)
	{
		AActor* Owner = OwnerFromEnv(ThisEnv);
		UWorld* World = Owner ? Owner->GetWorld() : nullptr;
		if (!World && ThisEnv)
		{
			sol::environment& Env = ThisEnv;
			World = FLuaScriptInstance::GetEndPlayWorld(Env);
		}
		if (!World)
			throw sol::error(FString(FuncName) + " must be called from an actor script.");
		return World;
	}

	void AddPendingDestroy(const FLuaActorRef& Ref)
	{
		PendingDestroies.Add(Ref);
	}

	void TrackClickBinding(AActor* Owner, const FLuaWidgetRef& Button)
	{
		ClickBindings.Add({ Owner, Button });
	}

	void RegisterAudio(sol::state& Lua)
	{
		Lua.set_function("GetDialogueMixState", [](sol::this_environment Env)
		{
			auto* World = WorldFromEnv(Env, "GetDialogueMixState");
			auto* Device = GEngine ? GEngine->GetMainAudioDevice() : nullptr;
			return std::make_tuple(Device && Device->IsDialoguePlaying(World), Device ? Device->GetDialogueDuckGain(World) : 1.0f);
		});
		Lua.set_function("PlaySound2D", [](sol::this_environment ThisEnv, const FString& Path,
			sol::optional<float> Volume, sol::optional<float> Pitch, sol::optional<bool> IgnoreDialogueDucking)
			{
				if (USoundWave* Sound = UAssetManager::Get().LoadSound(Path))
					UGameplayStatics::PlaySound2D(WorldFromEnv(ThisEnv, "PlaySound2D"), Sound,
						Volume.value_or(1.0f), Pitch.value_or(1.0f), 0.0f, true, IgnoreDialogueDucking.value_or(false));
			});

		Lua.set_function("PlaySoundAtLocation", [](sol::this_environment ThisEnv, const FString& Path,
			const FVector& Location, sol::optional<float> Volume, sol::optional<float> Pitch)
			{
				if (USoundWave* Sound = UAssetManager::Get().LoadSound(Path))
					UGameplayStatics::PlaySoundAtLocation(WorldFromEnv(ThisEnv, "PlaySoundAtLocation"), Sound,
						Location, Volume.value_or(1.0f), Pitch.value_or(1.0f));
			});
	}

	void RegisterGameplay(sol::state& Lua)
	{
		// 실제 전환은 다음 Tick 시작. 호출한 뒤의 코드도 이번 프레임에는 그대로 실행된다.
		Lua.set_function("OpenLevel", [](sol::this_environment ThisEnv, const FString& LevelName) {
			UGameplayStatics::OpenLevel(WorldFromEnv(ThisEnv, "OpenLevel"), LevelName);
			});
		// 마우스 모드
		Lua.new_enum(
			"PlayerMouseMode",
			"Default", EPlayerMouseMode::Default,
			"RightDragLook", EPlayerMouseMode::RightDragLook);

		Lua.set_function(
			"SetPlayerMouseMode",
			[](sol::this_environment Env, EPlayerMouseMode Mode) -> bool
			{
				if (Mode != EPlayerMouseMode::Default &&
					Mode != EPlayerMouseMode::RightDragLook)
				{
					return false;
				}

				AActor* Owner = OwnerFromEnv(Env);
				UWorld* World = Owner ? Owner->GetWorld() : nullptr;
				if (!World || !World->IsGameWorld())
					return false;

				APlayerController* PC = World->GetPlayerController();
				if (!PC || PC->GetPawn() != Owner)
					return false;

				PC->SetPlayerMouseMode(Mode);
				return true;
			});
		// 커서 잠금 모드
		Lua.new_enum("CursorMode", "Free", ECursorMode::Free, "Locked", ECursorMode::Locked);
		Lua.set_function("SetCursorMode", [](sol::this_environment ThisEnv, ECursorMode Mode) {
			if (UWorld* World = WorldFromEnv(ThisEnv, "SetCursorMode"))
				if (APlayerController* PlayerController = World->GetPlayerController())
					PlayerController->SetCursorMode(Mode);
			});
		Lua.set_function("GetCursorMode", [](sol::this_environment ThisEnv) {
			UWorld* World = WorldFromEnv(ThisEnv, "GetCursorMode");
			APlayerController* PlayerController = World ? World->GetPlayerController() : nullptr;
			return PlayerController ? PlayerController->GetCursorMode() : ECursorMode::Free;
			});
		// 일시정지: 월드 Tick(액터·코루틴·물리)이 멈춘다. UI 클릭과 OnMenuKey는 계속 들어온다.
		Lua.set_function("SetGamePaused", [](sol::this_environment ThisEnv, bool bPaused) {
			if (UWorld* World = WorldFromEnv(ThisEnv, "SetGamePaused"))
				World->SetPaused(bPaused);
			});
		Lua.set_function("IsGamePaused", [](sol::this_environment ThisEnv) {
			UWorld* World = WorldFromEnv(ThisEnv, "IsGamePaused");
			return World && World->IsPaused();
			});
		// 스코어보드 저장 파일 (Saved/Scoreboard.txt). Lua에는 io가 없어서 고정 경로 하나만 읽고 쓴다.
		Lua.set_function("LoadScoreboard", []() -> std::string {
			std::ifstream File(FPaths::ProjectSavedDir() / "Scoreboard.txt", std::ios::binary);
			if (!File) return {};
			return std::string((std::istreambuf_iterator<char>(File)), std::istreambuf_iterator<char>());
			});
		Lua.set_function("SaveScoreboard", [](const std::string& Text) {
			std::error_code Error;
			std::filesystem::create_directories(FPaths::ProjectSavedDir(), Error);
			std::ofstream File(FPaths::ProjectSavedDir() / "Scoreboard.txt", std::ios::binary | std::ios::trunc);
			if (!File) return false;
			File << Text;
			return bool(File);
			});
		// 게임 종료. PIE에서는 플레이만 끝낸다.
		Lua.set_function("QuitGame", [](sol::this_environment ThisEnv) {
			if (GEngine) GEngine->RequestQuitGame(WorldFromEnv(ThisEnv, "QuitGame"));
			});
		// 설정 메뉴용. 마우스 감도 배율(1 = 기본)과 전체 볼륨(0~1)은 프로세스 전체에 적용된다.
		Lua.set_function("SetMouseSensitivityScale", [](float Scale) {
			return APlayerController::SetMouseSensitivityScale(Scale);
			});
		Lua.set_function("GetMouseSensitivityScale", []() { return APlayerController::GetMouseSensitivityScale(); });
		Lua.set_function("ResetMouseSensitivityScale", []() { return APlayerController::ResetMouseSensitivityScale(); });
		// UI는 이 값을 슬라이더/증감 버튼의 범위·기본값·표시값으로 사용한다.
		// SetMouseSensitivityScale은 연속 값을 허용한다. Step은 버튼 증감 권장 간격이다.
		Lua.set_function("GetMouseSensitivitySettings", [](sol::this_state State) {
			sol::state_view LuaState(State);
			sol::table Settings = LuaState.create_table();
			Settings["Value"] = APlayerController::GetMouseSensitivityScale();
			Settings["Min"] = APlayerController::MinMouseSensitivityScale;
			Settings["Max"] = APlayerController::MaxMouseSensitivityScale;
			Settings["Default"] = APlayerController::DefaultMouseSensitivityScale;
			Settings["Step"] = APlayerController::MouseSensitivityScaleStep;
			return Settings;
			});
		Lua.set_function("SetMasterVolume", [](float Volume) {
			if (FAudioDevice* Device = GEngine ? GEngine->GetMainAudioDevice() : nullptr)
				Device->SetTransientPrimaryVolume(std::clamp(Volume, 0.0f, 1.0f));
			});
		Lua.set_function("GetMasterVolume", []() {
			FAudioDevice* Device = GEngine ? GEngine->GetMainAudioDevice() : nullptr;
			return Device ? Device->GetTransientPrimaryVolume() : 1.0f;
			});
		Lua.set_function("SetGameValue", [](sol::this_environment ThisEnv, const FString& Key, double Value) {
			if (UGameInstance* GameInstance = UGameplayStatics::GetGameInstance(WorldFromEnv(ThisEnv, "SetGameValue")))
				GameInstance->SetValue(Key, Value);
			});
		Lua.set_function("GetGameValue", [](sol::this_environment ThisEnv, const FString& Key, sol::optional<double> Default) {
			const double Fallback = Default.value_or(0.0);
			UGameInstance* GameInstance = UGameplayStatics::GetGameInstance(WorldFromEnv(ThisEnv, "GetGameValue"));
			return GameInstance ? GameInstance->GetValue(Key, Fallback) : Fallback;
			});
	}

	void RegisterWidget(sol::state& Lua)
	{
		Lua.new_usertype<FLuaWidgetRef>("Widget", sol::no_constructor,
			"IsValid", [](const FLuaWidgetRef& R) { return R.Get() != nullptr; },
			"Name", sol::property([](const FLuaWidgetRef& R) { return DerefWidget<UWidget>(R).WidgetName; }),
			"SetOffsets", [](const FLuaWidgetRef& R, float X, float Y, float Width, float Height)
			{
				if (!std::isfinite(X) || !std::isfinite(Y) || !std::isfinite(Width) || !std::isfinite(Height)
					|| Width < 0.0f || Height < 0.0f)
					throw sol::error("SetOffsets: expected finite position and non-negative size.");
				DerefWidget<UWidget>(R).Offsets = FVector4(X, Y, Width, Height);
			},
			"Visible", sol::property(
				[](const FLuaWidgetRef& R) { return DerefWidget<UWidget>(R).IsVisible(); },
				[](const FLuaWidgetRef& R, bool b) { DerefWidget<UWidget>(R).Visibility = b ? 0 : 1; }),
			"Find", [](const FLuaWidgetRef& R, const std::string& Name) -> sol::optional<FLuaWidgetRef>
			{
				UWidget* Found = DerefWidget<UUserWidget>(R).FindWidget(Name);
				return Found ? sol::optional(FLuaWidgetRef::Make(Found)) : sol::nullopt;
			},
			"AddToViewport", [](const FLuaWidgetRef& R, sol::optional<int> Z) { DerefWidget<UUserWidget>(R).AddToViewport(Z.value_or(0)); },
			"RemoveFromViewport", [](const FLuaWidgetRef& R) { DerefWidget<UUserWidget>(R).RemoveFromViewport(); },
			"Destroy", [](const FLuaWidgetRef& R) { DerefWidget<UUserWidget>(R).Destroy(); },
			"BindTick", [](sol::this_environment Env, const FLuaWidgetRef& R, sol::protected_function Fn)
			{
				AActor* Owner = OwnerFromEnv(Env);
				if (!Owner) throw sol::error("BindTick needs an Actor script context.");
				const FLuaActorRef OwnerRef = FLuaActorRef::Make(Owner);
				DerefWidget<UUserWidget>(R).OnTick = [OwnerRef, Fn](float DeltaTime)
				{
					if (!OwnerRef.Get()) return;
					sol::protected_function_result Result = Fn(DeltaTime);
					if (!Result.valid())
					{
						sol::error Err = Result;
						KRS_LOG(Error, "[Lua] Widget Tick: {}", Err.what());
					}
				};
				TrackClickBinding(Owner, R);
			},
			"SetText", [](const FLuaWidgetRef& R, const std::string& T) { DerefWidget<UTextBlock>(R).SetText(T); },
			// TextBlock 글자색 (0~1)
			"SetTextColor", [](const FLuaWidgetRef& R, float Red, float Green, float Blue, sol::optional<float> Alpha)
				{ DerefWidget<UTextBlock>(R).ColorAndOpacity = FLinearColor(Red, Green, Blue, Alpha.value_or(1.0f)); },
			// ProgressBar 채움 비율 (0~1로 잘린다)과 채움 색
			"SetPercent", [](const FLuaWidgetRef& R, float Percent) { DerefWidget<UProgressBar>(R).SetPercent(Percent); },
			"SetFillColor", [](const FLuaWidgetRef& R, float Red, float Green, float Blue, sol::optional<float> Alpha)
				{ DerefWidget<UProgressBar>(R).SetFillColorAndOpacity(FLinearColor(Red, Green, Blue, Alpha.value_or(1.0f))); },
			// 0 보임, 1 숨김, 2 접힘, 3 보이지만 클릭 통과
			"Visibility", sol::property(
				[](const FLuaWidgetRef& R) { return DerefWidget<UWidget>(R).Visibility; },
				[](const FLuaWidgetRef& R, int V) { DerefWidget<UWidget>(R).Visibility = std::clamp(V, 0, 3); }),
			"Opacity", sol::property(
				[](const FLuaWidgetRef& R) { return DerefWidget<UWidget>(R).RenderOpacity; },
				[](const FLuaWidgetRef& R, float V) { DerefWidget<UWidget>(R).RenderOpacity = std::clamp(V, 0.0f, 1.0f); }),
			"SetImageColor", [](const FLuaWidgetRef& R, float Red, float Green, float Blue, sol::optional<float> Alpha)
				{ DerefWidget<UImage>(R).ColorAndOpacity = FLinearColor(Red, Green, Blue, Alpha.value_or(1.0f)); },
			// 버튼에 마우스가 올라오고 나갈 때 (메뉴 강조용)
			"BindHover", [](sol::this_environment Env, const FLuaWidgetRef& R, sol::protected_function Enter, sol::variadic_args Rest)
			{
				AActor* Owner = OwnerFromEnv(Env);
				if (!Owner) throw sol::error("BindHover needs an Actor script context.");
				UButton& Button = DerefWidget<UButton>(R);
				const FLuaActorRef OwnerRef = FLuaActorRef::Make(Owner);
				auto Wrap = [OwnerRef](sol::protected_function Fn) -> std::function<void()>
				{
					return [OwnerRef, Fn]
						{
							if (!OwnerRef.Get()) return;
							sol::protected_function_result Result = Fn();
							if (!Result.valid())
							{
								sol::error Err = Result;
								KRS_LOG(Error, "[Lua] OnHovered: {}", Err.what());
							}
						};
				};
				Button.OnHovered = Wrap(Enter);
				// 나가기 콜백은 선택. 빠진 인자를 optional/object로 받으면 엉뚱한 스택 값을 잡아 variadic으로 확인한다.
				const bool bHasLeave = Rest.size() > 0 && Rest[0].get_type() == sol::type::function;
				Button.OnUnhovered = bHasLeave ? Wrap(Rest[0].as<sol::protected_function>()) : std::function<void()>();
				TrackClickBinding(Owner, R);
			},
			"BindClick", [](sol::this_environment Env, const FLuaWidgetRef& R, sol::protected_function Fn)
			{
				AActor* Owner = OwnerFromEnv(Env);
				if (!Owner) throw sol::error("BindClick needs an Actor script context.");
				UButton& Button = DerefWidget<UButton>(R);
				const FLuaActorRef OwnerRef = FLuaActorRef::Make(Owner);
				Button.OnClicked = [OwnerRef, Fn]
					{
						if (!OwnerRef.Get()) return;              // 액터가 이미 지워졌다
						sol::protected_function_result Result = Fn();
						if (!Result.valid())
						{
							sol::error Err = Result;
							KRS_LOG(Error, "[Lua] OnClicked: {}", Err.what());
						}
					};
				TrackClickBinding(Owner, R);
			},
			"BindSliderDrag", [](sol::this_environment Env, const FLuaWidgetRef& R, sol::protected_function Fn)
			{
				AActor* Owner = OwnerFromEnv(Env);
				if (!Owner) throw sol::error("BindSliderDrag needs an Actor script context.");
				const FLuaActorRef OwnerRef = FLuaActorRef::Make(Owner);
				DerefWidget<UButton>(R).OnDragFraction = [OwnerRef, Fn](float Fraction)
				{
					if (!OwnerRef.Get()) return;
					sol::protected_function_result Result = Fn(Fraction);
					if (!Result.valid())
					{
						sol::error Err = Result;
						KRS_LOG(Error, "[Lua] OnDragFraction: {}", Err.what());
					}
				};
				TrackClickBinding(Owner, R);
			});

		Lua.set_function("CreateWidget", [](sol::this_environment Env, const std::string& Path) -> sol::optional<FLuaWidgetRef>
			{
				AActor* Owner = OwnerFromEnv(Env);
				UUserWidget* W = Owner ? ::CreateWidget(Owner->GetWorld(), Path) : nullptr;
				return W ? sol::optional(FLuaWidgetRef::Make(W)) : sol::nullopt;
			});
	}

	void RegisterCoroutine(sol::state& Lua)
	{
		Lua.set_function("StartCoroutine",
			[](sol::this_environment ThisEnv, sol::function Fn)
			{
				UWorld* World = WorldFromEnv(ThisEnv, "StartCoroutine");
				World->GetCoroutineScheduler().Start(OwnerFromEnv(ThisEnv), Fn);
			});

		// C++ 함수가 반환값을 yield 값으로 남기고 멈춘다. 코루틴 밖에서 부르면 Lua 에러
		Lua.set_function("wait", sol::yielding(
			[](float Seconds)
			{
				return std::make_tuple("time", Seconds);
			}));
		Lua.set_function("wait_frame", sol::yielding(
			[]()
			{
				return;
			}));
		Lua.set_function("wait_until", sol::yielding(
			[](sol::function Cond)
			{
				return std::make_tuple("until", Cond);
			}));
		Lua.set_function("wait_until_move_done", sol::yielding(
			[]()
			{
				return "move";
			}));

		Lua.set_function("move_to",
			[](sol::this_environment ThisEnv, const FVector& Target, float Speed)
			{
				UWorld* World = WorldFromEnv(ThisEnv, "move_to");
				World->GetCoroutineScheduler().MoveTo(OwnerFromEnv(ThisEnv), Target, Speed);
			});
	}
}

namespace FLuaBindings
{
	void Register(sol::state& Lua)
	{
		using namespace LuaBindingsDetail;
		// TODO(B): wait, wait_until, wait_until_move_done, StartCoroutine
		RegisterMath(Lua);
		RegisterActor(Lua);
		RegisterComponent(Lua);
		RegisterInput(Lua);
		RegisterCoroutine(Lua);
		RegisterWidget(Lua);
		RegisterGameplay(Lua);
		RegisterAudio(Lua);
		RegisterCameraAction(Lua);
		RegisterAnimation(Lua);
		RegisterZombie(Lua);
		RegisterGameplayActor(Lua);
		RegisterGameplayWorld(Lua);
	}

	void FlushPendingDestroy(UWorld* World)
	{
		LuaBindingsDetail::FlushTimedDestroy(World);

		TArray<FLuaActorRef> ToDestroy = std::move(PendingDestroies);
		PendingDestroies = TArray<FLuaActorRef>();

		for (const FLuaActorRef& Ref : ToDestroy)
		{
			if (Ref.World != World)
			{
				continue;
			}
			if (AActor* Actor = Ref.Get()) // 살아 있는 액터만 Destroy
			{
				Actor->Destroy();
			}
		}
	}

	void ReleaseCallbacks(AActor* Owner)
	{
		for (int32 i = ClickBindings.Num() - 1; i >= 0; --i)
		{
			if (ClickBindings[i].Owner != Owner) continue;
			if (UUserWidget* W = Cast<UUserWidget>(ClickBindings[i].Button.Get()))
				W->OnTick = nullptr;
			if (UButton* B = Cast<UButton>(ClickBindings[i].Button.Get()))
			{
				B->OnClicked = nullptr;
				B->OnHovered = nullptr;
				B->OnUnhovered = nullptr;
				B->OnDragFraction = nullptr;
			}
			ClickBindings.RemoveAt(i);
		}

		LuaBindingsDetail::ReleaseAnimGraphBindings(Owner);
	}
}
