#pragma once

#include "GameFramework/Actor.h"
#include "Input/InputSystem.h"
#include "Input/MouseCapture.h"
#include "PlayerController.generated.h"

class APawn;
class APlayerCameraManager;
class AGameHUD;
class UCurveFloat;

enum class EPlayerMouseMode : uint8
{
	Default,
	RightDragLook,
};

UCLASS()
class APlayerController : public AActor
{
	GENERATED_BODY()
public:
	APlayerController();
	void Tick(float DeltaTime) override;
	void ProcessPlayerInput(float DeltaTime);
	void Possess(APawn* InPawn);
	void UnPossess();
	APawn* GetPawn() const { return PossessedPawn; }
	virtual void InputKey(int32 Key, bool bDown);
	bool IsKeyDown(int32 Key) const { return !IsCinematicInputBlocked() && Key >= 0 && Key < 256 && bKeyDown[Key]; }
	void InputAxis(EGameInputAxis Axis, float Delta);
	void ClearInputState();
	void PushCinematicInputBlock() { ++CinematicInputBlocks; ClearInputState(); }
	void PopCinematicInputBlock() { if(CinematicInputBlocks>0)--CinematicInputBlocks; ClearInputState(); }
	bool IsCinematicInputBlocked() const { return CinematicInputBlocks>0; }
	bool IsSequenceGameplayLocked() const;
	AGameHUD* GetHUD() const { return HUD; }
	void SetHUD(AGameHUD* InHUD) { HUD = InHUD; }
	void SetCursorMode(ECursorMode Mode);
	ECursorMode GetCursorMode() const { return CursorMode; }
	virtual void EndPlay() override;

	FRotator ControlRotation;
	//PCM을 만들고 주인을 알려준다.
	void SpawnPlayerCameraManager();
	//Wolrd Tick으로부터 전달
	void UpdateCameraManager(float DeltaTime);
	APlayerCameraManager* GetCameraManager() const { return PlayerCameraManager; }

	void SetPlayerMouseMode(EPlayerMouseMode Mode);
	bool UsesFreeCursorInput() const
	{
		return PlayerMouseMode == EPlayerMouseMode::RightDragLook;
	}

	bool BeginRightDragLook();
	void EndRightDragLook();
	bool IsRightDragLookActive() const { return bRightDragLookActive; }
private:

	APlayerCameraManager* PlayerCameraManager = nullptr;
	APawn* PossessedPawn = nullptr;
	AGameHUD* HUD = nullptr;
	bool bKeyDown[256]{};
	int32 CinematicInputBlocks=0;
	float MouseAxisX = 0.0f;
	float MouseAxisY = 0.0f;
    float MouseWheelAxis = 0.0f;
	float LookSensitivity = 0.1f;
public:
	// 프로세스 공용 마우스 감도 배율. 레벨/폰 전환 시 유지하며 디스크 저장은 하지 않는다.
	static constexpr float MinMouseSensitivityScale = 0.1f;
	static constexpr float MaxMouseSensitivityScale = 5.0f;
	static constexpr float DefaultMouseSensitivityScale = 1.0f;
	static constexpr float MouseSensitivityScaleStep = 0.1f;
	static float GetMouseSensitivityScale() { return MouseSensitivityScale; }
	// 유한한 값은 범위로 제한하고 NaN/Inf는 무시한다. 실제 적용된 값을 반환한다.
	static float SetMouseSensitivityScale(float Scale);
	static float ResetMouseSensitivityScale() { return SetMouseSensitivityScale(DefaultMouseSensitivityScale); }
private:
	static inline float MouseSensitivityScale = DefaultMouseSensitivityScale;
	// Gameplay captures the mouse by default; menus explicitly switch to Free.
	ECursorMode CursorMode = ECursorMode::Locked;
	EPlayerMouseMode PlayerMouseMode = EPlayerMouseMode::Default;
	bool bRightDragLookActive = false;
};
