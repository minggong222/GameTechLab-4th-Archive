#include "EnginePCH.h"
#include "MechaAnimInstance.h"
#include "Components/MechaCombatComponent.h"
#include "Animation/AnimNodeBase.h"
#include "Animation/AnimSequence.h"
#include "Asset/AssetManager.h"
#include "Components/SkeletalMeshComponent.h"
#include "Components/MechaMovementComponent.h"
#include "Components/MechaHealthComponent.h"
#include "Components/MechaSpringArmComponent.h"
#include "Gameplay/Actor/MechaCharacter.h"
#include <algorithm>
#include <cmath>
#include <cstring>

namespace
{
    constexpr int AC6Ids[]={20000,20100,22200,20200,20210,20211,20212,20213,
        22700,22701,22702,22703,22710,22711,22712,22713,
        26800,26801,26810,26811,26812,26820,26840,26841,26850,26851};
    int32 Bone(const TArray<FBoneInfo>& Bones, const FString& Name)
    {
        for (int32 I = 0; I < Bones.Num(); ++I) if (Bones[I].Name == Name) return I;
        return -1;
    }
    TArray<FMatrix> Components(const FCompactPose& Pose, const TArray<FBoneInfo>& Bones)
    {
        TArray<FMatrix> Result; Result.SetNum(Bones.Num());
        for (int32 I = 0; I < Bones.Num(); ++I)
            Result[I] = Bones[I].ParentIndex >= 0 ? Pose[I].GetLocalMatrix() * Result[Bones[I].ParentIndex] : Pose[I].GetLocalMatrix();
        return Result;
    }
    FQuat Offset(const FVector& Degrees)
    {
        return (FQuat::MakeFromAxisAngle(FVector(0,0,1), FMath::DegreesToRadians(Degrees.Z)) *
            FQuat::MakeFromAxisAngle(FVector(0,1,0), FMath::DegreesToRadians(Degrees.Y)) *
            FQuat::MakeFromAxisAngle(FVector(1,0,0), FMath::DegreesToRadians(Degrees.X))).Normalized();
    }
    // Independent arm/head branches must follow the same final chest attachment.
    // Local-space interpolation alone follows chords instead of the chest's rotation arc.
    void AlignUpperBodyAttachments(FCompactPose& Pose, const TArray<FBoneInfo>& Bones)
    {
        const int Chest=Bone(Bones,"BD_Spine2");
        if(Chest<0)return;
        FCompactPose Rest;Rest.ResetToRefPose(Bones);
        const auto Reference=Components(Rest,Bones);
        const auto World=Components(Pose,Bones);
        const FMatrix InverseRestChest=Reference[Chest].Inverse();
        for(const char* Name:{"AL_Spine2","AR_Spine2","HD_Neck"})
        {
            const int Index=Bone(Bones,Name);if(Index<0)continue;
            const FVector Socket=InverseRestChest.TransformPosition(FTransform(Reference[Index]).Location);
            FTransform Target(World[Index]);
            Target.Location=World[Chest].TransformPosition(Socket);
            // Keep the authored module rotation (including head look and attack roll).
            const int Parent=Bones[Index].ParentIndex;
            Pose[Index]=Parent>=0?Target.GetRelativeTransform(FTransform(World[Parent])):Target;
        }
    }
}
void UMechaAnimInstance::NativeInitializeAnimation()
{
    CurrentOffsets.Reset();
    AC6Sequences.Reset();AC6ClipId=AC6PreviousClip=0;AC6Weight=AC6Time=AC6StateTime=AC6Transition=AC6AssaultTime=AC6ExitTime=0;
    bWasAC6Quick=bWasAC6Assault=false;AC6LastPose.SetNumBones(0);AC6TransitionPose.SetNumBones(0);
    AttackTime = AttackWeight = AttackCombatTime = 0.0f;
    AttackIndex=PreviousIndex=0;LastAttackId=0;
    LastHitCount=0;HitTime=10.0f;HitStrength=HitAlpha=DownAlpha=0.0f;HitDirection=FVector::ZeroVector;
    MovementPose.SetNumBones(0);
    AttackSequence = UAssetManager::LoadAnimSequence("Animations/Mecha/ARPG_Attack_ComboB1.anim.bin");
    AttackSequence2=UAssetManager::LoadAnimSequence("Animations/Mecha/ARPG_Attack_ComboB2.anim.bin");
    AttackSequence3=UAssetManager::LoadAnimSequence("Animations/Mecha/ARPG_Attack_ComboB3.anim.bin");
    const auto& Bones = GetSkelMeshComponent()->GetBones();
    // Anatomical directions, rather than assumed FBX axes, select directional clips.
    FCompactPose Rest;Rest.ResetToRefPose(Bones);const auto World=Components(Rest,Bones);
    auto Position=[&](const char* Name){const int I=Bone(Bones,Name);return I>=0?FTransform(World[I]).Location:FVector::ZeroVector;};
    AC6Forward=Position("LG_LeftToeBase")-Position("LG_LeftFoot");AC6Forward.Z=0;AC6Forward=AC6Forward.GetSafeNormal();
    AC6Right=Position("LG_RightUpLeg")-Position("LG_LeftUpLeg");AC6Right.Z=0;AC6Right=AC6Right.GetSafeNormal();
    UpperBodyMask.SetNum(Bones.Num());
    for (int I = 0; I < Bones.Num(); ++I)
        UpperBodyMask[I] = Bones[I].Name.starts_with("AL_") || Bones[I].Name.starts_with("AR_") ||
            Bones[I].Name.starts_with("HD_") || Bones[I].Name == "BD_Spine2" ||
            (Bones[I].ParentIndex >= 0 && UpperBodyMask[Bones[I].ParentIndex]);
    if (HasAttackSequence()) KRS_LOG(Info, "[MechaAttackAnim] loaded {}s, {} bones", AttackSequence->GetPlayLength(), Bones.Num());
    else KRS_LOG(Error, "[MechaAttackAnim] ARPG attack missing; using procedural fallback");
    SetRootMotionMode(ERootMotionMode::IgnoreRootMotion);
    const char* Required[] = {"Root","BD_Hips","AL_LeftArm","AL_LeftForeArm","AR_RightArm","AR_RightForeArm",
        "LG_LeftUpLeg","LG_LeftLeg","LG_LeftFoot","LG_RightUpLeg","LG_RightLeg","LG_RightFoot"};
    for (const char* Name : Required)
        if (GetSkelMeshComponent()->FindBoneIndex(Name) < 0) KRS_LOG(Error, "[MechaPose] Missing bone: {}", Name);
}
bool UMechaAnimInstance::SetBoneOffset(const FString& Name, const FVector& Degrees)
{
    if (!GetSkelMeshComponent() || GetSkelMeshComponent()->FindBoneIndex(Name) < 0) return false;
    for (int I = 0; I < 3; ++I) if (!std::isfinite(Degrees[I]) || std::abs(Degrees[I]) > 180) return false;
    Offsets.Add(Name, Degrees); return true;
}
bool UMechaAnimInstance::SetResponse(float Lean, float Bend, float Rate)
{
    if (!std::isfinite(Lean) || !std::isfinite(Bend) || !std::isfinite(Rate) || Lean < 0 || Lean > 20 || Bend < 0 || Bend > 30 || Rate <= 0) return false;
    MoveLean = Lean; LandingBend = Bend; ResponseRate = Rate; return true;
}
void UMechaAnimInstance::NativeUpdateAnimation(float DeltaTime)
{
    LastDelta = std::max(DeltaTime, 0.0f);
    UpdateAC6Locomotion(LastDelta);
    UpdateHitReaction(LastDelta);
    auto* Owner = Cast<AMechaCharacter>(TryGetPawnOwner());
    if (Owner && Owner->GetMechaCombat()->IsAttacking() && Sequence(Owner->GetMechaCombat()->Combo))
    {
        const auto* C=Owner->GetMechaCombat();
        if(LastAttackId!=C->AttackId)
        {
            PreviousIndex=AttackWeight>0?AttackIndex:0;
            PreviousTime=AttackTime;
            // Snapshot the outgoing recovery rate before switching clips.
            PreviousRate=C->GetRecoveryRate();
            LastAttackId=C->AttackId;
        }
        AttackIndex=C->Combo;AttackCombatTime=C->Elapsed;
        AttackTime=C->MapAnimationTime(AttackIndex,AttackCombatTime);
        AttackWeight=AttackEnvelope(AttackCombatTime);
    }
    else AttackWeight = std::max(0.0f, AttackWeight - LastDelta / 0.10f);
    LandingTime = std::max(0.0f, LandingTime - LastDelta);
    {
        // 빨리 주저앉고(18%) 천천히 일어선다. 무게가 실려 보이게
        const float X = 1.0f - LandingTime / std::max(LandingDuration, 0.05f);
        auto Smooth = [](float V) { V = std::clamp(V, 0.0f, 1.0f); return V * V * (3.0f - 2.0f * V); };
        LandingAlpha = LandingTime <= 0.0f ? 0.0f : (X < 0.18f ? Smooth(X / 0.18f) : 1.0f - Smooth((X - 0.18f) / 0.82f)) * LandingScale;
    }
    if (auto* Mecha = Cast<AMechaCharacter>(TryGetPawnOwner()))
    {
        const auto Q = Mecha->GetActorQuat();
        const float MaxSpeed = std::max(Mecha->GetMechaMovement()->CruiseSpeed * CmToWorld, 0.01f);
        const FVector V = Mecha->GetVelocity();
        const FVector A = Mecha->GetMechaMovement()->GetPlanarAcceleration();
        const float Forward = std::clamp(V.Dot(Q.GetForwardVector()) / MaxSpeed, -1.0f, 1.0f);
        const float Side = std::clamp(V.Dot(Q.GetRightVector()) / MaxSpeed, -1.0f, 1.0f);
        const float Brake = std::clamp(A.Dot(Q.GetForwardVector()) / 60.0f, -1.0f, 1.0f);
        const float Alpha = 1.0f - std::exp(-ResponseRate * LastDelta);
        QuickBoostAlpha += (((Mecha->GetMechaMovement()->IsQuickBoosting() || Mecha->GetMechaMovement()->IsAssaultBoosting()) ? 1.0f : 0.0f)-QuickBoostAlpha) * (1.0f-std::exp(-18.0f*LastDelta));
        ForwardLean += (Forward * (MoveLean + QuickBoostAlpha * 4.0f) + Brake * 3.0f - ForwardLean) * Alpha;
        SideLean += (-Side * SideLeanLimit - SideLean) * Alpha;
        const float TargetYaw = std::clamp(FMath::RadiansToDegrees(std::atan2(Side, std::max(std::abs(Forward),0.2f))), -StanceYawLimit, StanceYawLimit);
        StanceYaw += (TargetYaw - StanceYaw) * Alpha;
        DirectionBend += (BackBend * std::max(-Forward,0.0f) + std::abs(Side) * 3.0f + (Mecha->IsFalling()?3.0f:0.0f) - DirectionBend) * Alpha;
    }
}
void UMechaAnimInstance::NativeEvaluateAnimation(FPoseContext& Output)
{
    Output.ResetToRefPose(); // Always evaluate from bind pose; never accumulate prior frame rotations.
    const auto& Bones = Output.GetRefSkeleton();
    const int Root = Bone(Bones,"Root"), LF = Bone(Bones,"LG_LeftFoot"), RF = Bone(Bones,"LG_RightFoot");
    if (Root < 0 || LF < 0 || RF < 0) return;
    for (const auto& Pair : Offsets)
    {
        const int Index = Bone(Bones, Pair.first);
        if (Index < 0) continue;
        FVector Degrees = Pair.second;
        if (Pair.first == "LG_LeftUpLeg" || Pair.first == "LG_RightUpLeg") Degrees.X -= LandingBend * LandingAlpha;
        if (Pair.first == "LG_LeftLeg" || Pair.first == "LG_RightLeg") Degrees.X += 2 * LandingBend * LandingAlpha;
        if (Pair.first == "LG_LeftFoot" || Pair.first == "LG_RightFoot") Degrees.X -= LandingBend * LandingAlpha;
        // 피격: 무릎이 살짝 꺾였다 펴진다. 파괴: 크게 꺾여 주저앉는다
        const float Bend = DirectionBend + QuickBoostAlpha * 6.0f + std::max(HitAlpha, 0.0f) * HitStrength * 14.0f + DownAlpha * 34.0f;
        if (Pair.first == "LG_LeftUpLeg" || Pair.first == "LG_RightUpLeg") Degrees.X -= Bend;
        if (Pair.first == "LG_LeftLeg" || Pair.first == "LG_RightLeg") Degrees.X += 2 * Bend;
        if (Pair.first == "LG_LeftFoot" || Pair.first == "LG_RightFoot") Degrees.X -= Bend;
        if (Pair.first == "AL_LeftForeArm") Degrees.Z += Bend;
        if (Pair.first == "AR_RightForeArm") Degrees.Z -= Bend;
        if(auto* M=Cast<AMechaCharacter>(TryGetPawnOwner()))if(M->GetMechaCombat()->IsAttacking() && !Sequence(M->GetMechaCombat()->Combo))
        {
            const float Swing=M->GetMechaCombat()->GetSwing();
            if(Pair.first=="AR_RightArm"){Degrees.Y=65;Degrees.X=Swing;}
            if(Pair.first=="AR_RightForeArm")Degrees.Z=-35;
        }
        const FQuat Target = Offset(Degrees);
        auto* Existing = CurrentOffsets.Find(Pair.first);
        const FQuat Current = Existing ? FMath::QInterpTo(*Existing,Target,LastDelta,ResponseRate) : Target;
        CurrentOffsets.Add(Pair.first,Current);
        Output.Pose[Index].Rotation = (Current * Output.Pose[Index].Rotation).Normalized();
    }
    // AC6 replaces the corrected movement base. Attack sampling uses this exact same base.
    if(AC6Weight>0)
    {
        ApplyMovementPose(Output.Pose,Bones);
        BlendAC6Locomotion(Output.Pose,Bones);
        if (AC6ClipId == 20000 || (AC6ClipId >= 20210 && AC6ClipId <= 20213))
        {
            const int Chest = Bone(Bones, "BD_Spine2");
            const int Hand = Bone(Bones, "AR_RightHand");
            if (Chest >= 0 && Hand >= 0 && Bones[Hand].ParentIndex >= 0)
            {
                // Rebuild the idle grip using the active pose profile's authored offsets.
                FCompactPose Idle;
                Idle.ResetToRefPose(Bones);
                for (const auto& Pair : Offsets)
                {
                    const int Index = Bone(Bones, Pair.first);
                    if (Index >= 0)
                        Idle[Index].Rotation = (Offset(Pair.second) * Idle[Index].Rotation).Normalized();
                }
                const auto IdleWorld = Components(Idle, Bones);
                const auto MoveWorld = Components(Output.Pose, Bones);
                const FQuat IdleInChest = FTransform(IdleWorld[Hand]).GetRelativeTransform(FTransform(IdleWorld[Chest])).Rotation;
                const FQuat Desired = FTransform(MoveWorld[Chest]).Rotation * IdleInChest;
                FTransform HandGoal(MoveWorld[Hand]);
                HandGoal.Rotation = FMath::Slerp(HandGoal.Rotation, Desired.Normalized(), 0.85f * AC6Weight).Normalized();
                const int Parent = Bones[Hand].ParentIndex;
                Output.Pose[Hand].Rotation = HandGoal.GetRelativeTransform(FTransform(MoveWorld[Parent])).Rotation;
            }
        }

    }
    MovementPose = Output.Pose;
    BlendAttackPose(Output.Pose, Bones, AttackTime, AttackWeight, AttackCombatTime);
    if(AC6Weight<=0) ApplyMovementPose(Output.Pose, Bones);
    ApplyHitReaction(Output.Pose, Bones);
}

