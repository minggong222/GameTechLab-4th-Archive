#include "EnginePCH.h"
#include "Gameplay/Actor/MechaCharacter.h"
#include "Components/MechaCombatComponent.h"
#include "Gameplay/Actor/MechaTrainingDummy.h"
#include "Components/MechaDamageReceiverComponent.h"
#include "Components/MechaSpringArmComponent.h"
#include "Components/MechaMovementComponent.h"
#include "Components/MechaEnergyComponent.h"
#include "Components/MechaHealthComponent.h"
#include "Gameplay/Actor/MechaBarrier.h"
#include "Gameplay/Actor/ProjectileActor.h"
#include "UI/MechaMovementDebugWidget.h"
#include "GameFramework/PlayerController.h"
#include "Gameplay/Animation/MechaAnimInstance.h"
#include "LuaBindingsInternal.h"

#include "Asset/AssetManager.h"
#include "Components/CharacterMovementComponent.h"
#include "Components/DecalComponent.h"
#include "Components/PrimitiveComponent.h"
#include "Components/SceneComponent.h"
#include "Components/ScriptComponent.h"
#include "Components/SkeletalMeshComponent.h"
#include "Core/EngineTimer.h"
#include "Engine/Level.h"
#include "Engine/World.h"
#include "GameFramework/Actor.h"
#include "GameFramework/Actor/DecalActor.h"
#include "GameFramework/Character.h"
#include "GameFramework/Pawn.h"
#include "Render/Material.h"
#include "Render/MaterialInstance.h"
#include "Script/LuaActorRef.h"
#include "Script/LuaScriptInstance.h"
#include "Script/LuaScriptManager.h"
#include "UObject/UObjectHash.h"

