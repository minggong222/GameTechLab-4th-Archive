#include "EnginePCH.h"
#include "GameFramework/Actor/ExponentialHeightFogActor.h"
#include "Components/ExponentialHeightFogComponent.h"
#include "Gameplay/Actor/MechaFallCutscene.h"
#include "Gameplay/Actor/MechaCharacter.h"
#include "Gameplay/Actor/MechaBoostAudio.h"
#include "Components/MechaCombatComponent.h"
#include "Components/MechaLockOnComponent.h"
#include "Gameplay/Actor/MechaTrainingDummy.h"
#include "Components/MechaDamageReceiverComponent.h"
#include "Components/MechaSpringArmComponent.h"
#include "Components/MechaMovementComponent.h"
#include "Components/MechaEnergyComponent.h"
#include "Components/MechaHealthComponent.h"
#include "Gameplay/Actor/MechaBarrier.h"
#include "Gameplay/Actor/BossShieldDome.h"
#include "Gameplay/Actor/ProjectileActor.h"
#include "UI/MechaMovementDebugWidget.h"
#include "UI/MechaHUDWidget.h"
#include "GameFramework/PlayerController.h"
#include "Gameplay/Animation/MechaAnimInstance.h"
#include "LuaBindingsInternal.h"
#include <unordered_map>

#include "Asset/AssetManager.h"
#include "Components/CharacterMovementComponent.h"
#include "Components/CapsuleComponent.h"
#include "Components/BoxComponent.h"
#include "GameFramework/Actor/StaticMeshActor.h"
#include "Render/Mesh.h"
#include <PxRigidDynamic.h>
#include "Collision/Ray.h"
#include "Collision/HitResult.h"
#include "Components/DecalComponent.h"
#include "Components/PrimitiveComponent.h"
#include "Components/SceneComponent.h"
#include "Components/ScriptComponent.h"
#include "Components/SkeletalMeshComponent.h"
#include "Camera/CameraComponent.h"
#include "Camera/PlayerCameraManager.h"
#include "GameFramework/PlayerController.h"
#include "Core/EngineTimer.h"
#include "Engine/Level.h"
#include "Engine/World.h"
#include "GameFramework/Actor.h"
#include "GameFramework/Actor/DecalActor.h"
#include "GameFramework/Actor/ParticleSystemActor.h"
#include "Components/ParticleSystemComponent.h"
#include "GameFramework/Character.h"
#include "GameFramework/Pawn.h"
#include "LevelSequence/LevelSequenceActor.h"
#include "LevelSequence/LevelSequencePlayer.h"
#include "Render/Material.h"
#include "Render/MaterialInstance.h"
#include "Render/LineBatcher.h"
#include "Script/LuaActorRef.h"
#include "Script/LuaScriptInstance.h"
#include "Script/LuaScriptManager.h"
#include "UObject/UObjectHash.h"

#include <algorithm>
#include <cmath>
#include <fstream>
#include <vector>

// 게임 로직을 Lua로 짜기 위한 범용 바인딩: 태그, 캐릭터 이동, 스크립트 간 메시지, 범위 탐색, 스폰, 수명, 데칼, require.
// 특정 게임 클래스를 알지 않는다.
namespace
{
	struct FTimedDestroy
	{
		FLuaActorRef Ref;
		float ExpireTime = 0.0f;
	};
	TArray<FTimedDestroy> TimedDestroys;

	constexpr const char* SpawnArgsTable = "__KurisuSpawnArgs";
	constexpr const char* ModuleCacheKey = "__KurisuModules";

	ACharacter& CharacterOf(const FLuaActorRef& Ref, const char* FuncName)
	{
		ACharacter* Character = Cast<ACharacter>(&Deref(Ref));
		if (!Character)
			throw sol::error(std::string(FuncName) + ": actor is not a Character.");
		return *Character;
	}

	UCharacterMovementComponent& MovementOf(const FLuaActorRef& Ref, const char* FuncName)
	{
		UCharacterMovementComponent* Movement = CharacterOf(Ref, FuncName).GetCharacterMovement();
		if (!Movement)
			throw sol::error(std::string(FuncName) + ": Character has no CharacterMovementComponent.");
		return *Movement;
	}

	UDecalComponent& DecalOf(const FLuaActorRef& Ref, const char* FuncName)
	{
		for (UActorComponent* Component : Deref(Ref).GetComponents())
			if (UDecalComponent* Decal = Cast<UDecalComponent>(Component))
				return *Decal;
		throw sol::error(std::string(FuncName) + ": actor has no DecalComponent.");
	}

	// "DecalActor"와 "ADecalActor"를 모두 받는다.
	UClass* FindActorClass(const FString& Name)
	{
		for (const FString& Candidate : { Name, FString("A") + Name })
		{
			UClass* Class = FindClass(Candidate);
			if (Class && Class->IsChildOf(AActor::StaticClass()))
				return Class;
		}
		return nullptr;
	}

	UMaterialInterface* GetTintedTextureMaterial(const FString& TexturePath, const FVector4& Color)
	{
		static TMap<FString, UMaterialInstanceDynamic*> Cache;
		const FString Key = std::format("{}|{:.3f},{:.3f},{:.3f},{:.3f}", TexturePath, Color.X, Color.Y, Color.Z, Color.W);
		if (UMaterialInstanceDynamic** Found = Cache.Find(Key))
			return *Found;

		UMaterial* BaseMaterial = UAssetManager::GetAssetByPath<UMaterial>("DefaultMaterial");
		UTexture2D* Texture = UAssetManager::Get().LoadTexture(TexturePath);
		if (!BaseMaterial || !Texture)
			return nullptr;

		UMaterialInstanceDynamic* Material = UMaterial::CreateDynamicInstance(BaseMaterial);
		if (!Material)
			return nullptr;
		Material->SetTexture0Override(Texture);
		Material->SetBaseColorOverride(Color);
		Cache.Add(Key, Material);
		return Material;
	}

	// "Enemy/EnemyCore" → "Content/Scripts/Enemy/EnemyCore.lua". "Content/..."나 ".lua"로 끝나는 경로는 그대로 쓴다.
	FString ResolveModulePath(FString Name)
	{
		std::replace(Name.begin(), Name.end(), '\\', '/');
		const bool bHasExtension = Name.size() > 4 && Name.compare(Name.size() - 4, 4, ".lua") == 0;
		if (!bHasExtension) Name += ".lua";
		if (Name.rfind("Content/", 0) != 0 && Name.rfind("Engine/", 0) != 0)
			Name = "Content/Scripts/" + Name;
		return Name;
	}

	sol::table ActorsToTable(sol::state_view Lua, const TArray<AActor*>& Actors)
	{
		sol::table Result = Lua.create_table(static_cast<int>(Actors.Num()), 0);
		for (int32 Index = 0; Index < Actors.Num(); ++Index)
			Result[Index + 1] = FLuaActorRef::Make(Actors[Index]);
		return Result;
	}

	template <typename FPredicate>
	TArray<AActor*> CollectActors(UWorld* World, FPredicate&& Predicate)
	{
		TArray<AActor*> Result;
		for (ULevel* Level : World->GetLevels())
		{
			if (!Level) continue;
			for (AActor* Actor : Level->GetActors())
				if (IsValid(Actor) && Predicate(Actor))
					Result.Add(Actor);
		}
		return Result;
	}

	// 태그별 액터 목록 캐시. 적마다 0.3~0.5초에 한 번씩 태그 검색을 해서, 매번 레벨의 모든 액터(수천 개)를 훑지 않게 한다.
	// 태그가 바뀌거나 액터가 레벨에 들어오고 나가면(AActor::GetTagGeneration) 통째로 버린다.
	// 지워진 액터는 레벨에서 빠질 때 값이 오르므로 캐시에 남지 않는다.
	const TArray<AActor*>& ActorsWithTag(UWorld* World, const FString& Tag)
	{
		struct FTagCache
		{
			UWorld* World = nullptr;
			uint64 Generation = 0;
			std::unordered_map<FString, TArray<AActor*>> ByTag;
		};
		static FTagCache Cache;

		const uint64 Generation = AActor::GetTagGeneration();
		if (Cache.World != World || Cache.Generation != Generation)
		{
			Cache.World = World;
			Cache.Generation = Generation;
			Cache.ByTag.clear();
		}
		auto Found = Cache.ByTag.find(Tag);
		if (Found == Cache.ByTag.end())
			Found = Cache.ByTag.emplace(Tag, CollectActors(World, [&](AActor* Actor) { return Actor->HasTag(Tag); })).first;
		return Found->second;
	}
}

namespace LuaBindingsDetail
{
	void FlushTimedDestroy(UWorld* World)
	{
		const float Now = EngineTimer::GetTotalTime();
		for (int32 Index = TimedDestroys.Num() - 1; Index >= 0; --Index)
		{
			const FTimedDestroy& Entry = TimedDestroys[Index];
			if (Entry.Ref.World != World)
				continue; // 다른 월드(끝난 PIE 포함)의 항목은 그 월드에서만 처리한다
			if (Now < Entry.ExpireTime)
				continue;
			if (AActor* Actor = Entry.Ref.Get())
				Actor->Destroy();
			TimedDestroys.RemoveAt(Index);
		}
	}

