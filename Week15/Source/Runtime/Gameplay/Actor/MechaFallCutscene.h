#pragma once
#include "GameFramework/Actor.h"
#include "Camera/PlayerCameraManager.h"
#include <vector>
#include "MechaFallCutscene.generated.h"

class USkeletalMeshComponent;
class UAnimSingleNodeInstance;
class UAudioComponent;
class APlayerController;

// Shared Blender camera track + native skeletal clip. No default level is changed.
UCLASS()
class AMechaFallCutscene : public AActor
{
    GENERATED_BODY()
public:
    AMechaFallCutscene();
    virtual void BeginPlay() override;
    virtual void Tick(float DT) override;
    virtual void EndPlay() override;
    virtual void CalcCamera(float DT, FMinimalViewInfo& OutPOV) override;
    bool PlayCutscene();
    void SkipCutscene();
    bool IsPlayingCutscene() const { return bPlaying; }
    float GetCutsceneTime() const { return Elapsed; }
    int GetImpactCount() const { return ImpactCount; }
    int GetWaveHitCount() const { return WaveHitCount; }
    bool HasCinematicControl() const;
    bool IsPlayerInputBlocked() const;
    UPROPERTY(EditAnywhere)
    bool bAutoPlay = true;
    UPROPERTY(EditAnywhere)
    FString TrackPath = "Content/Cinematics/MechaFall/cutscene_track.json";
    UPROPERTY(EditAnywhere)
    FString EnemyTag = "Enemy";
private:
    struct FSample
    {
        FVector Eye, Target;
        float Height=0, FOV=76, Roll=0;
        std::vector<FVector> ThreatLocations;
        std::vector<FRotator> ThreatRotations;
    };
    struct FTickState { UActorComponent* Component=nullptr; uint32 UUID=0; bool bEnabled=false; };
    struct FThreat { AActor* Actor=nullptr; uint32 UUID=0; int SampleIndex=-1; bool bHit=false; };
    bool LoadTrack();
    void Evaluate(float Time);
    void Impact();
    void UpdateWave(float Time);
    void Finish(bool bSkipped);
    void RestorePlayer();
    bool ActorAlive(AActor* Actor,uint32 UUID) const;
    FVector ToWorld(const FVector& Local) const;
    USkeletalMeshComponent* RobotMesh=nullptr;
    UAnimSingleNodeInstance* Animation=nullptr;
    UAudioComponent* Sound=nullptr;
    std::vector<FSample> Samples;
    std::vector<FTickState> PawnTicks;
    std::vector<FThreat> Threats;
    std::vector<USceneComponent*> DustFront;
    std::vector<USceneComponent*> PilotParts;
    AActor* SavedPawn=nullptr;
    AActor* SavedViewTarget=nullptr;
    uint32 SavedPawnUUID=0,SavedViewUUID=0;
    APlayerController* SavedController=nullptr;
    uint32 SavedControllerUUID=0;
    bool bPawnTick=false,bInputAcquired=false,bPlaying=false,bLoaded=false,bImpact=false,bReplayDown=false,bPendingAutoPlay=false;
    bool bOriginalPawnHidden=false;
    FVector Landing=FVector(2,0,0);
    FVector MeshOriginOffset;
    float Duration=8.5f,ImpactTime=6.1f,Elapsed=0,SampleRate=30;
    int ImpactCount=0,WaveHitCount=0;
    FMinimalViewInfo View;
};
