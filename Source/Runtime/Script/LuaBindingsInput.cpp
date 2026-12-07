#include "EnginePCH.h"
#include "LuaBindingsInternal.h"

#include "Core/EngineTimer.h"
#include "GameFramework/Actor.h"
#include "Input/InputSystem.h"
#include "Engine/World.h"
#include "Engine/Engine.h"
#include "Engine/GameViewportClient.h"
#include "Camera/PlayerCameraManager.h"
#include "GameFramework/PlayerController.h"
#include "GameFramework/Pawn.h"
#include "Camera/CameraShakeBase.h"
#include "PHysics/PhysScene.h"
#include "Components/PrimitiveComponent.h"
#include "Script/LuaActorRef.h"
#include <Xinput.h>

namespace
{
	EKeyCode ToKeyCode(const std::string& Name)
	{
		if (Name.size() == 1 && std::isalnum(static_cast<unsigned char>(Name[0])))
		{
			// 알파벳 또는 숫자 키를 EKeyCode로 변환
			return static_cast<EKeyCode>(std::toupper(static_cast<unsigned char>(Name[0])));
		}

		static const TMap<std::string, EKeyCode> KeyMap =
		{
			{ "space", EKeyCode::Space },
			{ "enter", EKeyCode::Enter },
			{ "escape", EKeyCode::Escape },
			{ "tab", EKeyCode::Tab },
			{ "shift", EKeyCode::Shift },
			{ "backspace", EKeyCode::Backspace },
			{ "ctrl", EKeyCode::Control },
			{ "alt", EKeyCode::Alt },
			{ "left", EKeyCode::Left },
			{ "right", EKeyCode::Right },
			{ "up", EKeyCode::Up },
			{ "down", EKeyCode::Down },
		};

		std::string Lower = Name;
		std::transform(Lower.begin(), Lower.end(), Lower.begin(), [](unsigned char c) { return std::tolower(c); });
		if (const EKeyCode* Code = KeyMap.Find(Lower))
		{
			return *Code;
		}
		throw sol::error("Unknown key name: " + Name);
	}
}