void UMechaAnimInstance::UpdateHitReaction(float DeltaTime)
{
    auto* M = Cast<AMechaCharacter>(TryGetPawnOwner());
    auto* Health = M ? M->GetMechaHealth() : nullptr;
    if (!Health) return;
    if (Health->HitCount != LastHitCount)
    {
        // HitCount는 리셋 때 0으로 돌아간다: 늘어났을 때만 새 피격으로 본다
        if (Health->HitCount > LastHitCount && Health->LastDamage > 0.0f)
        {
            // C++ 피해 기준: 잡몹 한 대 ~33, 보스 강타 ~100
            HitStrength = std::clamp(Health->LastDamage / 90.0f, 0.35f, 1.0f);
            HitDuration = 0.45f + 0.4f * HitStrength;
            HitTime = 0.0f;
            FVector Push = GetSkelMeshComponent()->GetWorldRotation().Quaternion().Inverse().RotateVector(Health->LastDirection);
            Push.Z = 0.0f;
            // 방향을 모르면 뒤로 젖힌다
            HitDirection = Push.SizeSquared() > 0.0001f ? Push.GetSafeNormal() : -AC6Forward;
        }
        LastHitCount = Health->HitCount;
    }
    HitTime += DeltaTime;
    const float In = 0.07f;
    if (HitTime < In)
    {
        const float X = HitTime / In;
        HitAlpha = X * X * (3.0f - 2.0f * X);
    }
    else if (HitTime < HitDuration)
    {
        // 감쇠 스프링: 돌아오면서 반대쪽으로 18%쯤 넘어갔다 멈춘다
        const float U = (HitTime - In) / std::max(HitDuration - In, 0.01f);
        // 처음 25%는 젖힌 채 버틴다 (맞은 게 읽히도록)
        const float Hold = 0.25f;
        const float V = U < Hold ? 0.0f : (U - Hold) / (1.0f - Hold);
        HitAlpha = (1.0f - V) * (1.0f - V) * std::cos(V * 3.14159265f * 1.5f);
    }
    else HitAlpha = 0.0f;
    const float DownTarget = M->IsMechaDestroyed() ? 1.0f : 0.0f;
    // 쓰러질 때는 무겁게 가속하며, 수리되면 천천히 일어선다
    DownAlpha = DownTarget > DownAlpha ? std::min(1.0f, DownAlpha + DeltaTime * (0.6f + 2.4f * DownAlpha))
                                       : std::max(0.0f, DownAlpha - DeltaTime * 0.8f);
}