#include <algorithm>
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

		auto MechaOf = [](const FLuaActorRef& Ref) -> AMechaCharacter& {
            auto* Mecha = Cast<AMechaCharacter>(&Deref(Ref));
            if (!Mecha) throw sol::error("Mecha API requires AMechaCharacter");
            return *Mecha;
        };
        Actor["ApplyMechaDefenseTuning"]=[MechaOf](const FLuaActorRef& R,float HP,float ShieldHP,float Radius,float Duration,float Cooldown){return MechaOf(R).ApplyDefenseTuning(HP,ShieldHP,Radius,Duration,Cooldown);};
        Actor["IsMechaBarrierKeyDown"]=[MechaOf](const FLuaActorRef& R){return MechaOf(R).IsBarrierKeyDown();};
        Actor["TryDeployMechaBarrier"]=[MechaOf](const FLuaActorRef& R){return MechaOf(R).TryDeployBarrier();};
        Actor["GetMechaDefenseState"]=[MechaOf](const FLuaActorRef& R){auto& M=MechaOf(R);auto* H=M.GetMechaHealth();auto* B=M.GetActiveBarrier();return std::make_tuple(H->Health,H->MaxHealth,H->IsDestroyed(),M.GetBarrierCooldown(),B?B->GetHealth():0.0f,B?B->GetRemaining():0.0f,B?B->GetActorLocation():FVector::ZeroVector);};
        Actor["RepairMecha"]=[MechaOf](const FLuaActorRef& R,float Amount){return MechaOf(R).GetMechaHealth()->Repair(Amount);};
        // The origin is mandatory: scripted melee/hitscan attacks use the same barrier routing.
        Actor["ApplyMechaPointDamage"]=[MechaOf](const FLuaActorRef& R,const FLuaActorRef& Source,float Amount,const FVector& Origin,const FVector& Impact,uint64 Id){FMechaHit H;H.Attacker=Source.Get();H.Damage=Amount;H.Origin=Origin;H.Position=Impact;H.Direction=(Impact-Origin).GetSafeNormal();H.bHasOrigin=true;H.AttackId=Id;return MechaOf(R).GetMechaHealth()->ReceiveHit(H);};
        Actor["LaunchProjectile"]=[](const FLuaActorRef& R,const FVector& Position,const FVector& Direction){auto* P=Cast<AProjectileActor>(&Deref(R));if(!P||!std::isfinite(Direction.X)||!std::isfinite(Direction.Y)||!std::isfinite(Direction.Z)||Direction.SizeSquared()<.0001f)return false;P->Launch(Position,Direction,true);return P->IsInFlight();};
        Actor["IsProjectileInFlight"]=[](const FLuaActorRef& R){auto* P=Cast<AProjectileActor>(&Deref(R));return P&&P->IsInFlight();};
        Actor["ConfigureMechaProjectile"]=[](const FLuaActorRef& R,const FLuaActorRef& Source,float Amount,bool Hostile){auto* P=Cast<AProjectileActor>(&Deref(R));if(!P)return false;P->SetDamageSource(Source.Get(),Amount,Hostile);return true;};
        Actor["ReadMechaInput"] = [MechaOf](const FLuaActorRef& Ref) { return MechaOf(Ref).ReadMechaInput(); };
        Actor["SetMechaIntent"] = [MechaOf](const FLuaActorRef& Ref, const FVector& Move, float Yaw) { MechaOf(Ref).SetMechaIntent(Move, Yaw); };
        Actor["ApplyMovementTuning"] = [MechaOf](const FLuaActorRef& Ref, float S, float A, float B, float R) { return MechaOf(Ref).ApplyMovementTuning(S, A, B, R); };
        Actor["ApplyCameraTuning"] = [MechaOf](const FLuaActorRef& Ref, float D, float H, float F) { return MechaOf(Ref).ApplyCameraTuning(D, H, F); };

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

        Actor["ReadMechaActionInput"]=[MechaOf](const FLuaActorRef& R){return MechaOf(R).ReadMechaActionInput();};
        Actor["TryMechaJump"]=[MechaOf](const FLuaActorRef& R){return MechaOf(R).TryMechaJump();};
        Actor["SetMechaAscendHeld"]=[MechaOf](const FLuaActorRef& R,bool V){MechaOf(R).SetMechaAscendHeld(V);};
        Actor["TryMechaAssault"]=[MechaOf](const FLuaActorRef& R){return MechaOf(R).TryMechaAssault();};
        Actor["StopMechaAssault"]=[MechaOf](const FLuaActorRef& R,const FString& Why){MechaOf(R).StopMechaAssault(Why);};
        Actor["IsMechaAssaulting"]=[MechaOf](const FLuaActorRef& R){return MechaOf(R).GetMechaMovement()->IsAssaultBoosting();};
        Actor["ApplyMechaFlightTuning"]=[MechaOf](const FLuaActorRef& R,float J,float T,float M,float Air,float S,float A,float Turn,float B){return MechaOf(R).GetMechaMovement()->ApplyFlightTuning(J,T,M,Air,S,A,Turn,B);};
        Actor["ApplyMechaEnergyTuning"]=[MechaOf](const FLuaActorRef& R,float M,float Q,float Rise,float AB,float G,float Air,float D){return MechaOf(R).GetMechaEnergy()->Configure(M,Q,Rise,AB,G,Air,D);};
        Actor["GetMechaFlightState"]=[MechaOf](const FLuaActorRef& R){auto& M=MechaOf(R);return std::make_tuple(M.GetMechaMovement()->GetDriveLabel(),M.GetMechaEnergy()->GetCurrent(),M.GetMechaEnergy()->GetRechargeWait(),M.GetMechaMovement()->Velocity,M.GetMechaMovement()->GetLastMessage());};
        Actor["RefillMechaEnergy"]=[MechaOf](const FLuaActorRef& R){MechaOf(R).GetMechaEnergy()->Refill();};
        Actor["SetMechaInfiniteEnergy"]=[MechaOf](const FLuaActorRef& R,bool V){MechaOf(R).GetMechaEnergy()->SetInfinite(V);};
        Actor["SetMechaControlRotation"]=[MechaOf](const FLuaActorRef& R,const FRotator& Rot){if(auto* PC=MechaOf(R).GetController())PC->ControlRotation=Rot;};
        Actor["GetMechaDebugState"]=[MechaOf](const FLuaActorRef& R){auto* W=MechaOf(R).GetMovementDebugWidget();return std::make_tuple(W&&W->IsInViewport(),W?W->GetDrawVertexCount():0,MechaOf(R).IsDebugControlsOpen());};
        Actor["SetMechaDebugControls"]=[MechaOf](const FLuaActorRef& R,bool V){MechaOf(R).SetDebugControlsOpen(V);};
        Actor["ResetMechaMovement"]=[MechaOf](const FLuaActorRef& R){MechaOf(R).DebugResetMovement();};

        Actor["ActivateMechaDebugControl"]=[MechaOf](const FLuaActorRef& R,int Index){auto* W=MechaOf(R).GetMovementDebugWidget();return W&&W->ActivateControl(Index);};

        Actor["SetMechaAttackHeld"]=[MechaOf](const FLuaActorRef& R,bool Held){MechaOf(R).GetMechaCombat()->SetAttackHeld(Held);};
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
		Actor["IsOnGround"] = [](const FLuaActorRef& Ref) { return MovementOf(Ref, "IsOnGround").IsMovingOnGround(); };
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
		// 루트가 충돌 도형(Character는 캡슐)일 때 그 충돌을 켜고 끈다.
		Actor["SetCollisionEnabled"] = [](const FLuaActorRef& Ref, bool bEnabled)
		{
			UPrimitiveComponent* Root = Cast<UPrimitiveComponent>(Deref(Ref).GetRootComponent());
			if (!Root) throw sol::error("SetCollisionEnabled: root component is not a primitive.");
			Root->SetCollisionEnabled(bEnabled ? ECollisionEnabled::QueryAndPhysics : ECollisionEnabled::NoCollision);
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
				TArray<AActor*> Actors = CollectActors(World, [&](AActor* Actor)
				{
					if (Tag && !Actor->HasTag(*Tag)) return false;
					return (Actor->GetActorLocation() - Center).SizeSquared() <= RadiusSquared;
				});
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
				return ActorsToTable(State, CollectActors(World, [&](AActor* Actor) { return Actor->HasTag(Tag); }));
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