namespace LuaBindingsDetail
{
	void RegisterInput(sol::state& Lua)
	{
		// Stateless held values: Lua menus handle edges and their own activation delay.
		Lua.set_function("GetMenuGamepadState", []() -> std::tuple<bool, bool, bool>
		{
			DWORD ForegroundProcess = 0;
			GetWindowThreadProcessId(GetForegroundWindow(), &ForegroundProcess);
			if (ForegroundProcess != GetCurrentProcessId()) return { false, false, false };
			using FReadPad = DWORD(WINAPI*)(DWORD, XINPUT_STATE*);
			static const FReadPad ReadPad = []() -> FReadPad
			{
				HMODULE Module = LoadLibraryW(L"xinput1_4.dll");
				if (!Module) Module = LoadLibraryW(L"xinput9_1_0.dll");
				return Module ? reinterpret_cast<FReadPad>(GetProcAddress(Module, "XInputGetState")) : nullptr;
			}();
			if (!ReadPad) return { false, false, false };
			for (DWORD Index = 0; Index < 4; ++Index)
			{
				XINPUT_STATE Pad{};
				if (ReadPad(Index, &Pad) != ERROR_SUCCESS) continue;
				const WORD Buttons = Pad.Gamepad.wButtons;
				return { (Buttons & XINPUT_GAMEPAD_DPAD_UP) != 0 || Pad.Gamepad.sThumbLY > 16000,
					(Buttons & XINPUT_GAMEPAD_DPAD_DOWN) != 0 || Pad.Gamepad.sThumbLY < -16000,
					(Buttons & XINPUT_GAMEPAD_A) != 0 };
			}
			return { false, false, false };
		});
		Lua.set_function("IsKeyDown", [](const std::string& K) {
			return FInputSystem::IsKeyDown(ToKeyCode(K));
			});
		Lua.set_function("IsKeyPressed", [](const std::string& K) {
			return FInputSystem::IsKeyPressed(ToKeyCode(K));
			});
		Lua.set_function("IsKeyReleased", [](const std::string& K) {
			return FInputSystem::IsKeyReleased(ToKeyCode(K));
			});
		// 이번 프레임에 입력된 문자(UTF-8, 한글 완성 글자 포함)와 IME 조합 중인 글자
		Lua.set_function("GetTypedText", []() { return FInputSystem::GetTypedTextUtf8(); });
		Lua.set_function("GetImeComposition", []() { return FInputSystem::GetCompositionUtf8(); });

		Lua.set_function("IsLeftMouseButtonPressed", []() {
			return FInputSystem::IsMousePressed(EMouseButton::Left);
			});

		// 누르고 있는 동안 true (연사용)
		Lua.set_function("IsLeftMouseButtonDown", []() {
			return FInputSystem::IsMouseDown(EMouseButton::Left);
			});

		Lua.set_function("IsRightMouseButtonPressed", []() {
			return FInputSystem::IsMousePressed(EMouseButton::Right);
			});
		Lua.set_function("IsRightMouseButtonDown", []() {
			return FInputSystem::IsMouseDown(EMouseButton::Right);
			});

		// Viewport 포지션을 반환한다.
		Lua.set_function("GetMousePosition", [](sol::this_environment ThisEnv) {
			AActor* Owner = OwnerFromEnv(ThisEnv);
			if (!Owner)
			{
				throw sol::error("GetMousePosition must be called from a coroutine with an Actor context.");
			}

			UWorld* World = Owner->GetWorld();
			if (!World)
			{
				throw sol::error("GetMousePosition must be called from a coroutine with an Actor context.");
			}

			FWorldContext* Context =
				GEngine ? GEngine->GetWorldContextFromWorld(World) : nullptr;

			if (!Context || !Context->GameViewport)
			{
				throw sol::error("GetMousePosition must be called from a coroutine with an Actor context.");
			}

			FGameViewportClient* Viewport = Context->GameViewport.get();

			const FRect& ViewportRect = Viewport->GetRect();

			//const float MouseX = FInputSystem::GetMouseX();
			//const float MouseY = FInputSystem::GetMouseY();
			POINT Mouse{};
			if (!::GetCursorPos(&Mouse))
			{
				throw sol::error("Failed to get mouse cursor position.");
			}

			const float LocalX = static_cast<float>(Mouse.x) - ViewportRect.X;
			const float LocalY = static_cast<float>(Mouse.y) - ViewportRect.Y;

			return std::make_tuple(
				LocalX,
				LocalY);
			});
		Lua.set_function("GetViewportSize",
			[](sol::this_environment ThisEnv) -> std::tuple<float, float>
			{
				AActor* Owner = OwnerFromEnv(ThisEnv);
				if (!Owner)
				{
					throw sol::error("GetMousePosition must be called from a coroutine with an Actor context.");
				}

				UWorld* World = Owner->GetWorld();
				if (!World)
				{
					throw sol::error("GetMousePosition must be called from a coroutine with an Actor context.");
				}

				FWorldContext* Context =
					GEngine ? GEngine->GetWorldContextFromWorld(World) : nullptr;

				if (!Context || !Context->GameViewport)
				{
					throw sol::error("GetMousePosition must be called from a coroutine with an Actor context.");
				}

				FGameViewportClient* Viewport = Context->GameViewport.get();

				const FRect& ViewportRect = Viewport->GetRect();

				return  std::make_tuple(
					static_cast<float>(ViewportRect.Width),
					static_cast<float>(ViewportRect.Height));
			}
		);

		Lua.set_function("ProjectObjectiveToScreen",
			[](sol::this_environment Env, const FVector& Point)
			-> std::tuple<sol::optional<float>, float, bool>
			{
				UWorld* World = WorldFromEnv(Env, "ProjectObjectiveToScreen");
				FWorldContext* Context = GEngine && World ? GEngine->GetWorldContextFromWorld(World) : nullptr;
				APlayerController* Controller = World ? World->GetPlayerController() : nullptr;
				APlayerCameraManager* Camera = Controller ? Controller->GetCameraManager() : nullptr;
				if (!Context || !Context->GameViewport || !Camera || !Camera->HasCameraCache())
					return {};

				const FRect& Rect = Context->GameViewport->GetRect();
				if (Rect.Width <= 0.0f || Rect.Height <= 0.0f)
					return {};

				FMinimalViewInfo View = Camera->GetCameraCachePOV();
				View.AspectRatio = Rect.Width / Rect.Height;
				const FMatrix ViewProjection = View.CalculateViewMatrix() * View.CalculateProjectionMatrix();
				const FVector4 Clip = FVector4(Point.X, Point.Y, Point.Z, 1.0f) * ViewProjection;
				// A positive divisor preserves the bearing when the target is behind the camera.
				const float Divisor = std::max(std::abs(Clip.W), 0.001f);
				const float X = Clip.X / Divisor;
				const float Y = -Clip.Y / Divisor;
				const FVector Delta = Point - View.Location;
				const float Depth = Delta.Dot(View.Rotation.Quaternion().GetForwardVector());
				bool bVisible = Depth >= View.NearClip && Depth <= View.FarClip
					&& std::abs(X) <= 1.0f && std::abs(Y) <= 1.0f;
				if (bVisible)
				{
					const float Distance = Delta.Size();
					if (Distance > 0.75f)
					{
						FHitResult Hit;
						const FRay Ray{View.Location, Delta / Distance};
						bVisible = !World->RaycastSingle(Ray, Hit, Distance - 0.75f,
							ECollisionChannel::Visibility, FCollisionQueryParams(Controller->GetPawn()));
					}
				}
				return {X, Y, bVisible};
			});
		Lua.set_function("ScreenToWorldRay",
			[](sol::this_environment Env, float X, float Y)
			-> std::tuple<sol::optional<FVector>, sol::optional<FVector>>
			{
				AActor* Owner = OwnerFromEnv(Env);
				UWorld* World = Owner ? Owner->GetWorld() : nullptr;

				if (!GEngine || !World)
				{
					return {};
				}

				FWorldContext* Context =
					GEngine->GetWorldContextFromWorld(World);

				if (!Context || !Context->GameViewport)
				{
					return {};
				}

				FRay Ray;
				if (!Context->GameViewport->ScreenToWorldRay(X, Y, &Ray))
				{
					return {};
				}

				return {
					sol::optional<FVector>(Ray.Origin),
					sol::optional<FVector>(Ray.Direction)
				};
			}
		);

		// A hit returns ImpactPoint, ImpactNormal in that order. A miss returns one nil.
		// A single Lua assignment still receives just the first value.
		Lua.set_function("Raycast",
			[](sol::this_state State, sol::this_environment Env,
				const FVector& Origin,
				const FVector& Direction) -> sol::stack_count
			{
				AActor* Owner = OwnerFromEnv(Env);
				UWorld* World = Owner ? Owner->GetWorld() : nullptr;

				if (!World || Direction.Dot(Direction) <= 0.0000001f)
				{
					return sol::stack::push(State, sol::nil);
				}

				FRay Ray{
					Origin,
					Direction.Normalized()
				};

				FHitResult Hit;
				if (!World->RaycastSingle(Ray, Hit, FLT_MAX, ECollisionChannel::Visibility, FCollisionQueryParams(Owner)))
				{
					return sol::stack::push(State, sol::nil);
				}

				return sol::stack::multi_push(State, FVector(Hit.ImpactPoint), FVector(Hit.ImpactNormal));
			});

		// 사격 판정. Weapon 채널로 MaxDistance까지 쏴서 처음 막힌 것을 돌려준다 (자기 액터 제외).
		// 맞으면 { Position, Normal, Distance, Actor }, 아니면 nil. Actor는 맞은 컴포넌트의 주인 (없으면 nil)
		Lua.set_function("WeaponTrace",
			[](sol::this_environment Env, sol::this_state State,
				const FVector& Origin, const FVector& Direction, float MaxDistance)
			-> sol::object
			{
				sol::state_view LuaState(State);
				AActor* Owner = OwnerFromEnv(Env);
				UWorld* World = Owner ? Owner->GetWorld() : nullptr;
				if (!World || Direction.Dot(Direction) <= 0.0000001f || MaxDistance <= 0.0f)
					return sol::make_object(LuaState, sol::lua_nil);

				FHitResult Hit;
				const FRay Ray{ Origin, Direction.Normalized() };
				if (!World->RaycastSingle(Ray, Hit, MaxDistance, ECollisionChannel::Weapon, FCollisionQueryParams(Owner)))
					return sol::make_object(LuaState, sol::lua_nil);

				sol::table Result = LuaState.create_table();
				Result["Position"] = FVector(Hit.ImpactPoint);
				Result["Normal"] = FVector(Hit.ImpactNormal);
				Result["Distance"] = Hit.Distance;
				if (Hit.HitComponent && Hit.HitComponent->GetOwner())
					Result["Actor"] = FLuaActorRef::Make(Hit.HitComponent->GetOwner());
				return sol::make_object(LuaState, Result);
			});

		Lua.set_function("RaycastGround",
			[](sol::this_environment Env, sol::this_state State,
				const FVector& Origin, const FVector& Direction, float MaxDistance)
			-> sol::object
			{
				sol::state_view LuaState(State);
				AActor* Owner = OwnerFromEnv(Env);
				UWorld* World = Owner ? Owner->GetWorld() : nullptr;
				FPhysScene* PhysScene = World ? World->GetPhysicsScene() : nullptr;

				FGroundRaycastHit Hit;
				if (!PhysScene || !PhysScene->RaycastGround(Origin, Direction, MaxDistance, Hit))
					return sol::make_object(LuaState, sol::lua_nil);

				sol::table Result = LuaState.create_table();
				Result["Position"] = Hit.Position;
				Result["Normal"] = Hit.Normal;
				Result["Distance"] = Hit.Distance;
				return sol::make_object(LuaState, Result);
			});

		// Tick(dt)의 dt를 쓰는 게 원칙. 코루틴처럼 dt를 못 받는 곳에서만 쓴다
		Lua.set_function("GetDeltaTime", []() {
			return EngineTimer::GetDeltaTime();
			});
		Lua.set_function("GetTime", []() {
			return EngineTimer::GetTotalTime();
			});
	}