void UMechaAnimInstance::ApplyHitReaction(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const
{
    const float HitDegrees = HitAlpha * (12.0f + 16.0f * HitStrength);
    const float DownEase = DownAlpha * DownAlpha * (3.0f - 2.0f * DownAlpha);
    if (std::abs(HitDegrees) < 0.01f && DownEase <= 0.0f) return;
    const int Hip = Bone(Bones, "BD_Hips");
    if (Hip < 0) return;
    const FVector Up(0, 0, 1);
    FQuat Body = FQuat::Identity(), Head = FQuat::Identity();
    if (std::abs(HitDegrees) >= 0.01f && HitDirection.SizeSquared() > 0.5f)
    {
        // Up을 (Up × 밀린 방향) 축으로 돌리면 윗몸이 밀린 쪽으로 젖혀진다
        const FVector Axis = Up.Cross(HitDirection).GetSafeNormal();
        Body = FQuat::MakeFromAxisAngle(Axis, FMath::DegreesToRadians(HitDegrees));
        Head = FQuat::MakeFromAxisAngle(Axis, FMath::DegreesToRadians(HitDegrees * 0.7f));
    }
    if (DownEase > 0.0f && AC6Forward.SizeSquared() > 0.5f)
    {
        const FVector Axis = Up.Cross(AC6Forward).GetSafeNormal();
        Body = (FQuat::MakeFromAxisAngle(Axis, FMath::DegreesToRadians(24.0f * DownEase)) * Body).Normalized();
        Head = (FQuat::MakeFromAxisAngle(Axis, FMath::DegreesToRadians(22.0f * DownEase)) * Head).Normalized();
    }
    // 몸통·양팔·머리는 따로 떨어진 가지라서 같은 골반 축으로 함께 돌린다 (ApplyMovementPose와 같은 방식)
    auto World = Components(Pose, Bones);
    const FVector Pivot = FTransform(World[Hip]).Location;
    for (const char* Name : {"BD_Hips", "AL_Spine2", "AR_Spine2", "HD_Neck"})
    {
        const int Index = Bone(Bones, Name); if (Index < 0) continue;
        FTransform Target(World[Index]);
        Target.Location = Pivot + Body.RotateVector(Target.Location - Pivot);
        Target.Rotation = (Body * Target.Rotation).Normalized();
        if (std::strcmp(Name, "HD_Neck") == 0) Target.Rotation = (Head * Target.Rotation).Normalized();
        const int Parent = Bones[Index].ParentIndex;
        Pose[Index] = Parent >= 0 ? Target.GetRelativeTransform(FTransform(World[Parent])) : Target;
    }
    // 피격: 팔이 충격에 살짝 벌어진다. 파괴: 팔이 축 늘어진다
    const float ArmDegrees = std::max(HitAlpha, 0.0f) * HitStrength * 14.0f - DownEase * 35.0f;
    if (std::abs(ArmDegrees) > 0.01f)
    {
        for (const char* Name : {"AL_LeftArm", "AR_RightArm"})
        {
            const int Index = Bone(Bones, Name); if (Index < 0) continue;
            const float Sign = Name[1] == 'L' ? 1.0f : -1.0f; // 자세 튜닝 기준 왼팔 +Y·오른팔 -Y가 들어 올림
            Pose[Index].Rotation = (Offset(FVector(0, Sign * ArmDegrees, 0)) * Pose[Index].Rotation).Normalized();
        }
    }
}

void UMechaAnimInstance::ApplyMovementPose(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const
{
    FCompactPose RefPose; RefPose.ResetToRefPose(Bones);
    const auto Reference = Components(RefPose, Bones);
    const int Root = Bone(Bones,"Root"), LF = Bone(Bones,"LG_LeftFoot"), RF = Bone(Bones,"LG_RightFoot");
    if (Root < 0 || LF < 0 || RF < 0) return;
    // Body, arms and head are separate branches in this asset. Rotate all around the same hip pivot.
    auto World = Components(Pose,Bones);
    const int Hip = Bone(Bones,"BD_Hips");
    if (Hip >= 0)
    {
        const FVector Pivot = FTransform(World[Hip]).Location;
        const FQuat Rig = FTransform(World[Root]).Rotation;
        const FQuat Lean = (FQuat::MakeFromAxisAngle(Rig.RotateVector(FVector(0,1,0)),FMath::DegreesToRadians(SideLean)) *
            FQuat::MakeFromAxisAngle(Rig.RotateVector(FVector(1,0,0)),FMath::DegreesToRadians(ForwardLean))).Normalized();
        for (const char* Name : {"BD_Hips","AL_Spine2","AR_Spine2","HD_Neck"})
        {
            const int Index = Bone(Bones,Name); if (Index < 0) continue;
            FTransform Target(World[Index]);
            Target.Location = Pivot + Lean.RotateVector(Target.Location - Pivot);
            Target.Rotation = (Lean * Target.Rotation).Normalized();
            Pose[Index] = Bones[Index].ParentIndex >= 0 ? Target.GetRelativeTransform(FTransform(World[Bones[Index].ParentIndex])) : Target;
        }
    }
    World = Components(Pose,Bones);
    const int LegHip = Bone(Bones,"LG_Hips");
    if (LegHip >= 0)
    {
        const FVector Pivot = FTransform(World[LegHip]).Location;
        const FVector Axis = FTransform(World[Root]).Rotation.RotateVector(FVector(0,0,1));
        const FQuat Turn = FQuat::MakeFromAxisAngle(Axis,FMath::DegreesToRadians(StanceYaw));
        for (const char* Name : {"LG_Hips","BD_LeftUpLeg","BD_RightUpLeg"})
        {
            const int Index = Bone(Bones,Name); if (Index < 0) continue;
            FTransform Target(World[Index]);
            Target.Location = Pivot + Turn.RotateVector(Target.Location - Pivot);
            Target.Rotation = (Turn * Target.Rotation).Normalized();
            Pose[Index] = Target.GetRelativeTransform(FTransform(World[Bones[Index].ParentIndex]));
        }
    }
    World = Components(Pose,Bones);
    const FVector RestFoot = (FTransform(Reference[LF]).Location + FTransform(Reference[RF]).Location) * 0.5f;
    const FVector PoseFoot = (FTransform(World[LF]).Location + FTransform(World[RF]).Location) * 0.5f;
    const int Parent = Bones[Root].ParentIndex;
    Pose[Root].Location += Parent >= 0 ? World[Parent].Inverse().TransformVector(RestFoot - PoseFoot) : RestFoot - PoseFoot;
}

bool UMechaAnimInstance::SetDirectionalPose(float Side, float Yaw, float Back)
{
    if (!std::isfinite(Side) || !std::isfinite(Yaw) || !std::isfinite(Back) || Side < 0 || Side > 10 || Yaw < 0 || Yaw > 45 || Back < 0 || Back > 20) return false;
    SideLeanLimit=Side; StanceYawLimit=Yaw; BackBend=Back; return true;
}

UAnimSequence* UMechaAnimInstance::Sequence(int Index) const
{
    return Index==1?AttackSequence:Index==2?AttackSequence2:Index==3?AttackSequence3:nullptr;
}
float UMechaAnimInstance::AttackEnvelope(float Time) const
{
    auto* M = Cast<AMechaCharacter>(TryGetPawnOwner());
    if (!M) return 0;
    const auto* C = M->GetMechaCombat();
    const float In=PreviousIndex?1.f:Time/.06f;
    const float Out=C->WillContinue()?1.f:(C->Windup+C->Active+C->Recovery-Time)/.10f;
    const float A=std::clamp(std::min(In,Out),0.f,1.f);
    return A*A*(3-2*A);
}
void UMechaAnimInstance::BlendAttackPose(FCompactPose& Pose, const TArray<FBoneInfo>& Bones, float Time, float Weight, float CombatTime) const
{
    if (!Sequence(AttackIndex) || Weight <= 0 || UpperBodyMask.Num() != Bones.Num()) return;
    FCompactPose Attack;
    Sequence(AttackIndex)->GetAnimationPose(Time, Attack, Bones, false);
    if(Sequence(PreviousIndex)&&CombatTime<.10f)
    {
        FCompactPose Previous;
        Sequence(PreviousIndex)->GetAnimationPose(PreviousTime+CombatTime*PreviousRate,Previous,Bones,false);
        const float X=std::clamp(CombatTime/.10f,0.f,1.f),Alpha=X*X*(3-2*X);
        for(int I=0;I<Bones.Num();++I)if(UpperBodyMask[I])
        {
            Attack[I].Location=FMath::Lerp(Previous[I].Location,Attack[I].Location,Alpha);
            Attack[I].Rotation=FMath::Slerp(Previous[I].Rotation,Attack[I].Rotation,Alpha).Normalized();
            Attack[I].Scale=FMath::Lerp(Previous[I].Scale,Attack[I].Scale,Alpha);
        }
    }
    for (int I=0; I<Bones.Num(); ++I) if (UpperBodyMask[I])
    {
        Pose[I].Location = FMath::Lerp(Pose[I].Location,Attack[I].Location,Weight);
        Pose[I].Rotation = FMath::Slerp(Pose[I].Rotation,Attack[I].Rotation,Weight).Normalized();
        Pose[I].Scale = FMath::Lerp(Pose[I].Scale,Attack[I].Scale,Weight);
    }
    if(auto* M=Cast<AMechaCharacter>(TryGetPawnOwner()))if(M->GetMechaCombat()->IsCharging())
    {
        const auto* C=M->GetMechaCombat();const int Chest=Bone(Bones,"BD_Spine2");
        if(Chest>=0)Pose[Chest].Rotation=(Offset(FVector(0,C->ChargeSwayDegrees*std::sin(C->GetChargeTime()*3.f),0))*Pose[Chest].Rotation).Normalized();
    }
    AlignUpperBodyAttachments(Pose,Bones);
}
bool UMechaAnimInstance::SampleAttackAttachment(float CombatTime, FTransform& OutPalm) const
{
    const auto& Bones = GetSkelMeshComponent()->GetBones();
    if (!Sequence(AttackIndex) || MovementPose.GetNumBones() != Bones.Num()) return false;
    FCompactPose Pose = MovementPose;
    const auto* C=Cast<AMechaCharacter>(TryGetPawnOwner())->GetMechaCombat();
    BlendAttackPose(Pose, Bones, C->MapAnimationTime(AttackIndex,CombatTime), AttackEnvelope(CombatTime),CombatTime);
    if(AC6Weight<=0) ApplyMovementPose(Pose, Bones);
    const int Hand=Bone(Bones,"AR_RightHand");if(Hand<0)return false;
    const auto World=Components(Pose,Bones);OutPalm=FTransform(World[Hand]);
    return true;
}

UAnimSequence* UMechaAnimInstance::AC6Sequence(int Id) const
{
    for(int I=0;I<AC6Sequences.Num();++I)if(AC6Ids[I]==Id)return AC6Sequences[I];
    return nullptr;
}
bool UMechaAnimInstance::SetAC6LocomotionEnabled(bool Enabled)
{
    if(Enabled && AC6Sequences.Num()==0)
        for(int Id:AC6Ids)AC6Sequences.Add(UAssetManager::LoadAnimSequence(std::format("Animations/Mecha/AC6/a000_{:06}.anim.bin",Id)));
    if(Enabled)
    {
        for(auto* Clip:AC6Sequences)if(!Clip)return false;
        if(AC6Forward.SizeSquared()<.5f || AC6Right.SizeSquared()<.5f)return false;
    }
    bAC6Enabled=Enabled;return true;
}
void UMechaAnimInstance::UpdateAC6Locomotion(float DeltaTime)
{
    auto* M=Cast<AMechaCharacter>(TryGetPawnOwner());if(!M)return;
    auto* Move=M->GetMechaMovement();
    const bool Quick=Move->IsQuickBoosting(),Assault=Move->IsAssaultBoosting();
    const bool Ground=!M->IsFalling();
    const FVector Local=GetSkelMeshComponent()->GetWorldRotation().Quaternion().Inverse().RotateVector(Move->GetDriveDirection());
    const float Forward=Local.Dot(AC6Forward),Side=Local.Dot(AC6Right);
    const int Direction=std::abs(Forward)>=std::abs(Side)?(Forward>=0?0:1):(Side<0?2:3);
    int Id=0;float Time=0;
    if(Quick)
    {
        if(!bWasAC6Quick)AC6Direction=Direction;
        const float Duration=std::max(Move->GetQuickBoostDuration(),.001f);
        const float Elapsed=Duration-Move->GetQuickBoostRemaining();
        const float Start=std::min(2.f/30.f,Duration*.3f);
        Id=(Elapsed<Start?22700:22710)+AC6Direction;
        if(auto* Clip=AC6Sequence(Id))Time=Clip->GetPlayLength()*std::clamp(Elapsed<Start?Elapsed/Start:(Elapsed-Start)/std::max(Duration-Start,.001f),0.f,1.f);
        AC6ExitTime=0;
    }
    else if(Assault)
    {
        AC6AssaultTime=bWasAC6Assault?AC6AssaultTime+DeltaTime:0;
        // Share the camera launch duration; no second boost notification or FOV impulse.
        const float Launch=std::max(M->GetMechaCameraArm()->GetAssaultStartDuration(),.001f);
        if(AC6AssaultTime<Launch)
        {
            const float T=AC6AssaultTime/Launch;Id=T<.45f?26800:26801;
            if(auto* Clip=AC6Sequence(Id))Time=Clip->GetPlayLength()*(T<.45f?T/.45f:(T-.45f)/.55f);
        }
        else
        {
            // Steering acceleration, rather than keys alone, chooses a banked loop.
            const float Bank=Move->GetPlanarAcceleration().Dot(M->GetActorQuat().GetRightVector());
            Id=std::abs(Bank)>5?(Bank<0?26850:26851):26810;
            Time=AC6StateTime;
        }
        AC6ExitTime=0;
    }
    else
    {
        if(bWasAC6Assault)AC6ExitTime=.22f;
        if(AC6ExitTime>0 && !Quick)
        {
            Id=26820;if(auto* Clip=AC6Sequence(Id))Time=Clip->GetPlayLength()*(1-AC6ExitTime/.22f);
            AC6ExitTime=std::max(0.f,AC6ExitTime-DeltaTime);
        }
        else if(Ground && Move->GetPlanarSpeed()>.15f)
        {
            Id=Move->GetPlanarSpeed()<Move->CruiseSpeed*CmToWorld*.45f?20000:20210+Direction;
            Time=AC6StateTime;
        }
    }
    bWasAC6Quick=Quick;bWasAC6Assault=Assault;
    if(!bAC6Enabled || !AC6Sequence(Id))Id=0;
    if(Id!=AC6ClipId)
    {
        AC6PreviousClip=AC6ClipId;AC6ClipId=Id;AC6Transition=0;AC6StateTime=0;
        AC6TransitionPose=AC6LastPose;
        // Loop clocks start at zero on entry, including steering changes.
        if(Id==20000 || (Id>=20210 && Id<=20213) || Id==26810 || Id==26850 || Id==26851)Time=0;
    }
    else AC6StateTime+=DeltaTime;
    AC6Transition+=DeltaTime;
    AC6Time=Time;
    if(auto* Clip=AC6Sequence(Id))AC6Time=std::fmod(std::max(0.f,Time),std::max(.001f,Clip->GetPlayLength()));
    // Non-looping clips retain their last frame.
    if(Id>=22700 && Id<=22713 || Id==26800 || Id==26801 || Id==26820)
        if(auto* Clip=AC6Sequence(Id))AC6Time=std::clamp(Time,0.f,Clip->GetPlayLength());
    const float Target=Id?1.f:0.f;
    const float Step=DeltaTime/.10f;
    AC6Weight+=std::clamp(Target-AC6Weight,-Step,Step);
}
void UMechaAnimInstance::BlendAC6Locomotion(FCompactPose& Pose,const TArray<FBoneInfo>& Bones)
{
    FCompactPose Target;
    if(auto* Clip=AC6Sequence(AC6ClipId))Clip->GetAnimationPose(AC6Time,Target,Bones,false);
    else Target=AC6LastPose;
    if(Target.GetNumBones()!=Bones.Num())return;
    const float Blend=std::clamp(AC6Transition/.10f,0.f,1.f);
    if(AC6TransitionPose.GetNumBones()==Bones.Num() && AC6ClipId && Blend<1)
        for(int I=0;I<Bones.Num();++I)
        {
            Target[I].Location=FMath::Lerp(AC6TransitionPose[I].Location,Target[I].Location,Blend);
            Target[I].Rotation=FMath::Slerp(AC6TransitionPose[I].Rotation,Target[I].Rotation,Blend).Normalized();
            Target[I].Scale=FMath::Lerp(AC6TransitionPose[I].Scale,Target[I].Scale,Blend);
        }
    AC6LastPose=Target;
    for(int I=0;I<Bones.Num();++I)
    {
        Pose[I].Location=FMath::Lerp(Pose[I].Location,Target[I].Location,AC6Weight);
        Pose[I].Rotation=FMath::Slerp(Pose[I].Rotation,Target[I].Rotation,AC6Weight).Normalized();
        Pose[I].Scale=FMath::Lerp(Pose[I].Scale,Target[I].Scale,AC6Weight);
    }
}