	void RegisterGameplayActor(sol::state& Lua)
	{
		sol::usertype<FLuaActorRef> Actor = Lua["Actor"];
		Lua.set_function("SetDamageVignette", [](sol::this_environment Env, float Opacity, float Coverage)
		{
			if (!std::isfinite(Opacity) || !std::isfinite(Coverage))
				throw sol::error("SetDamageVignette: opacity and coverage must be finite.");
			AActor* Owner = OwnerFromEnv(Env);
			UWorld* World = Owner ? Owner->GetWorld() : nullptr;
			APlayerController* PC = World ? World->GetPlayerController() : nullptr;
			APlayerCameraManager* Camera = PC ? PC->GetCameraManager() : nullptr;
			if (!Camera || PC->GetPawn() != Owner) return false;
			Camera->DamageVignetteOpacity = std::clamp(Opacity, 0.0f, 1.0f);
			Camera->DamageVignetteCoverage = std::clamp(Coverage, 0.0f, 1.0f);
			return true;
		});

		Actor["GetSocketWorldPosition"] = [](const FLuaActorRef& Ref, const FString& ComponentName,
			const FString& SocketName, const FVector& LocalOffset)
		{
			auto* Mesh = Cast<USkeletalMeshComponent>(Deref(Ref).FindComponentByName(FName(ComponentName)));
			if (!Mesh || !Mesh->DoesSocketExist(SocketName))
				throw sol::error("GetSocketWorldPosition: skeletal component or socket/bone not found.");
			return Mesh->GetSocketWorldMatrix(SocketName).TransformPosition(LocalOffset);
		};
		// Align an animated socket-local barrel axis and muzzle point to the camera's center ray.
		Actor["AlignMuzzleToCamera"] = [](const FLuaActorRef& Ref, const FString& ComponentName,
			const FString& CameraName, const FString& SocketName, const FVector& LocalMuzzle,
			const FVector& LocalForward, float Alpha, float MinDistance)
		{
			AActor& Owner = Deref(Ref);
			auto* Mesh = Cast<USkeletalMeshComponent>(Owner.FindComponentByName(FName(ComponentName)));
			auto* Camera = Cast<UCameraComponent>(Owner.FindComponentByName(FName(CameraName)));
			if (!Mesh || !Camera || !Mesh->DoesSocketExist(SocketName))
				throw sol::error("AlignMuzzleToCamera: mesh, camera or socket/bone not found.");
			if (!std::isfinite(Alpha) || !std::isfinite(MinDistance) || LocalForward.Dot(LocalForward) < 1.e-8f)
				throw sol::error("AlignMuzzleToCamera: invalid weight, distance or barrel direction.");
			const float Weight = std::clamp(Alpha, 0.0f, 1.0f);
			if (Weight <= 0.0f) return;
			const FVector ViewOrigin = Camera->GetWorldLocation();
			const FVector ViewForward = Camera->GetWorldRotation().Quaternion().GetForwardVector().GetSafeNormal();
			const FMatrix SocketWorld = Mesh->GetSocketWorldMatrix(SocketName);
			const FVector From = (SocketWorld.TransformPosition(LocalMuzzle + LocalForward)
				- SocketWorld.TransformPosition(LocalMuzzle)).GetSafeNormal();
			if (From.Dot(From) < 1.e-8f) return;
			const float CosAngle = std::clamp(From.Dot(ViewForward), -1.0f, 1.0f);
			FVector Axis = From.Cross(ViewForward);
			if (Axis.Dot(Axis) < 1.e-8f && CosAngle < 0.0f)
			{
				Axis = From.Cross(FVector(0, 0, 1));
				if (Axis.Dot(Axis) < 1.e-8f) Axis = From.Cross(FVector(0, 1, 0));
			}
			if (Axis.Dot(Axis) > 1.e-8f)
			{
				const FQuat Correction = FQuat::MakeFromAxisAngle(Axis.GetSafeNormal(), std::acos(CosAngle) * Weight);
				Mesh->SetWorldRotation((Correction * Mesh->GetWorldRotation().Quaternion()).Normalized().ToFRotator(), false);
			}
			// Re-read after rotation, then remove the sideways/vertical offset from the center ray.
			const FVector Muzzle = Mesh->GetSocketWorldMatrix(SocketName).TransformPosition(LocalMuzzle);
			const float Depth = std::max((Muzzle - ViewOrigin).Dot(ViewForward), std::max(MinDistance, 0.01f));
			const FVector Target = ViewOrigin + ViewForward * Depth;
			Mesh->SetWorldLocation(Mesh->GetWorldLocation() + (Target - Muzzle) * Weight, false);
		};
		Lua.set_function("DrawDebugLine", [](sol::this_environment Env, const FVector& Start,
			const FVector& End, float R, float G, float B, float Duration)
		{
			UWorld* World = WorldFromEnv(Env, "DrawDebugLine");
			if (World->LineBatcher && std::isfinite(Duration) && Duration > 0.0f)
				World->LineBatcher->AddDebugLine(Start, End, FVector4(R, G, B, 1.0f), Duration);
		});

        // Reusable, manually triggered effect attached to a component or skeletal socket/bone.
        Actor["EnsureParticleSystemComponent"] = [](const FLuaActorRef& Ref,
            const FString& Name, const FString& ParticlePath, const FString& ParentName,
            sol::optional<sol::table> Options)
        {
            AActor& Owner = Deref(Ref);
            if (Name.empty() || FName(Name).IsNone())
                throw sol::error("EnsureParticleSystemComponent: component name is required.");
            USceneComponent* Parent = Cast<USceneComponent>(Owner.FindComponentByName(FName(ParentName)));
            if (!Parent)
                throw sol::error("EnsureParticleSystemComponent: parent not found: " + ParentName);
            const FString Socket = Options ? Options->get_or<FString>("Socket", "") : "";
            if (!Socket.empty())
            {
                USkeletalMeshComponent* Skeletal = Cast<USkeletalMeshComponent>(Parent);
                if (!Skeletal || !Skeletal->DoesSocketExist(Socket))
                    throw sol::error("EnsureParticleSystemComponent: socket/bone not found: " + Socket);
            }
            FVector Location(0, 0, 0), Scale(1, 1, 1);
            FRotator Rotation(0, 0, 0);
            if (Options)
            {
                if (sol::optional<FVector> Value = (*Options)["Location"]) Location = *Value;
                if (sol::optional<FVector> Value = (*Options)["Scale"]) Scale = *Value;
                if (sol::optional<FRotator> Value = (*Options)["Rotation"]) Rotation = *Value;
            }
            UActorComponent* Existing = Owner.FindComponentByName(FName(Name));
            UParticleSystemComponent* Component = Cast<UParticleSystemComponent>(Existing);
            if (Existing && !Component)
                throw sol::error("EnsureParticleSystemComponent: name is used by another component type: " + Name);
            for (USceneComponent* Ancestor = Parent; Ancestor; Ancestor = Ancestor->GetAttachParent())
                if (Ancestor == Component)
                    throw sol::error("EnsureParticleSystemComponent: attachment would create a cycle.");
            UParticleSystem* System = UAssetManager::LoadParticleSystem(ParticlePath);
            if (!System)
                throw sol::error("EnsureParticleSystemComponent: cannot load " + ParticlePath);
            if (!Component)
                Component = Cast<UParticleSystemComponent>(Owner.AddComponent(UParticleSystemComponent::StaticClass(), FName(Name)));
            if (!Component)
                throw sol::error("EnsureParticleSystemComponent: component creation failed: " + Name);

            Component->Deactivate();
            if (Component->IsRegistered()) Component->UnregisterComponent();
            Component->SetAutoActivate(false);
            Component->SetCollisionEnabled(ECollisionEnabled::NoCollision);
            Component->bGenerateOverlapEvents = false;
            Component->SetupAttachmentToSocket(Parent, Socket, EAttachmentRule::KeepRelative);
            Component->SetRelativeLocationAndRotation(Location, Rotation);
            Component->SetRelativeScale3D(Scale);
            Component->SetTemplate(System);
            Component->SetVisibility(true);
            Component->SetHiddenInGame(false);
            Component->SetCastShadow(false);
            if (!Owner.IsComponentRegistrationDeferred()) Component->RegisterComponent();
            // SetTemplate may create emitters with spawning enabled even though AutoActivate is false.
            // Disable the newly created emitters after setup; fire explicitly calls Activate(true).
            Component->Deactivate();
            return FLuaComponentRef::Make(Component);
        };

		auto MechaOf = [](const FLuaActorRef& Ref) -> AMechaCharacter& {
            auto* Mecha = Cast<AMechaCharacter>(&Deref(Ref));
            if (!Mecha) throw sol::error("Mecha API requires AMechaCharacter");
            return *Mecha;
        };
        Actor["ApplyMechaDefenseTuning"]=[MechaOf](const FLuaActorRef& R,float HP,float ShieldHP,float Radius,float Duration,float Cooldown){return MechaOf(R).ApplyDefenseTuning(HP,ShieldHP,Radius,Duration,Cooldown);};
        Actor["IsMechaBarrierKeyDown"]=[MechaOf](const FLuaActorRef& R){return MechaOf(R).IsBarrierKeyDown();};
        Actor["TryDeployMechaBarrier"]=[MechaOf](const FLuaActorRef& R){return MechaOf(R).TryDeployBarrier();};
        Actor["GetProtectingMechaBarrier"]=[](const FLuaActorRef& R,const FLuaActorRef& Target){return FLuaActorRef::Make(AMechaBarrier::FindProtecting(Target.Get(),R.Get()));};
        Actor["GetMechaBarrierOwner"]=[](const FLuaActorRef& R){auto* B=Cast<AMechaBarrier>(R.Get());return FLuaActorRef::Make(B?B->GetDeployer():nullptr);};
        Actor["GetMechaBarrierGeometry"]=[](const FLuaActorRef& R){auto* B=Cast<AMechaBarrier>(&Deref(R));if(!B)throw sol::error("Not a mecha barrier");return std::make_tuple(B->IsSphere(),B->GetRadius(),B->GetHealth(),B->GetRemaining());};
        Actor["GetMechaBarrierContact"]=[](const FLuaActorRef& R,const FLuaActorRef& Enemy,float Clearance){auto* B=Cast<AMechaBarrier>(&Deref(R));if(!B)throw sol::error("Not a mecha barrier");auto& E=Deref(Enemy);return std::make_tuple(B->SurfacePoint(E.GetActorLocation()),B->DistanceToBody(&E),B->ApproachPoint(&E,Clearance));};
        Actor["OverlapsMechaBarrierAttack"]=[](const FLuaActorRef& R,const FVector& Center,float Radius,float Height){auto* B=Cast<AMechaBarrier>(R.Get());return B&&B->IsDeployed()&&B->OverlapsAttack(Center,Radius,Height);};
        Actor["AbsorbMechaBarrierDamage"]=[](const FLuaActorRef& R,const FLuaActorRef& Source,float Amount,uint64 Id,const FVector& Position){auto* B=Cast<AMechaBarrier>(R.Get());if(!B)return false;FMechaHit H;H.Attacker=Source.Get();H.Damage=Amount;H.AttackId=Id;H.Position=Position;return B->Absorb(H);};
        Actor["TraceMechaBarrier"]=[](const FLuaActorRef& R,const FVector& Start,const FVector& End){float T;auto* B=AMechaBarrier::Trace(Deref(R).GetWorld(),Start,End,R.Get(),T);return std::make_tuple(FLuaActorRef::Make(B),Start+(End-Start)*T);};
        Actor["DisruptMechaBarriersInRadius"]=[](const FLuaActorRef& R,const FVector& Center,float Radius){return AMechaBarrier::DisruptInRadius(Deref(R).GetWorld(),Center,Radius);};
        Actor["GetMechaDefenseState"]=[MechaOf](const FLuaActorRef& R){auto& M=MechaOf(R);auto* H=M.GetMechaHealth();auto* B=M.GetActiveBarrier();return std::make_tuple(H->Health,H->MaxHealth,H->IsDestroyed(),M.GetBarrierCooldown(),B?B->GetHealth():0.0f,B?B->GetRemaining():0.0f,B?B->GetActorLocation():FVector::ZeroVector);};
        Actor["RepairMecha"]=[MechaOf](const FLuaActorRef& R,float Amount){return MechaOf(R).GetMechaHealth()->Repair(Amount);};
        // The origin is mandatory: scripted melee/hitscan attacks use the same barrier routing.
        Actor["SetMechaChargeHeld"]=[MechaOf](const FLuaActorRef& R,bool Held){MechaOf(R).GetMechaCombat()->SetChargeScriptHeld(Held);};
        Actor["ClearMechaChargeScriptInput"]=[MechaOf](const FLuaActorRef& R){MechaOf(R).GetMechaCombat()->ClearChargeScriptInput();};
        Actor["TryMechaDashSlash"]=[MechaOf](const FLuaActorRef& R){return MechaOf(R).TryMechaDashSlash();};
        Actor["GetMechaDashState"]=[MechaOf](const FLuaActorRef& R){auto* C=MechaOf(R).GetMechaCombat();return std::make_tuple(C->GetDashPhase(),C->GetDashCooldown(),C->GetDashDirection(),C->HitCount,C->Elapsed,C->GetDashRibbonParticles());};
        Actor["GetMechaBoostFXState"]=[MechaOf](const FLuaActorRef& R){auto& M=MechaOf(R);return std::make_tuple(M.GetBoostFXMode(),M.GetBoostFXLiveParticles(),M.GetBoostFXEmittingNozzles(),M.GetBoostFXQuickStarts(),M.GetBoostFXAssaultStarts(),M.IsBoostFXReady());};
        Actor["GetMechaBoostAudioState"]=[MechaOf](const FLuaActorRef& R){const auto S=MechaOf(R).GetBoostAudioState();return std::make_tuple(S.Mode,S.ActiveLoops,S.ActiveOneShots,S.QuickStarts,S.AssaultStarts,S.Ready,S.MaxLoopGain,S.AssaultRamp);};
        Actor["GetMechaDashFXState"]=[MechaOf](const FLuaActorRef& R){auto* C=MechaOf(R).GetMechaCombat();const auto S=C->GetDashSparkStats();return std::make_tuple(C->GetDashRibbonParticles(),int(S.X),int(S.Y),int(S.Z),C->GetDashSparkMaxGap());};
        Actor["ToggleMechaLockOn"]=[MechaOf](const FLuaActorRef& R){return MechaOf(R).GetMechaLockOn()->Toggle();};
        Actor["SetMechaLockTarget"]=[MechaOf](const FLuaActorRef& R,const FLuaActorRef& T){return MechaOf(R).GetMechaLockOn()->SetTarget(T.Get());};
        Actor["ClearMechaLockOn"]=[MechaOf](const FLuaActorRef& R){MechaOf(R).GetMechaLockOn()->Clear();};
        Actor["ScrollMechaLockTarget"]=[MechaOf](const FLuaActorRef& R,float D){return MechaOf(R).GetMechaLockOn()->HandleWheelInput(D);};
        Actor["SwitchMechaLockTarget"]=[MechaOf](const FLuaActorRef& R,int D){return MechaOf(R).GetMechaLockOn()->SwitchTarget(D);};
        Actor["GetMechaLockTarget"]=[MechaOf](const FLuaActorRef& R){return FLuaActorRef::Make(MechaOf(R).GetMechaLockOn()->GetTarget());};
        Actor["GetMechaLockState"]=[MechaOf](const FLuaActorRef& R){auto* L=MechaOf(R).GetMechaLockOn();return std::make_tuple(FLuaActorRef::Make(L->GetTarget()),L->GetAimPoint(),L->GetOccludedTime(),L->GetMovementYaw());};
        Actor["GetMechaWaveState"]=[MechaOf](const FLuaActorRef& R){auto* C=MechaOf(R).GetMechaCombat();return std::make_tuple(C->GetLastWaveDirection(),C->GetLastWavePosition(),C->GetChargeAimDirection());};
        Actor["GetMechaChargeState"]=[MechaOf](const FLuaActorRef& R){auto* C=MechaOf(R).GetMechaCombat();return std::make_tuple(C->IsCharging(),C->GetChargeStage(),C->GetChargeTime(),C->GetChargeCooldown(),C->IsChargeSkill());};
        Actor["GetMechaFeedbackState"]=[MechaOf](const FLuaActorRef& R)
        {auto* C=MechaOf(R).GetMechaCombat();return std::make_tuple(int(C->GetHitFeedback()),C->GetHitFeedbackRemaining(),C->GetRingEmphasisRemaining(),C->GetHitSoundCount(),C->GetKillSoundCount());};
        Actor["ResetMechaHUDFeedback"]=[MechaOf](const FLuaActorRef& R){MechaOf(R).GetMechaCombat()->ClearHitFeedback();};
        // 메카가 준 실제 피해 숫자 / 타격 이펙트 (메카가 아니면 무시)
        Actor["AddMechaDamagePopup"]=[](const FLuaActorRef& R,const FVector& Position,float Amount,bool Strong)
        {if(auto* M=Cast<AMechaCharacter>(R.Get()))M->GetMechaCombat()->AddDamagePopup(Position,Amount,Strong);};
        Actor["PlayMechaHitImpact"]=[](const FLuaActorRef& R,const FVector& Position,int Stage)
        {if(auto* M=Cast<AMechaCharacter>(R.Get()))M->GetMechaCombat()->PlayWaveImpact(Position,std::clamp(Stage,1,3),false);};
        Actor["DebugMechaReceiverHit"]=[MechaOf](const FLuaActorRef& R,const FLuaActorRef& Target,float Damage,bool Strong,bool Ranged,uint64 Id)
        {
            auto& M=MechaOf(R);auto* A=Target.Get();
            if(A)for(auto* Component:A->GetComponents())if(auto* Receiver=Cast<UMechaDamageReceiverComponent>(Component))
            {
                FMechaHit Hit;Hit.Attacker=&M;Hit.Damage=Damage;Hit.bStrongFeedback=Strong;Hit.bRanged=Ranged;Hit.AttackId=Id;
                Hit.Origin=M.GetActorLocation();Hit.Position=A->GetActorLocation();Hit.Direction=(Hit.Position-Hit.Origin).GetSafeNormal();Hit.bHasOrigin=true;
                const bool Accepted=Receiver->ReceiveHit(Hit);return std::make_tuple(Accepted,int(Receiver->LastHitOutcome),Receiver->Health);
            }
            return std::make_tuple(false,0,0.f);
        };
        Actor["GetMechaAimState"]=[MechaOf](const FLuaActorRef& R)
        {
            auto& M=MechaOf(R);auto* Camera=M.GetMechaCamera();auto* C=M.GetMechaCombat();
            return std::make_tuple(Camera->GetWorldLocation(),Camera->GetWorldRotation().Quaternion().GetForwardVector(),C->GetChargeAimPoint(),M.GetActorLocation()+FVector(0,0,.5f),C->GetChargeAimDirection());
        };
        Actor["GetMechaHUDState"]=[MechaOf](const FLuaActorRef& R)
        {
            auto& M=MechaOf(R);auto* HUD=M.GetMechaHUD();const FUIRect Rect=HUD?HUD->GetCachedRect():FUIRect{};
            const auto L=FMechaHUDLayout::FromRect(Rect);auto* C=M.GetMechaCombat();
            return std::make_tuple(UMechaHUDWidget::ShouldDraw(&M),M.CanDeployBarrier(),M.CanOperate()&&C->CanStartDashSlash(),M.CanOperate()&&C->CanStartCharge(),
                Rect.W,Rect.H,L.CenterX,L.CenterY,L.LeftX,L.SkillsX,L.BottomY,L.Scale);
        };
        // Explicit diagnostic readback uses the real widget's draw list, not a mock renderer.
        Actor["GetMechaHUDDrawStats"]=[MechaOf](const FLuaActorRef& R)
        {
            auto& M=MechaOf(R);auto* HUD=M.GetMechaHUD();FUIDrawList List;
            if(HUD)HUD->Paint(List,1);
            const FUIRect Rect=HUD?HUD->GetCachedRect():FUIRect{};const auto L=FMechaHUDLayout::FromRect(Rect);
            int Red=0,CenterRed=0,CenterWhite=0,Outside=0;float RedRadius=0;
            for(const auto& V:List.GetVertices())
            {
                const float DX=V.Position.X-L.CenterX,DY=V.Position.Y-L.CenterY;
                const float Radius=std::sqrt(DX*DX+DY*DY);
                const bool IsRed=V.Color.R>.9f&&V.Color.G<.3f&&V.Color.A>.5f;
                if(IsRed){++Red;RedRadius=std::max(RedRadius,Radius);if(Radius<5*L.Scale)++CenterRed;}
                if(Radius<5*L.Scale&&V.Color.R>.8f&&V.Color.G>.8f)++CenterWhite;
                if(V.Position.X<Rect.X-.1f||V.Position.X>Rect.X+Rect.W+.1f||V.Position.Y<Rect.Y-.1f||V.Position.Y>Rect.Y+Rect.H+.1f)++Outside;
            }
            return std::make_tuple(List.GetVertices().Num(),Red,CenterRed,CenterWhite,Outside,RedRadius,L.Scale);
        };
        Actor["DebugMechaChargeHit"]=[MechaOf](const FLuaActorRef& R,bool Ranged){MechaOf(R).GetMechaCombat()->DebugChargeHit(Ranged);};
        Actor["ApplyMechaPointDamage"]=[MechaOf](const FLuaActorRef& R,const FLuaActorRef& Source,float Amount,const FVector& Origin,const FVector& Impact,uint64 Id){FMechaHit H;H.Attacker=Source.Get();H.Damage=Amount;H.Origin=Origin;H.Position=Impact;H.Direction=(Impact-Origin).GetSafeNormal();H.bHasOrigin=true;H.AttackId=Id;return MechaOf(R).GetMechaHealth()->ReceiveHit(H);};
        Actor["LaunchProjectile"]=[](const FLuaActorRef& R,const FVector& Position,const FVector& Direction){auto* P=Cast<AProjectileActor>(&Deref(R));if(!P||!std::isfinite(Direction.X)||!std::isfinite(Direction.Y)||!std::isfinite(Direction.Z)||Direction.SizeSquared()<.0001f)return false;P->Launch(Position,Direction,true);return P->IsInFlight();};
        Actor["IsProjectileInFlight"]=[](const FLuaActorRef& R){auto* P=Cast<AProjectileActor>(&Deref(R));return P&&P->IsInFlight();};
        // ---- 메카 → Lua GAS 적 ----
        // 메카 검·검기는 UMechaDamageReceiverComponent만 친다. Lua 적(EnemyCore)은 이 받개를 달고, 맞으면 주인 스크립트의
        // OnMechaHit(damage, attacker, direction, position, ranged, attackId)가 불린다. 피해가 들어갔으면 true를 돌려준다.
        // 판정 원기둥은 캡슐 크기를 따른다 (radius·halfHeight로 덮어쓸 수 있다).
        UMechaDamageReceiverComponent::ScriptHitHandler=[](UMechaDamageReceiverComponent& Receiver,const FMechaHit& Hit)->bool
        {
            AActor* Owner=Receiver.GetOwner();
            if(!Owner)return false;
            const TArray<UActorComponent*> Components=Owner->GetComponents();
            for(UActorComponent* Component:Components)
            {
                UScriptComponent* Script=Cast<UScriptComponent>(Component);
                FLuaScriptInstance* Instance=Script?Script->GetScriptInstance():nullptr;
                const sol::environment* Env=Instance?Instance->GetEnvironment():nullptr;
                if(!Env)continue;
                sol::object Fn=Env->raw_get<sol::object>("OnMechaHit");
                if(Fn.get_type()!=sol::type::function)continue;
                sol::protected_function Func=Fn.as<sol::protected_function>();
                sol::state_view L(Env->lua_state());
                sol::object Attacker=Hit.Attacker?sol::make_object(L,FLuaActorRef::Make(Hit.Attacker)):sol::make_object(L,sol::lua_nil);
                sol::protected_function_result Call=Func(Hit.Damage,Attacker,Hit.Direction,Hit.Position,Hit.bRanged,static_cast<double>(Hit.AttackId));
                if(!Call.valid()){sol::error Err=Call;KRS_LOG(Error,"[Lua] {} : OnMechaHit() Error\n{}",Instance->GetPath(),Err.what());continue;}
                const bool Accepted=Call.return_count()>0&&Call.get<sol::object>(0).is<bool>()&&Call.get<bool>(0);
                if(Call.return_count()>1&&Call.get<sol::object>(1).is<FString>())
                {
                    const auto Outcome=Call.get<FString>(1);
                    Receiver.LastHitOutcome=Outcome=="kill"?EMechaHitOutcome::Kill:Outcome=="damage"?EMechaHitOutcome::Damage:
                        Outcome=="blocked"?EMechaHitOutcome::Blocked:EMechaHitOutcome::None;
                }
                if(Accepted)return true;
            }
            return false;
        };
        Actor["AddMechaHitReceiver"]=[](const FLuaActorRef& R,sol::optional<float> Radius,sol::optional<float> HalfHeight)
        {
            AActor& Owner=Deref(R);
            UMechaDamageReceiverComponent* Receiver=nullptr;
            for(UActorComponent* C:Owner.GetComponents())
                if(auto* Found=Cast<UMechaDamageReceiverComponent>(C);Found&&Found->bForwardToScript){Receiver=Found;break;}
            if(!Receiver)Receiver=Cast<UMechaDamageReceiverComponent>(Owner.AddComponent(UMechaDamageReceiverComponent::StaticClass(),FName("LuaMechaHitReceiver")));
            if(!Receiver)return false;
            Receiver->bForwardToScript=true;
            Receiver->MaxHealth=1;Receiver->Health=1;
            if(auto* Character=Cast<ACharacter>(&Owner);Character&&Character->GetCapsuleComponent())
            {
                Receiver->HurtRadius=Character->GetCapsuleComponent()->GetScaledCapsuleRadius();
                Receiver->HurtHalfHeight=Character->GetCapsuleComponent()->GetScaledCapsuleHalfHeight();
            }
            if(Radius)Receiver->HurtRadius=*Radius;
            if(HalfHeight)Receiver->HurtHalfHeight=*HalfHeight;
            return true;
        };
        Actor["SetMechaHitReceiverEnabled"]=[](const FLuaActorRef& R,bool Enabled)
        {
            for(UActorComponent* C:Deref(R).GetComponents())
                if(auto* Receiver=Cast<UMechaDamageReceiverComponent>(C);Receiver&&Receiver->bForwardToScript)
                    Receiver->Health=Enabled?Receiver->MaxHealth:0.0f;
        };
        // 높은 곳에서 떨어진 착지처럼 다리를 깊게 굽혔다 편다 (스크립트로 옮긴 낙하 연출용)
        Actor["PlayMechaLanding"]=[MechaOf](const FLuaActorRef& R,sol::optional<float> Duration,sol::optional<float> Scale)
        {
            auto* Pose=MechaOf(R).GetMechaAnimInstance();
            if(!Pose)return false;
            Pose->RequestLanding(std::clamp(Duration.value_or(.6f),.05f,3.f),std::clamp(Scale.value_or(2.f),0.f,3.f));
            return true;
        };

        // 스킬 동작 (Mecha/MechaGAS.lua): 1 회전 베기, 2 대지 강타, 3 검풍 난무
        Actor["PlayMechaSkillPose"]=[MechaOf](const FLuaActorRef& R,int Skill,float Duration){auto* P=MechaOf(R).GetMechaAnimInstance();if(!P||Skill<1||Skill>3||!std::isfinite(Duration))return false;P->PlaySkill(Skill,Duration);return true;};
        Actor["StopMechaSkillPose"]=[MechaOf](const FLuaActorRef& R){auto* P=MechaOf(R).GetMechaAnimInstance();if(P)P->StopSkill();};
        Actor["SetMechaSkillHUD"]=[MechaOf](const FLuaActorRef& R,int Skill,float Cooldown,float MaxCooldown,bool Ready){if(Skill<1||Skill>3||!std::isfinite(Cooldown)||!std::isfinite(MaxCooldown))return;MechaOf(R).SetSkillHUDState(Skill-1,Cooldown,MaxCooldown,Ready);};
        Actor["IsMechaSkillPosing"]=[MechaOf](const FLuaActorRef& R){auto* P=MechaOf(R).GetMechaAnimInstance();return P&&P->IsSkillPlaying();};
        Actor["SetMechaDropBoost"]=[MechaOf](const FLuaActorRef& R,bool Enabled,FVector Direction){MechaOf(R).SetDropBoostPresentation(Enabled,Direction);};
        Actor["SetDropPreviewFists"]=[MechaOf](const FLuaActorRef& R,bool Enabled){auto* P=MechaOf(R).GetMechaAnimInstance();if(!P)return false;P->SetDropFistsEnabled(Enabled);return true;};
        Actor["GetDropPreviewAnchors"]=[MechaOf](const FLuaActorRef& R){auto* M=MechaOf(R).GetSkeletalMeshComponent();int H=M->FindBoneIndex("HD_Head"),C=M->FindBoneIndex("BD_Spine2");if(H<0||C<0)throw sol::error("Drop preview head/chest bone missing");return std::make_tuple(FTransform(M->GetBoneWorldMatrix(H)).Location,FTransform(M->GetBoneWorldMatrix(C)).Location);};
        Actor["GetDropPreviewEye"]=[](const FLuaActorRef& R){FMinimalViewInfo V;Deref(R).CalcCamera(0,V);return std::make_tuple(V.Location,V.Rotation);};
        Actor["SetDropPreviewFOV"]=[](const FLuaActorRef& R,float FOV){for(auto* C:Deref(R).GetComponents())if(auto* Camera=Cast<UCameraComponent>(C)){Camera->SetFieldOfView(std::clamp(FOV,45.0f,110.0f));return true;}return false;};
        Actor["SetDropPreviewFog"]=[](const FLuaActorRef& R,float Density,float Opacity){auto* A=Cast<AExponentialHeightFogActor>(R.Get());if(!A)return false;auto* F=A->GetExponentialHeightFogComponent();F->SetFogDensity(std::clamp(Density,0.0f,.2f));F->SetFogHeightFalloff(.00001f);F->SetStartDistance(1.0f);F->SetFogMaxOpacity(std::clamp(Opacity,0.0f,.97f));F->SetFogColor(FVector4(.76f,.80f,.84f,1));F->SetVisibility(Density>0);return true;};

        // 하늘 강하 자세 (MechaDrop.lua): fall 0~1 낙하 웅크림, hero 0~1 착지 웅크림
        Actor["SetMechaDropPose"]=[MechaOf](const FLuaActorRef& R,float Fall,float Hero)
        {
            auto* Pose=MechaOf(R).GetMechaAnimInstance();
            if(!Pose)return false;
            Pose->SetDropPose(Fall,Hero);
            return true;
        };
        // 기절 (MechaGAS.lua가 State.Stunned에 맞춰 부른다): seconds초 입력을 막고 기절 애니메이션. 0이면 풀고 털고 일어난다
        Actor["SetMechaStunned"]=[MechaOf](const FLuaActorRef& R,float Seconds)
        {
            MechaOf(R).SetMechaStunned(Seconds);
            return true;
        };
        // 남은 기절 시간 (초, 0이면 기절 아님)
        Actor["GetMechaStunRemaining"]=[MechaOf](const FLuaActorRef& R)
        {
            return MechaOf(R).GetMechaStunRemaining();
        };
        // 메카 공격·스킬 상태 (GAS 어빌리티가 따라간다): attacking, combo, chargeSkill, bladeActive, quickBoosting, assaulting, destroyed
        // 이름 주의: 아래 디버그 패널용 GetMechaCombatState(Combo, Elapsed, ...)와 겹치면 뒤에 등록된 쪽이 덮어쓴다
        Actor["GetMechaGASState"]=[MechaOf](const FLuaActorRef& R)
        {
            auto& M=MechaOf(R);auto* C=M.GetMechaCombat();auto* Move=M.GetMechaMovement();
            return std::make_tuple(C->IsAttacking(),C->Combo,C->IsChargeSkill(),C->IsBladeActive(),Move->IsQuickBoosting(),Move->IsAssaultBoosting(),M.IsMechaDestroyed());
        };
        Actor["ConfigureMechaProjectile"]=[](const FLuaActorRef& R,const FLuaActorRef& Source,float Amount,bool Hostile){auto* P=Cast<AProjectileActor>(&Deref(R));if(!P)return false;P->SetDamageSource(Source.Get(),Amount,Hostile);return true;};
        Actor["ReadMechaInput"] = [MechaOf](const FLuaActorRef& Ref) { return MechaOf(Ref).ReadMechaInput(); };
        Actor["SetMechaIntent"] = [MechaOf](const FLuaActorRef& Ref, const FVector& Move, float Yaw) { MechaOf(Ref).SetMechaIntent(Move, Yaw); };
        Actor["ApplyMovementTuning"] = [MechaOf](const FLuaActorRef& Ref, float S, float A, float B, float R) { return MechaOf(Ref).ApplyMovementTuning(S, A, B, R); };
        Actor["ApplyCameraTuning"] = [MechaOf](const FLuaActorRef& Ref, float D, float H, float F) { return MechaOf(Ref).ApplyCameraTuning(D, H, F); };
        Actor["ApplyBoostViewTuning"] = [MechaOf](const FLuaActorRef& Ref, float QuickFOV, float LaunchFOV, float CruiseFOV,
            float QuickBlur, float LaunchBlur, float CruiseBlur, float AttackTime, float ReleaseTime, float SettleTime) {
            return MechaOf(Ref).ApplyBoostViewTuning(QuickFOV, LaunchFOV, CruiseFOV,
                QuickBlur, LaunchBlur, CruiseBlur, AttackTime, ReleaseTime, SettleTime);
        };

        Actor["ApplyCameraResponseTuning"] = [MechaOf](const FLuaActorRef& Ref, float S, float F, float Front, float Side, float Back, float Vertical, float Blend) {
            return MechaOf(Ref).ApplyCameraResponseTuning(S, F, Front, Side, Back, Vertical, Blend);
        };
        Actor["NotifyCameraBoost"] = [MechaOf](const FLuaActorRef& Ref, float Duration) { MechaOf(Ref).NotifyCameraBoost(Duration); };
        Actor["ResetMechaCamera"] = [MechaOf](const FLuaActorRef& Ref) { MechaOf(Ref).ResetMechaCamera(); };
        Actor["GetMechaCameraState"] = [MechaOf](const FLuaActorRef& Ref) {
            auto* Arm = MechaOf(Ref).GetMechaCameraArm();
            return std::make_tuple(Arm->GetLagOffset(), Arm->GetResponseAlpha(), Arm->IsCameraBlocked(), Arm->GetCameraPosition());
        };

        Actor["SetMechaPoseBoneOffset"] = [MechaOf](const FLuaActorRef& Ref, const FString& Name, const FVector& Degrees) {
            auto* Pose = MechaOf(Ref).GetMechaAnimInstance(); return Pose && Pose->SetBoneOffset(Name, Degrees);
        };
        Actor["SetMechaPoseResponse"] = [MechaOf](const FLuaActorRef& Ref, float Lean, float Bend, float Rate) {
            auto* Pose = MechaOf(Ref).GetMechaAnimInstance(); return Pose && Pose->SetResponse(Lean,Bend,Rate);
        };

        Actor["GetMechaBonePose"] = [MechaOf](const FLuaActorRef& Ref, const FString& Name) {
            auto* Mesh = MechaOf(Ref).GetSkeletalMeshComponent();
            const int Index = Mesh->FindBoneIndex(Name);
            if (Index < 0) throw sol::error("GetMechaBonePose: unknown bone");
            return std::make_tuple(FTransform(Mesh->GetBoneComponentMatrix(Index)).Location,
                FTransform(Mesh->GetBones()[Index].InverseBindPose.Inverse()).Location);
        };

        Actor["ApplyMechaAssaultCameraTuning"] = [MechaOf](const FLuaActorRef& Ref,float Start,float Follow,float Time,float Forward,float Side,float Roll,float Enter,float Exit) {
            return MechaOf(Ref).GetMechaCameraArm()->ApplyAssaultTuning(Start,Follow,Time,Forward,Side,Roll,Enter,Exit);
        };
        Actor["GetMechaAssaultCameraState"] = [MechaOf](const FLuaActorRef& Ref) {
            auto* Arm=MechaOf(Ref).GetMechaCameraArm();
            return std::make_tuple(Arm->GetAssaultAlpha(),Arm->GetAssaultStartRemaining(),Arm->GetTargetCameraRoll(),Arm->GetAppliedFollowRate());
        };
        Actor["ApplyMechaCameraMotionTuning"] = [MechaOf](const FLuaActorRef& Ref, float Roll, float Boost, float Enter, float Exit, float AirFollow, float Rise, float Fall) {
            return MechaOf(Ref).GetMechaCameraArm()->ApplyMotionTuning(Roll,Boost,Enter,Exit,AirFollow,Rise,Fall);
        };
        Actor["SetMechaDirectionalPose"] = [MechaOf](const FLuaActorRef& Ref, float Side, float Yaw, float Back) {
            auto* Pose=MechaOf(Ref).GetMechaAnimInstance(); return Pose && Pose->SetDirectionalPose(Side,Yaw,Back);
        };
        Actor["SetAC6LocomotionEnabled"] = [MechaOf](const FLuaActorRef& Ref, bool Enabled) {
            auto* Pose=MechaOf(Ref).GetMechaAnimInstance();return Pose && Pose->SetAC6LocomotionEnabled(Enabled);
        };
        Actor["ApplyAC6CameraFraming"] = [MechaOf](const FLuaActorRef& Ref, bool Enabled,float Height,float Distance) {
            return MechaOf(Ref).GetMechaCameraArm()->ApplyAC6Framing(Enabled,Height,Distance);
        };
        Actor["GetAC6CameraFramingAlpha"] = [MechaOf](const FLuaActorRef& Ref) {
            return MechaOf(Ref).GetMechaCameraArm()->GetAC6FramingAlpha();
        };
        Actor["GetAC6LocomotionState"] = [MechaOf](const FLuaActorRef& Ref) {
            auto* Pose=MechaOf(Ref).GetMechaAnimInstance();
            return std::make_tuple(Pose && Pose->IsAC6LocomotionEnabled(),Pose?Pose->GetAC6ClipId():0,Pose?Pose->GetAC6BlendWeight():0.f);
        };
        Actor["GetMechaMotionState"] = [MechaOf](const FLuaActorRef& Ref) {
            auto* Arm=MechaOf(Ref).GetMechaCameraArm(); auto* Pose=MechaOf(Ref).GetMechaAnimInstance();
            return std::make_tuple(Arm->GetCameraRoll(),Arm->GetAirAlpha(),Arm->GetViewRotation(),Pose ? Pose->GetStanceYaw() : 0.0f,Pose ? Pose->GetSideLean() : 0.0f);
        };

        Actor["IsQuickBoostKeyDown"] = [MechaOf](const FLuaActorRef& Ref) { return MechaOf(Ref).IsQuickBoostKeyDown(); };
        Actor["TryQuickBoost"] = [MechaOf](const FLuaActorRef& Ref,const FVector& Direction) { return MechaOf(Ref).RequestQuickBoost(Direction); };
        Actor["ApplyQuickBoostTuning"] = [MechaOf](const FLuaActorRef& Ref,float Speed,float Duration,float Cooldown) { return MechaOf(Ref).GetMechaMovement()->ApplyQuickBoostTuning(Speed,Duration,Cooldown); };
        Actor["GetQuickBoostState"] = [MechaOf](const FLuaActorRef& Ref) {
            auto* Move=MechaOf(Ref).GetMechaMovement();
            return std::make_tuple(Move->IsQuickBoosting(),Move->GetQuickBoostCooldown(),Move->Velocity,Move->GetQuickBoostDirection());
        };

        Actor["PlayMechaFallCutscene"] = [](const FLuaActorRef& R) { auto* C=Cast<AMechaFallCutscene>(R.Get()); return C && C->PlayCutscene(); };
        Actor["SkipMechaFallCutscene"] = [](const FLuaActorRef& R) { if(auto* C=Cast<AMechaFallCutscene>(R.Get()))C->SkipCutscene(); };
        Actor["GetMechaFallCutsceneState"] = [](const FLuaActorRef& R) { auto* C=Cast<AMechaFallCutscene>(R.Get()); return std::make_tuple(C && C->IsPlayingCutscene(),C?C->GetCutsceneTime():0.0f,C?C->GetImpactCount():0,C?C->GetWaveHitCount():0,C && C->HasCinematicControl(),C && C->IsPlayerInputBlocked()); };
        Actor["ReadMechaActionInput"]=[MechaOf](const FLuaActorRef& R){return MechaOf(R).ReadMechaActionInput();};
        Actor["TryMechaJump"]=[MechaOf](const FLuaActorRef& R){return MechaOf(R).TryMechaJump();};
        Actor["SetMechaAscendHeld"]=[MechaOf](const FLuaActorRef& R,bool V){MechaOf(R).SetMechaAscendHeld(V);};
        Actor["TryMechaAssault"]=[MechaOf](const FLuaActorRef& R){return MechaOf(R).TryMechaAssault();};
        Actor["StopMechaAssault"]=[MechaOf](const FLuaActorRef& R,const FString& Why){MechaOf(R).StopMechaAssault(Why);};
        Actor["IsMechaAssaulting"]=[MechaOf](const FLuaActorRef& R){return MechaOf(R).GetMechaMovement()->IsAssaultBoosting();};
        Actor["ApplyMechaFlightTuning"]=[MechaOf](const FLuaActorRef& R,float J,float T,float M,float Air,float S,float A,float Turn,float B){return MechaOf(R).GetMechaMovement()->ApplyFlightTuning(J,T,M,Air,S,A,Turn,B);};
        Actor["ApplyMechaEnergyTuning"]=[MechaOf](const FLuaActorRef& R,float M,float Q,float Rise,float AB,float G,float Air,float D){return MechaOf(R).GetMechaEnergy()->Configure(M,Q,Rise,AB,G,Air,D);};
        Actor["ConfigureAssaultFlight"] = [MechaOf](const FLuaActorRef& Ref, bool Enabled, float Clearance, float Speed, float Acceleration) {
            return MechaOf(Ref).GetMechaMovement()->ConfigureAssaultFlight(Enabled, Clearance, Speed, Acceleration);
        };
        Actor["ConfigureMechaBoostCosts"] = [MechaOf](const FLuaActorRef& Ref, float StartCost, float EmptyDelay) {
            return MechaOf(Ref).GetMechaEnergy()->ConfigureBoostCosts(StartCost, EmptyDelay);
        };
        Actor["SetAssaultDescentHeld"] = [MechaOf](const FLuaActorRef& Ref, bool Held) {
            MechaOf(Ref).GetMechaMovement()->SetAssaultDescentHeld(Held);
        };
        Actor["GetMechaFlightState"]=[MechaOf](const FLuaActorRef& R){auto& M=MechaOf(R);return std::make_tuple(M.GetMechaMovement()->GetDriveLabel(),M.GetMechaEnergy()->GetCurrent(),M.GetMechaEnergy()->GetRechargeWait(),M.GetMechaMovement()->Velocity,M.GetMechaMovement()->GetLastMessage());};
        Actor["RefillMechaEnergy"]=[MechaOf](const FLuaActorRef& R){MechaOf(R).GetMechaEnergy()->Refill();};
        Actor["DrainMechaEnergy"]=[MechaOf](const FLuaActorRef& R)
        {
            auto& M=MechaOf(R);M.GetMechaEnergy()->Drain();M.GetMechaMovement()->InterruptBoostsForEmp();
        };
        Actor["SetMechaEmpDisabled"]=[MechaOf](const FLuaActorRef& R,bool Disabled)
        {
            auto& M=MechaOf(R);M.GetMechaEnergy()->SetEmpDisabled(Disabled);
            if(Disabled){M.GetMechaEnergy()->Drain();M.GetMechaMovement()->InterruptBoostsForEmp();}
        };
        Actor["UpdateBossShieldDome"]=[](const FLuaActorRef& R,float Radius,float Fraction,float Seconds,bool Hit)
        {
            auto* Dome=Cast<ABossShieldDome>(&Deref(R));
            if(!Dome)throw sol::error("UpdateBossShieldDome: requires ABossShieldDome");
            Dome->UpdateShield(Radius,Fraction,Seconds,Hit);
        };
        Actor["FlashBossShieldDome"]=[](const FLuaActorRef& R)
        {
            if(auto* Dome=Cast<ABossShieldDome>(&Deref(R)))Dome->FlashShield();
        };
        Actor["ConfigureBossCeilingField"]=[](const FLuaActorRef& R,float Radius)
        {
            if(auto* Dome=Cast<ABossShieldDome>(&Deref(R)))Dome->ConfigureCeiling(Radius);
        };
        // Shield dome only: wrap the boss mesh in a purple shell that follows its pose.
        Actor["ConfigureBossShieldShell"]=[](const FLuaActorRef& R,const FLuaActorRef& Boss,const FString& MeshName)
        {
            if(auto* Dome=Cast<ABossShieldDome>(&Deref(R)))Dome->ConfigureShell(Boss.Get(),MeshName);
        };
        // Ceiling field only: a short lightning bolt from the cables down to WorldTarget.
        Actor["StrikeBossCeiling"]=[](const FLuaActorRef& R,const FVector& Target)
        {
            if(auto* Dome=Cast<ABossShieldDome>(&Deref(R)))Dome->Strike(Target);
        };
        Actor["SetMechaInfiniteEnergy"]=[MechaOf](const FLuaActorRef& R,bool V){MechaOf(R).GetMechaEnergy()->SetInfinite(V);};
        Actor["SetMechaControlRotation"]=[MechaOf](const FLuaActorRef& R,const FRotator& Rot){if(auto* PC=MechaOf(R).GetController())PC->ControlRotation=Rot;};
        Actor["GetMechaDebugState"]=[MechaOf](const FLuaActorRef& R){auto* W=MechaOf(R).GetMovementDebugWidget();return std::make_tuple(W&&W->IsInViewport(),W?W->GetDrawVertexCount():0,MechaOf(R).IsDebugControlsOpen());};
        Actor["SetMechaDebugControls"]=[MechaOf](const FLuaActorRef& R,bool V){MechaOf(R).SetDebugControlsOpen(V);};
        Actor["ResetMechaMovement"]=[MechaOf](const FLuaActorRef& R){MechaOf(R).DebugResetMovement();};

        Actor["ActivateMechaDebugControl"]=[MechaOf](const FLuaActorRef& R,int Index){auto* W=MechaOf(R).GetMovementDebugWidget();return W&&W->ActivateControl(Index);};

        Actor["SetMechaAttackHeld"]=[MechaOf](const FLuaActorRef& R,bool Held){MechaOf(R).GetMechaCombat()->SetAttackHeld(Held);};
        Actor["GetMechaSwordTrailState"]=[MechaOf](const FLuaActorRef& R){auto* C=MechaOf(R).GetMechaCombat();return std::make_tuple(C->GetSwordTrailParticles(),C->GetSwordTrailSamples(),C->GetSwordTrailColor());};
        Actor["GetMechaCombatExtendedState"]=[MechaOf](const FLuaActorRef& R){auto& M=MechaOf(R);auto* C=M.GetMechaCombat();auto* V=M.GetMechaMovement();int Visible=0;for(auto* T:C->Targets())if(auto* D=Cast<AMechaTrainingDummy>(T->GetOwner()))if(D->IsDummyVisible())++Visible;return std::make_tuple(C->IsAttackHeld(),V->IsAttackGliding(),V->GetAttackGlideElapsed(),V->GetAttackGlideEntrySpeed(),Visible,C->GetGripWorld(),C->GetBladeTipWorld(),C->GetGripError(),C->GetTipError());};
        Actor["TryMechaAttack"]=[MechaOf](const FLuaActorRef& R){return MechaOf(R).GetMechaCombat()->RequestAttack();};
        Actor["GetMechaAttackAnimationState"]=[MechaOf](const FLuaActorRef& R){auto& M=MechaOf(R);auto* A=M.GetMechaAnimInstance();auto* C=M.GetMechaCombat();return std::make_tuple(A&&A->HasAttackSequence(),A?A->GetAttackAnimationTime():0.0f,A?A->GetAttackBlendWeight():0.0f,C->IsBladeActive(),C->GetSampledBladeError(),A?A->GetAttackClipIndex():0,A?A->GetPreviousClipIndex():0,C->Windup+C->Active+C->Recovery,C->GetChainTime(),C->HasCalibratedGrip());};
        Actor["GetMechaCombatState"]=[MechaOf](const FLuaActorRef& R){auto* C=MechaOf(R).GetMechaCombat();return std::make_tuple(C->Combo,C->Elapsed,C->bQueued,C->HitCount,C->DuplicateCount,C->AttackId,C->Message);};
        Actor["SpawnMechaTargets"]=[MechaOf](const FLuaActorRef& R,int Preset){MechaOf(R).GetMechaCombat()->SpawnTargets(Preset);};
        Actor["ResetMechaTargets"]=[MechaOf](const FLuaActorRef& R){MechaOf(R).GetMechaCombat()->ResetTargets();};
        Actor["GetMechaTargetStats"]=[MechaOf](const FLuaActorRef& R){auto T=MechaOf(R).GetMechaCombat()->Targets();float Health=0;int Hits=0,Dead=0;for(auto* V:T){Health+=V->Health;Hits+=V->HitCount;if(V->Health<=0)++Dead;}return std::make_tuple(T.Num(),Health,Hits,Dead);};
        Actor["ApplyMechaCombatTuning"]=[MechaOf](const FLuaActorRef& R,float W,float A,float Recovery,float Damage,float Lunge,float Assist,float Length,float Radius){
            for(float V:{W,A,Recovery,Damage,Lunge,Assist,Length,Radius})if(!std::isfinite(V))return false;
            if(W<.05f||W>1||A<.05f||A>1||Recovery<.05f||Recovery>2||Damage<=0||Damage>10000||Lunge<0||Lunge>4||Assist<0||Assist>45||Length<.5f||Length>5||Radius<.05f||Radius>1)return false;
            auto* C=MechaOf(R).GetMechaCombat();if(C->IsAttacking())return false;C->SetTiming(W,A,Recovery);C->Damage=Damage;C->ApproachDistance=Lunge;C->AssistAngle=Assist;C->BladeLength=Length;C->BladeRadius=Radius;return true;
        };
        // ---- 태그 ----
		Actor["Tags"] = sol::property(
			[](const FLuaActorRef& Ref) { return Deref(Ref).GetTags(); },
			[](const FLuaActorRef& Ref, const FString& Tags) { Deref(Ref).SetTags(Tags); });
		Actor["HasTag"] = [](const FLuaActorRef& Ref, const FString& Tag)
		{
			const AActor* Target = Ref.Get();
			return Target && Target->HasTag(Tag);
		};
		Actor["AddTag"] = [](const FLuaActorRef& Ref, const FString& Tag) { Deref(Ref).AddTag(Tag); };
		Actor["RemoveTag"] = [](const FLuaActorRef& Ref, const FString& Tag) { Deref(Ref).RemoveTag(Tag); };

		// ---- 캐릭터 이동 ----
		Actor["Jump"] = [](const FLuaActorRef& Ref) { CharacterOf(Ref, "Jump").Jump(); };
		Actor["StopJumping"] = [](const FLuaActorRef& Ref) { CharacterOf(Ref, "StopJumping").StopJumping(); };
		Actor["SetJumpZVelocity"] = [](const FLuaActorRef& Ref, float Value)
		{
			if (!std::isfinite(Value) || Value < 0.0f) throw sol::error("SetJumpZVelocity: invalid velocity.");
			MovementOf(Ref, "SetJumpZVelocity").JumpZVelocity = Value;
		};
		Actor["GetCapsuleHalfHeight"] = [](const FLuaActorRef& Ref)
		{
			auto* Capsule = CharacterOf(Ref, "GetCapsuleHalfHeight").GetCapsuleComponent();
			if (!Capsule) throw sol::error("GetCapsuleHalfHeight: capsule missing.");
			return Capsule->CapsuleHalfHeight;
		};
		// 캡슐 반지름 바꾸기 (몸집을 키운 보스 등). 겹침 검사 없이 바로 바꾼다: 넓은 곳에서 시작할 때 부른다
		Actor["SetCapsuleRadius"] = [](const FLuaActorRef& Ref, float Radius)
		{
			ACharacter& Character = CharacterOf(Ref, "SetCapsuleRadius");
			auto* Capsule = Character.GetCapsuleComponent();
			if (!Capsule || !std::isfinite(Radius) || Radius <= 0.0f) return false;
			const float ScaleX = std::abs(Capsule->GetWorldScale3D().X);
			if (ScaleX < 1.e-6f) return false;
			Capsule->CapsuleRadius = std::min(Radius / ScaleX, Capsule->CapsuleHalfHeight);
			Capsule->UpdateBodySetup();
			// PhysX 모양도 새 반지름으로 다시 만든다. 안 하면 다른 캐릭터는 옛 (작은) 캡슐에 막히는데
			// 이 캐릭터의 이동 sweep은 새 (큰) 반지름으로 겹침을 풀어서, 앞에서 미는 쪽으로 계속 밀려난다.
			Capsule->RecreatePhysicsState();
			return true;
		};
		// Keep the feet in place when crouching; sweep the added top volume before standing.
		Actor["TrySetCapsuleHalfHeight"] = [](const FLuaActorRef& Ref, float HalfHeight)
		{
			ACharacter& Character = CharacterOf(Ref, "TrySetCapsuleHalfHeight");
			auto* Capsule = Character.GetCapsuleComponent();
			if (!Capsule || !std::isfinite(HalfHeight) || HalfHeight <= 0.0f) return false;
			const float ScaleZ = std::abs(Capsule->GetWorldScale3D().Z);
			if (ScaleZ < 1.e-6f) return false;
			const float OldHalf = Capsule->GetScaledCapsuleHalfHeight();
			const float Radius = Capsule->GetScaledCapsuleRadius();
			const float NewHalf = std::max(HalfHeight * ScaleZ, Radius);
			const float Difference = NewHalf - OldHalf;
			if (std::abs(Difference) < 1.e-5f) return true;
			if (Difference > 0.0f)
			{
				UWorld* World = Character.GetWorld();
				if (!World) return false;
				FCollisionQueryParams Params(&Character);
				FCollisionResponseParams Responses;
				Capsule->InitSweepCollisionParams(Params, Responses);
				const FVector Top = Capsule->GetWorldLocation() + FVector(0, 0, OldHalf - Radius);
				FHitResult Hit;
				if (World->SweepSingle(FRay(Top, FVector(0, 0, 1)), Difference * 2.0f,
					std::max(Radius - 0.002f, 0.001f), Hit, Capsule->GetCollisionObjectType(), Params, Responses))
					return false;
			}
			Capsule->CapsuleHalfHeight = NewHalf / ScaleZ;
			Capsule->UpdateBodySetup();
			Capsule->SetWorldLocation(Capsule->GetWorldLocation() + FVector(0, 0, Difference), false);
			Capsule->RecreatePhysicsState();
			return true;
		};
		Actor["AddMovementInput"] = [](const FLuaActorRef& Ref, const FVector& Direction, sol::optional<float> Scale)
		{
			APawn* Pawn = Cast<APawn>(&Deref(Ref));
			if (!Pawn) throw sol::error("AddMovementInput: actor is not a Pawn.");
			Pawn->AddMovementInput(Direction, Scale.value_or(1.0f));
		};
		Actor["SetMaxWalkSpeed"] = [](const FLuaActorRef& Ref, float Speed)
		{
			if (!std::isfinite(Speed) || Speed < 0.0f) throw sol::error("SetMaxWalkSpeed: speed must be >= 0.");
			MovementOf(Ref, "SetMaxWalkSpeed").MaxWalkSpeed = Speed;
		};
		Actor["GetMaxWalkSpeed"] = [](const FLuaActorRef& Ref) { return MovementOf(Ref, "GetMaxWalkSpeed").MaxWalkSpeed; };
		Actor["StopMovement"] = [](const FLuaActorRef& Ref) { MovementOf(Ref, "StopMovement").StopMovementImmediately(); };
		Actor["SetGameplayInputEnabled"] = [](const FLuaActorRef& Ref, bool Enabled)
		{
			APawn* Pawn = Cast<APawn>(&Deref(Ref));
			if (!Pawn) throw sol::error("SetGameplayInputEnabled: actor is not a Pawn.");
			Pawn->SetGameplayInputEnabled(Enabled);
		};
		// World m/s, consumed by the next movement update. Does not bypass sweeps or gravity.
		Actor["OverrideGroundVelocity"] = [](const FLuaActorRef& Ref, const FVector& Velocity)
		{
			if (!std::isfinite(Velocity.X) || !std::isfinite(Velocity.Y))
				throw sol::error("OverrideGroundVelocity: velocity must be finite.");
			MovementOf(Ref, "OverrideGroundVelocity").OverrideGroundVelocity(Velocity);
		};
		Actor["IsOnGround"] = [](const FLuaActorRef& Ref) { return MovementOf(Ref, "IsOnGround").IsMovingOnGround(); };
		Actor["SetCapsuleAirCollisionEnabled"] = [](const FLuaActorRef& Ref, bool Enabled)
		{
			MovementOf(Ref, "SetCapsuleAirCollisionEnabled").SetCapsuleAirCollisionEnabled(Enabled);
		};
		Actor["GetAirWallContactNormal"] = [](const FLuaActorRef& Ref) -> sol::optional<FVector>
		{
			const auto Normal = MovementOf(Ref, "GetAirWallContactNormal").GetAirWallContactNormal();
			if (Normal) return *Normal;
			return {};
		};
		Actor["GetAirWallContact"] = [](const FLuaActorRef& Ref, sol::this_state State) -> sol::object
		{
			sol::state_view LuaState(State);
			const auto& Movement = MovementOf(Ref, "GetAirWallContact");
			const auto Normal = Movement.GetAirWallContactNormal();
			if (!Normal) return sol::make_object(LuaState, sol::lua_nil);
			sol::table Contact = LuaState.create_table();
			Contact["Normal"] = *Normal;
			Contact["Velocity"] = Movement.GetAirWallContactVelocity();
			Contact["Forward"] = Movement.GetAirWallContactForward();
			return sol::make_object(LuaState, Contact);
		};
		Actor["FaceHorizontalDirection"] = [](const FLuaActorRef& Ref, const FVector& Direction)
		{
			if (!std::isfinite(Direction.X) || !std::isfinite(Direction.Y))
				throw sol::error("FaceHorizontalDirection: invalid direction.");
			if (Direction.X * Direction.X + Direction.Y * Direction.Y <= 1.e-8f) return;
			ACharacter& Character = CharacterOf(Ref, "FaceHorizontalDirection");
			FRotator Rotation = Character.GetActorRotation();
			Rotation.Yaw = std::atan2(Direction.Y, Direction.X) * 180.0f / 3.14159265358979323846f;
			if (auto* Root = Character.GetRootComponent()) Root->SetWorldRotation(Rotation, false);
			if (auto* Controller = Character.GetController()) Controller->ControlRotation.Yaw = Rotation.Yaw;
		};
		Actor["ProbeCapsuleWall"] = [](const FLuaActorRef& Ref, const FVector& Direction, float Distance) -> sol::optional<FVector>
		{
			if (!std::isfinite(Direction.X) || !std::isfinite(Direction.Y)
				|| !std::isfinite(Distance) || Distance <= 0.0f)
				throw sol::error("ProbeCapsuleWall: invalid direction or distance.");
			const auto Normal = MovementOf(Ref, "ProbeCapsuleWall").ProbeCapsuleWall(Direction, Distance);
			if (Normal) return *Normal;
			return {};
		};
		Actor["ProbeMovementObstacle"] = [](const FLuaActorRef& Ref, const FVector& Direction, float Distance) -> sol::optional<FVector>
		{
			if (!std::isfinite(Direction.X) || !std::isfinite(Direction.Y)
				|| !std::isfinite(Distance) || Distance <= 0.0f)
				throw sol::error("ProbeMovementObstacle: invalid direction or distance.");
			const auto Normal = MovementOf(Ref, "ProbeMovementObstacle").ProbeMovementObstacle(Direction, Distance);
			if (Normal) return *Normal;
			return {};
		};
		Actor["OverrideAirVelocity"] = [](const FLuaActorRef& Ref, const FVector& Velocity, float GravityScale)
		{
			if (!std::isfinite(Velocity.X) || !std::isfinite(Velocity.Y) || !std::isfinite(Velocity.Z)
				|| !std::isfinite(GravityScale) || GravityScale < 0.0f)
				throw sol::error("OverrideAirVelocity: invalid velocity or gravity scale.");
			MovementOf(Ref, "OverrideAirVelocity").OverrideAirVelocity(Velocity, GravityScale);
		};
		Actor["IsFalling"] = [](const FLuaActorRef& Ref) { return MovementOf(Ref, "IsFalling").IsFalling(); };
		Actor["Launch"] = [](const FLuaActorRef& Ref, const FVector& Direction, float Strength)
		{
			CharacterOf(Ref, "Launch").LaunchCharacter(Direction, Strength);
		};
		Actor["StartRagdoll"] = [](const FLuaActorRef& Ref) { return CharacterOf(Ref, "StartRagdoll").StartRagdoll(); };
		Actor["StopRagdoll"] = [](const FLuaActorRef& Ref) { CharacterOf(Ref, "StopRagdoll").StopRagdoll(); };
		Actor["IsRagdoll"] = [](const FLuaActorRef& Ref)
		{
			USkeletalMeshComponent* Mesh = CharacterOf(Ref, "IsRagdoll").GetSkeletalMeshComponent();
			return Mesh && Mesh->IsRagdollActive();
		};

		// ---- 방향·표시·충돌 ----
		Actor["GetForwardVector"] = [](const FLuaActorRef& Ref)
		{
			USceneComponent* Root = Deref(Ref).GetRootComponent();
			if (!Root) return FVector(1.0f, 0.0f, 0.0f);
			const FMatrix World = Root->GetWorldMatrix();
			return FVector(World[0][0], World[0][1], World[0][2]).GetSafeNormal();
		};
		Actor["SetVisible"] = [](const FLuaActorRef& Ref, bool bVisible)
		{
			if (USceneComponent* Root = Deref(Ref).GetRootComponent())
				Root->SetVisibility(bVisible, true);
		};
		Actor["StartCorpseDissolve"] = [](const FLuaActorRef& Ref, float Duration)
		{
			if (auto* Character = Cast<ACharacter>(&Deref(Ref)))
			{
				if (auto* Mesh = Character->GetSkeletalMeshComponent())
					Mesh->StartPreviewDissolve(Duration, FVector4(0.22f, 0.32f, 0.38f, 1.0f));
			}
		};
		// 루트가 충돌 도형(Character는 캡슐)일 때 그 충돌을 켜고 끈다.
		Actor["SetCollisionEnabled"] = [](const FLuaActorRef& Ref, bool bEnabled)
		{
			UPrimitiveComponent* Root = Cast<UPrimitiveComponent>(Deref(Ref).GetRootComponent());
			if (!Root) throw sol::error("SetCollisionEnabled: root component is not a primitive.");
			Root->SetCollisionEnabled(bEnabled ? ECollisionEnabled::QueryAndPhysics : ECollisionEnabled::NoCollision);
		};
		// 캐릭터가 다른 캐릭터(Pawn, 스포너 적의 Destructible)를 몸으로 막을지 정한다. 죽는 애니메이션 동안 길을 막지 않게 끈다.
		// 바닥·벽·총알 충돌은 그대로다
		Actor["SetBlocksPawns"] = [](const FLuaActorRef& Ref, bool bBlock)
		{
			ACharacter& Character = CharacterOf(Ref, "SetBlocksPawns");
			const ECollisionResponse Response = bBlock ? ECollisionResponse::Block : ECollisionResponse::Ignore;
			if (UCapsuleComponent* Capsule = Character.GetCapsuleComponent())
			{
				Capsule->SetCollisionResponseToChannel(ECollisionChannel::Pawn, Response);
				Capsule->SetCollisionResponseToChannel(ECollisionChannel::Destructible, Response);
			}
			if (USkeletalMeshComponent* Mesh = Character.GetSkeletalMeshComponent())
				Mesh->SetCollisionResponseToChannel(ECollisionChannel::Destructible, Response);
		};

		// ---- 수명 ----
		// Seconds 뒤에 Destroy한다. 0 이하면 다음 정리 시점에 바로 지운다.
		Actor["SetLifeSpan"] = [](const FLuaActorRef& Ref, float Seconds)
		{
			Deref(Ref);
			for (FTimedDestroy& Entry : TimedDestroys)
			{
				if (Entry.Ref.UUID == Ref.UUID && Entry.Ref.World == Ref.World)
				{
					Entry.ExpireTime = EngineTimer::GetTotalTime() + Seconds;
					return;
				}
			}
			TimedDestroys.Add({ Ref, EngineTimer::GetTotalTime() + Seconds });
		};

		// ---- 스크립트 간 메시지 ----
		// target:SendMessage("OnDamage", 10, obj) → target에 붙은 모든 스크립트의 OnDamage(10, obj)를 붙인 순서대로 부른다.
		// 처음으로 값을 돌려준 핸들러의 첫 반환값을 돌려준다. 받은 핸들러가 없거나 액터가 없으면 nil.
		Actor["SendMessage"] = [](const FLuaActorRef& Ref, sol::this_state State, const std::string& Name,
			sol::variadic_args Args) -> sol::object
		{
			lua_State* L = State;
			AActor* Target = Ref.Get();
			if (!Target)
				return sol::make_object(L, sol::lua_nil);

			const std::vector<sol::object> Values(Args.begin(), Args.end());
			sol::object Result = sol::make_object(L, sol::lua_nil);

			// 핸들러가 컴포넌트를 추가하거나 지워도 안전하도록 복사본을 돈다.
			const TArray<UActorComponent*> Components = Target->GetComponents();
			for (UActorComponent* Component : Components)
			{
				UScriptComponent* Script = Cast<UScriptComponent>(Component);
				FLuaScriptInstance* Instance = Script ? Script->GetScriptInstance() : nullptr;
				const sol::environment* Env = Instance ? Instance->GetEnvironment() : nullptr;
				if (!Env)
					continue;

				sol::object Fn = Env->raw_get<sol::object>(Name);
				if (Fn.get_type() != sol::type::function)
					continue;

				// 코루틴 안에서 불려도 안전하도록 호출한 쪽 스레드에서 실행한다.
				Fn.push(L);
				sol::protected_function Func(L, -1);
				lua_pop(L, 1);

				sol::protected_function_result Call = Func(sol::as_args(Values));
				if (!Call.valid())
				{
					sol::error Err = Call;
					KRS_LOG(Error, "[Lua] {} : {}() Message Error\n{}", Instance->GetPath(), Name, Err.what());
					continue;
				}
				if (Result.get_type() == sol::type::lua_nil && Call.return_count() > 0)
					Result = Call.get<sol::object>(0);
			}
			return Result;
		};

		// ---- 데칼 (DecalComponent가 붙은 액터) ----
		Actor["SetDecalTexture"] = [](const FLuaActorRef& Ref, const FString& TexturePath, sol::optional<float> R,
			sol::optional<float> G, sol::optional<float> B, sol::optional<float> A)
		{
			const FVector4 Color(R.value_or(1.0f), G.value_or(1.0f), B.value_or(1.0f), A.value_or(1.0f));
			UMaterialInterface* Material = GetTintedTextureMaterial(TexturePath, Color);
			if (!Material) throw sol::error("SetDecalTexture: cannot load texture " + TexturePath);
			DecalOf(Ref, "SetDecalTexture").SetDecalMaterial(Material);
		};
		// (투영 깊이, 가로, 세로) 월드 스케일
		Actor["SetDecalSize"] = [](const FLuaActorRef& Ref, const FVector& Size)
		{
			DecalOf(Ref, "SetDecalSize").SetWorldScale3D(Size);
		};
		Actor["SetDecalFade"] = [](const FLuaActorRef& Ref, float Delay, float FadeIn, float Visible, float FadeOut)
		{
			DecalOf(Ref, "SetDecalFade").SetFadeTiming(
				std::max(0.0f, Delay), std::max(0.0f, FadeIn), std::max(0.0f, Visible), std::max(0.0f, FadeOut));
		};
	}