	void RegisterCameraAction(sol::state& Lua)
	{
		Lua.set_function("StartHitStop",
			[](sol::this_environment Env, float Duration, float Dilation)
			{
				WorldFromEnv(Env, "StartHitStop")->StartHitStop(Duration, Dilation);
			});

		Lua.set_function("StartCameraShake",
			[](sol::this_environment Env, float Scale) -> bool
			{
				UWorld* World = WorldFromEnv(Env, "StartCameraShake");
				APlayerController* PC = World->GetPlayerController();
				APlayerCameraManager* PCM = PC ? PC->GetCameraManager() : nullptr;

				if (!PCM) return false;

				UClass* ShakeClass = UCameraShakeBase::StaticClass();
				auto* Settings = static_cast<UCameraShakeBase*>(
					ShakeClass->GetDefaultObject());

				if (!Settings) return false;

				// Lua에서는 Scale로 세기를 조절한다.
				Settings->Duration = 1.0f;
				Settings->BlendInTime = 0.05f;
				Settings->BlendOutTime = 0.3f;
				Settings->RotationPitch.Amplitude = 2.0f;
				Settings->RotationPitch.Frequency = 10.0f;
				Settings->RotationYaw.Amplitude = 1.0f;
				Settings->RotationYaw.Frequency = 13.0f;

				return PCM->StartCameraShake(ShakeClass, Scale) != nullptr;
			});

		Lua.set_function("StopAllCameraShakes",
			[](sol::this_environment Env, bool bImmediately)
			{
				UWorld* World = WorldFromEnv(Env, "StopAllCameraShakes");
				APlayerController* PC = World->GetPlayerController();
				APlayerCameraManager* PCM = PC ? PC->GetCameraManager() : nullptr;

				if (PCM)
				{
					PCM->StopAllCameraShakes(bImmediately);
				}
			});
	}
}