	void RegisterGameplayWorld(sol::state& Lua)
	{
		// 거리순으로 정렬한 액터 목록. Tag를 주면 그 태그가 있는 액터만.
		Lua.set_function("FindActorsInRadius",
			[](sol::this_environment Env, sol::this_state State, const FVector& Center, float Radius, sol::optional<FString> Tag)
			{
				UWorld* World = WorldFromEnv(Env, "FindActorsInRadius");
				const float RadiusSquared = Radius * Radius;
				TArray<AActor*> Actors;
				if (Tag)
				{
					for (AActor* Actor : ActorsWithTag(World, *Tag))
						if (IsValid(Actor) && (Actor->GetActorLocation() - Center).SizeSquared() <= RadiusSquared)
							Actors.Add(Actor);
				}
				else
				{
					Actors = CollectActors(World, [&](AActor* Actor)
					{
						return (Actor->GetActorLocation() - Center).SizeSquared() <= RadiusSquared;
					});
				}
				std::sort(Actors.begin(), Actors.end(), [&](AActor* A, AActor* B)
				{
					return (A->GetActorLocation() - Center).SizeSquared() < (B->GetActorLocation() - Center).SizeSquared();
				});
				return ActorsToTable(State, Actors);
			});

		Lua.set_function("GetActorsWithTag",
			[](sol::this_environment Env, sol::this_state State, const FString& Tag)
			{
				UWorld* World = WorldFromEnv(Env, "GetActorsWithTag");
				TArray<AActor*> Actors;
				for (AActor* Actor : ActorsWithTag(World, Tag))
					if (IsValid(Actor)) Actors.Add(Actor);
				return ActorsToTable(State, Actors);
			});

		// SpawnActor("Character", location, rotation?, { script = "Content/Scripts/X.lua", name = "...",
		//            tags = "Enemy", lifetime = 3.0, args = { ... } })
		// args는 생성된 액터의 스크립트가 BeginPlay에서 GetSpawnArgs()로 한 번 꺼낸다.
		Lua.set_function("SpawnActor",
			[](sol::this_environment Env, sol::this_state State, const FString& ClassName, const FVector& Location,
				sol::optional<FRotator> Rotation, sol::optional<sol::table> Options) -> sol::optional<FLuaActorRef>
			{
				UWorld* World = WorldFromEnv(Env, "SpawnActor");
				UClass* Class = FindActorClass(ClassName);
				if (!Class)
					throw sol::error("SpawnActor: unknown actor class '" + ClassName + "'.");

				const FTransform Transform(Rotation.value_or(FRotator()), Location);
				FName Name = NAME_None;
				if (Options)
					if (sol::optional<FString> InName = (*Options)["name"]; InName && !InName->empty())
						Name = FName(*InName);

				AActor* Spawned = World->SpawnActorDeferred(Class, Name, &Transform);
				if (!Spawned)
					return sol::nullopt;

				if (Options)
				{
					if (sol::optional<FString> Script = (*Options)["script"]; Script && !Script->empty())
					{
						if (UScriptComponent* ScriptComponent = Cast<UScriptComponent>(
							Spawned->AddComponent(UScriptComponent::StaticClass(), FName("LuaScript"))))
							ScriptComponent->SetScriptPath(*Script);
					}
					if (sol::optional<FString> Tags = (*Options)["tags"])
						Spawned->SetTags(*Tags);
				}
				World->FinishSpawningActor(Spawned);

				const FLuaActorRef Ref = FLuaActorRef::Make(Spawned);
				if (Options)
				{
					if (sol::optional<sol::table> Args = (*Options)["args"])
					{
						sol::state_view Lua(State);
						sol::table Pending = Lua[SpawnArgsTable].get_or_create<sol::table>();
						Pending[Ref.UUID] = *Args;
					}
					if (sol::optional<float> Lifetime = (*Options)["lifetime"]; Lifetime && *Lifetime > 0.0f)
						TimedDestroys.Add({ Ref, EngineTimer::GetTotalTime() + *Lifetime });
				}
				return Ref;
			});

		// Centered static-mesh pickup with one simulated box body. Velocity is world m/s.
		Lua.set_function("SpawnPhysicsPickup", [](sol::this_environment Env, const FString& MeshPath,
			const FVector& Location, const FRotator& Rotation, const FVector& Velocity,
			const FString& Tag, sol::optional<sol::table> Options) -> sol::optional<FLuaActorRef>
		{
			auto FiniteVector = [](const FVector& V) { return std::isfinite(V.X) && std::isfinite(V.Y) && std::isfinite(V.Z); };
			float Scale = 0.01f;
			float Mass = 3.0f;
			FVector Spin(2, 4, 1);
			if (Options)
			{
				if (sol::optional<float> Value = (*Options)["scale"]) Scale = *Value;
				if (sol::optional<float> Value = (*Options)["mass"]) Mass = *Value;
				if (sol::optional<FVector> Value = (*Options)["spin"]) Spin = *Value;
			}
			if (!FiniteVector(Location) || !FiniteVector(Velocity) || !FiniteVector(Spin)
				|| !std::isfinite(Rotation.Pitch) || !std::isfinite(Rotation.Yaw) || !std::isfinite(Rotation.Roll)
				|| !std::isfinite(Scale) || Scale <= 0 || !std::isfinite(Mass) || Mass <= 0)
				throw sol::error("SpawnPhysicsPickup: invalid transform or physics settings.");
			UWorld* World = WorldFromEnv(Env, "SpawnPhysicsPickup");
			UStaticMesh* Mesh = UAssetManager::GetAssetByPath<UStaticMesh>(MeshPath);
			if (!Mesh) throw sol::error("SpawnPhysicsPickup: cannot load " + MeshPath);
			const FBox& Bounds = Mesh->GetMeshData().AABB;
			const FVector Center = (Bounds.Min + Bounds.Max) * (0.5f * Scale);
			FVector Extent = (Bounds.Max - Bounds.Min) * (0.5f * Scale);
			for (int32 Axis = 0; Axis < 3; ++Axis) Extent[Axis] = std::max(Extent[Axis] + 0.005f, 0.025f);
			if (!FiniteVector(Center) || !FiniteVector(Extent)) return sol::nullopt;
			// Refuse an obstructed spawn rather than create an overlapping body that flies away.
			FCollisionQueryParams Params(OwnerFromEnv(Env));
			FCollisionResponseParams Responses;
			Responses.CollisionResponse.SetResponse(ECollisionChannel::Pawn, ECollisionResponse::Ignore);
			if (World->OverlapBlockingTest(Location, Extent.Size(), ECollisionChannel::PhysicsBody, Params, Responses))
				return sol::nullopt;
			const FTransform Transform(Rotation, Location);
			auto* Spawned = Cast<AStaticMeshActor>(World->SpawnActorDeferred(AStaticMeshActor::StaticClass(), NAME_None, &Transform));
			if (!Spawned) return sol::nullopt;
			auto* Box = Cast<UBoxComponent>(Spawned->AddComponent(UBoxComponent::StaticClass(), FName("PickupBody")));
			if (!Box) { Spawned->Destroy(); return sol::nullopt; }
			USceneComponent* OldRoot = Spawned->GetRootComponent();
			Box->DetachFromParent(EAttachmentRule::KeepRelative);
			Spawned->SetRootComponent(Box);
			Box->SetWorldLocationAndRotation(Location, Rotation, false);
			Box->BoxExtent = Extent;
			Box->bDrawOnlyIfSelected = true;
			Box->SetCollisionEnabled(ECollisionEnabled::QueryAndPhysics);
			Box->SetCollisionObjectType(ECollisionChannel::PhysicsBody);
			Box->SetCollisionResponseToAllChannels(ECollisionResponse::Block);
			Box->SetCollisionResponseToChannel(ECollisionChannel::Pawn, ECollisionResponse::Ignore);
			Box->BodyInstance.bSimulatePhysics = true;
			Box->BodyInstance.bEnableGravity = true;
			Box->BodyInstance.MassInKgOverride = Mass;
			Box->BodyInstance.LinearDamping = 0.2f;
			Box->BodyInstance.AngularDamping = 0.4f;
			UStaticMeshComponent* Visual = Spawned->GetStaticMeshComponent();
			Visual->SetCollisionEnabled(ECollisionEnabled::NoCollision);
			Visual->BodyInstance.bSimulatePhysics = false;
			Visual->SetupAttachment(Box, EAttachmentRule::KeepRelative);
			Visual->SetRelativeLocationAndRotation(-Center, FRotator());
			Visual->SetRelativeScale3D(FVector(Scale, Scale, Scale));
			Visual->SetStaticMesh(Mesh);
			if (OldRoot)
			{
				OldRoot->SetupAttachment(Box, EAttachmentRule::KeepRelative);
				OldRoot->SetRelativeLocationAndRotation(FVector::ZeroVector, FRotator());
				OldRoot->SetRelativeScale3D(FVector(1, 1, 1));
			}
			Spawned->AddTag(Tag);
			World->FinishSpawningActor(Spawned);
			if (!Box->BodyInstance.IsDynamic()) { Spawned->Destroy(); return sol::nullopt; }
			Box->BodyInstance.SetLinearVelocity(Velocity);
			if (auto* Dynamic = Box->BodyInstance.GetPxRigidDynamic())
				Dynamic->setAngularVelocity(physx::PxVec3(Spin.X, Spin.Y, Spin.Z));
			return FLuaActorRef::Make(Spawned);
		});

		// PlaySequence("Sequences/X.sequence", { restore = true, rate = 1.0 })
		// 레벨 시퀀스 액터를 띄우고 바로 재생한다. 돌려받은 액터로 IsSequencePlaying / StopSequence를 부른다.
		// restore = false면 끝난 뒤에도 마지막 값(검은 화면 페이드 등)을 유지한다.
		Lua.set_function("PlaySequence",
			[](sol::this_environment Env, const FString& Path, sol::optional<sol::table> Options) -> sol::optional<FLuaActorRef>
			{
				UWorld* World = WorldFromEnv(Env, "PlaySequence");
				ALevelSequenceActor* Actor = Cast<ALevelSequenceActor>(World->SpawnActorDeferred(ALevelSequenceActor::StaticClass()));
				if (!Actor)
					return sol::nullopt;
				FMovieSceneSequencePlaybackSettings Settings = Actor->MakePlaybackSettings();
				Settings.bAutoPlay = true;
				bool bRestore = true;
				if (Options)
				{
					if (sol::optional<bool> Restore = (*Options)["restore"]) bRestore = *Restore;
					if (sol::optional<float> Rate = (*Options)["rate"]; Rate && *Rate > 0.0f) Settings.PlayRate = *Rate;
				}
				Settings.FinishCompletionStateOverride = bRestore
					? EMovieSceneCompletionModeOverride::ForceRestoreState
					: EMovieSceneCompletionModeOverride::ForceKeepState;
				Actor->LevelSequenceAsset = Path;
				Actor->ApplyPlaybackSettings(Settings);
				World->FinishSpawningActor(Actor);
				// 재생 중 스폰한 액터의 BeginPlay는 다음 프레임이라, 경로 오류를 바로 알리려고 플레이어를 먼저 만든다 (BeginPlay가 이어서 Play)
				Actor->InitializePlayer();
				if (!Actor->GetSequencePlayer())
				{
					Actor->Destroy();
					throw sol::error("PlaySequence: cannot load " + Path);
				}
				return FLuaActorRef::Make(Actor);
			});
		Lua.set_function("IsSequencePlaying", [](const FLuaActorRef& Ref)
			{
				ALevelSequenceActor* Actor = Cast<ALevelSequenceActor>(Ref.Get());
				return Actor && Actor->GetSequencePlayer() && Actor->GetSequencePlayer()->IsPlaying();
			});
		// 처음 위치로 되돌리며 멈추고(복원 상태 적용) 액터를 지운다
		Lua.set_function("StopSequence", [](const FLuaActorRef& Ref)
			{
				ALevelSequenceActor* Actor = Cast<ALevelSequenceActor>(Ref.Get());
				if (!Actor) return;
				if (ULevelSequencePlayer* Player = Actor->GetSequencePlayer()) Player->Stop();
				Actor->Destroy();
			});

		// SpawnParticle("Particles/X.particle", location, rotation?, { lifetime = 2.0 })
		// 파티클 시스템 액터를 띄우고 처음부터 재생한다. lifetime(기본 3초) 뒤에 액터를 지운다.
		// 돌려받은 액터의 Location을 매 프레임 옮기면 따라다니는 이펙트(탄 궤적 등)가 된다.
		Lua.set_function("SpawnParticle",
			[](sol::this_environment Env, const FString& Path, const FVector& Location,
				sol::optional<FRotator> Rotation, sol::optional<sol::table> Options) -> sol::optional<FLuaActorRef>
			{
				UWorld* World = WorldFromEnv(Env, "SpawnParticle");
				UParticleSystem* System = UAssetManager::LoadParticleSystem(Path);
				if (!System)
					throw sol::error("SpawnParticle: cannot load " + Path);

				const FTransform Transform(Rotation.value_or(FRotator()), Location);
				AParticleSystemActor* Spawned = Cast<AParticleSystemActor>(
					World->SpawnActorDeferred(AParticleSystemActor::StaticClass(), NAME_None, &Transform));
				if (!Spawned)
					return sol::nullopt;
				UParticleSystemComponent* Particles = Spawned->GetParticleSystemComponent();
				Particles->SetTemplate(System);
				// options.scale: 이펙트 크기 배율 (숫자 하나)
				if (Options)
					if (sol::optional<float> Scale = (*Options)["scale"]; Scale && *Scale > 0.0f && std::isfinite(*Scale))
						if (USceneComponent* RootComp = Spawned->GetRootComponent())
							RootComp->SetRelativeScale3D(FVector(*Scale, *Scale, *Scale));
				World->FinishSpawningActor(Spawned);
				Particles->Activate(true);

				float Lifetime = 3.0f;
				if (Options)
					if (sol::optional<float> InLifetime = (*Options)["lifetime"]; InLifetime && *InLifetime > 0.0f)
						Lifetime = *InLifetime;
				const FLuaActorRef Ref = FLuaActorRef::Make(Spawned);
				TimedDestroys.Add({ Ref, EngineTimer::GetTotalTime() + Lifetime });
				return Ref;
			});

		// SpawnActor의 args를 꺼낸다. 한 번 꺼내면 지워지므로 필요하면 script_state에 보관한다.
		Lua.set_function("GetSpawnArgs",
			[](sol::this_environment Env, sol::this_state State) -> sol::object
			{
				AActor* Owner = OwnerFromEnv(Env);
				sol::state_view Lua(State);
				sol::optional<sol::table> Pending = Lua[SpawnArgsTable];
				if (!Owner || !Pending)
					return sol::make_object(State, sol::lua_nil);
				sol::object Args = (*Pending)[Owner->GetUUID()];
				(*Pending)[Owner->GetUUID()] = sol::lua_nil;
				return Args;
			});

		// require("Enemy/EnemyCore") → Content/Scripts/Enemy/EnemyCore.lua를 "호출한 스크립트의 environment"에서 실행하고
		// 그 반환값을 돌려준다. 모듈 함수에서도 obj, StartCoroutine 등을 그대로 쓸 수 있다.
		// 같은 environment 안에서는 한 번만 실행하고 결과를 캐시한다. 스크립트가 핫 리로드되면 다시 실행된다.
		Lua.set_function("require",
			[](sol::this_environment ThisEnv, sol::this_state State, const FString& ModuleName) -> sol::object
			{
				if (!ThisEnv)
					throw sol::error("require must be called from an actor script.");
				sol::environment& Env = ThisEnv;
				const FString Path = ResolveModulePath(ModuleName);

				sol::table Cache = Env.raw_get<sol::object>(ModuleCacheKey).is<sol::table>()
					? Env.raw_get<sol::table>(ModuleCacheKey)
					: sol::table(sol::state_view(State).create_table());
				Env.raw_set(ModuleCacheKey, Cache);

				sol::object Cached = Cache[Path];
				if (Cached.valid() && Cached.get_type() != sol::type::lua_nil)
					return Cached;

				std::ifstream File(FLuaScriptManager::ToPath(Path), std::ios::binary);
				if (!File)
					throw sol::error("require: cannot open " + Path);
				const std::string Code((std::istreambuf_iterator<char>(File)), std::istreambuf_iterator<char>());

				sol::state_view Lua(State);
				sol::load_result Chunk = Lua.load(Code, "@" + Path);
				if (!Chunk.valid())
				{
					sol::error Err = Chunk;
					throw sol::error("require: " + std::string(Err.what()));
				}
				sol::protected_function Fn = Chunk;
				Env.set_on(Fn);
				sol::protected_function_result Result = Fn();
				if (!Result.valid())
				{
					sol::error Err = Result;
					throw sol::error("require: " + std::string(Err.what()));
				}

				sol::object Module = Result.return_count() > 0 ? Result.get<sol::object>(0) : sol::make_object(State, true);
				if (Module.get_type() == sol::type::lua_nil)
					Module = sol::make_object(State, true);
				Cache[Path] = Module;
				return Module;
			});
	}
}
