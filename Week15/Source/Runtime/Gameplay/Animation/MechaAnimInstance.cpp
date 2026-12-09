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
    LastHitCount=0;HitTime=10.0f;HitStrength=HitAlpha=DownAlpha=HeadHitAlpha=0.0f;HitDirection=FVector::ZeroVector;
    StunTime=StunDuration=0.0f;StunJoltTime=10.0f;
    HitAmplitude=HitSide=1.0f;HitVariant=HitRecoil;LastHitVariant=-1;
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
    {
        // 강하 자세: 웅크림은 빨리 들어가고(착지 순간 쾅), 일어설 때는 천천히
        auto Ease = [this](float& V, float Target, float Up, float Down) { V += (Target - V) * (1.0f - std::exp(-(Target > V ? Up : Down) * LastDelta)); };
        Ease(DropFall, DropFallTarget, 6.0f, 9.0f);
        Ease(DropHero, DropHeroTarget, 22.0f, 1.6f);
        HeroTime = DropHeroTarget > 0.5f ? HeroTime + LastDelta : 10.0f;
    }
    if (StunTime < StunDuration) StunTime = std::min(StunDuration, StunTime + LastDelta);
    if (SkillId > 0) { SkillTime += LastDelta; if (SkillTime >= SkillDuration) SkillId = 0; }
    StunJoltTime += LastDelta;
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
        // Idle: 땅에 서서 멈춰 있고 공격 중이 아니면 서서히 켜고, 움직이면 빨리 끈다
        const bool Still = !Mecha->IsFalling() && V.Size() < 0.15f && !Mecha->GetMechaCombat()->IsAttacking() && !IsSkillPlaying()
            && !Mecha->GetMechaMovement()->IsQuickBoosting() && !Mecha->GetMechaMovement()->IsAssaultBoosting();
        IdleAlpha += ((Still ? 1.0f : 0.0f) - IdleAlpha) * (1.0f - std::exp(-(Still ? 2.5f : 10.0f) * LastDelta));
        IdleTime += LastDelta;
        const bool Air = Mecha->IsFalling() && !Mecha->GetMechaMovement()->IsQuickBoosting() && !Mecha->GetMechaMovement()->IsAssaultBoosting()
            && DropFallTarget < 0.01f && DropHeroTarget < 0.01f;
        AirAlpha += ((Air ? 1.0f : 0.0f) - AirAlpha) * (1.0f - std::exp(-(Air ? 7.0f : 14.0f) * LastDelta));
        const float Breath = std::sin(IdleTime * 6.2831853f / 3.8f);              // 3.8초 숨쉬기
        const float Shift = std::sin(IdleTime * 6.2831853f / 7.3f);               // 7.3초 좌우 무게 옮기기
        const float IdleForward = IdleAlpha * (1.5f + 0.8f * Breath);             // 살짝 숙이고 숨에 따라 들썩
        const float IdleSide = IdleAlpha * 1.6f * Shift;
        ForwardLean += (Forward * (MoveLean + QuickBoostAlpha * 4.0f) + Brake * 3.0f + IdleForward - ForwardLean) * Alpha;
        SideLean += (-Side * SideLeanLimit + IdleSide - SideLean) * Alpha;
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
        // Idle: 무릎을 조금 더 굽혀 힘을 빼고, 숨쉬기에 맞춰 살짝 오르내린다 (팔꿈치도 같이 굽는다)
        const float IdleBend = IdleAlpha * (4.0f + 1.6f * std::sin(IdleTime * 6.2831853f / 3.8f + 0.6f));
        const float Bend = DirectionBend + QuickBoostAlpha * 6.0f + HitLegBend() + DownAlpha * 34.0f + IdleBend;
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
    ApplyIdleLook(Output.Pose, Bones);
    ApplyReadyStance(Output.Pose, Bones);
    ApplySkillPose(Output.Pose, Bones);
    ApplyHitReaction(Output.Pose, Bones);
    ApplyStunPose(Output.Pose, Bones);
    ApplyDropPose(Output.Pose, Bones);
    ApplyDropFists(Output.Pose,Bones); // 손을 펴고 있지 않게 모든 애니메이션에서 주먹을 쥔다
}

uint32 UMechaAnimInstance::NextRandom()
{
    // xorshift32: 애니메이션 연출용이라 가볍고 결정적인 걸로 충분하다
    HitSeed ^= HitSeed << 13; HitSeed ^= HitSeed >> 17; HitSeed ^= HitSeed << 5;
    return HitSeed;
}

float UMechaAnimInstance::HitCurve(float Time) const
{
    const float In = 0.07f;
    if (Time < 0.0f) return 0.0f;
    if (Time < In)
    {
        const float X = Time / In;
        return X * X * (3.0f - 2.0f * X);
    }
    if (Time >= HitDuration) return 0.0f;
    // 처음 일부는 젖힌 채 버티고(맞은 게 읽히도록), 감쇠 스프링으로 돌아오며 반대쪽으로 조금 넘어갔다 멈춘다
    const float U = (Time - In) / std::max(HitDuration - In, 0.01f);
    const float Hold = HitVariant == HitStagger ? 0.32f : HitVariant == HitBuckle ? 0.3f : 0.22f;
    const float V = U < Hold ? 0.0f : (U - Hold) / (1.0f - Hold);
    const float Swings = HitVariant == HitTwist ? 2.5f : 1.5f; // 비틀림은 한 번 더 되돌아 흔들린다
    return (1.0f - V) * (1.0f - V) * std::cos(V * 3.14159265f * Swings);
}

float UMechaAnimInstance::HitLegBend() const
{
    const float A = std::max(HitAlpha, 0.0f) * HitAmplitude;
    switch (HitVariant)
    {
    case HitBuckle:  return A * (18.0f + 22.0f * HitStrength); // 무릎이 꺾이며 주저앉을 뻔한다
    case HitStagger: return A * (10.0f + 16.0f * HitStrength);
    case HitTwist:   return A * 6.0f * HitStrength;
    default:         return A * 14.0f * HitStrength;
    }
}

void UMechaAnimInstance::UpdateHitReaction(float DeltaTime)
{
    auto* M = Cast<AMechaCharacter>(TryGetPawnOwner());
    auto* Health = M ? M->GetMechaHealth() : nullptr;
    if (!Health) return;
    if (Health->HitCount != LastHitCount)
    {
        // HitCount는 리셋 때 0으로 돌아간다: 늘어났을 때만 새 피격으로 본다
        if (Health->HitCount > LastHitCount && Health->LastDamage > 0.0f && !M->GetMechaCombat()->IsDashTravel())
        {
            // C++ 피해 기준: 잡몹 한 대 ~33, 보스 강타 ~150
            HitStrength = std::clamp(Health->LastDamage / 90.0f, 0.35f, 1.0f);
            FVector Push = GetSkelMeshComponent()->GetWorldRotation().Quaternion().Inverse().RotateVector(Health->LastDirection);
            Push.Z = 0.0f;
            // 방향을 모르면 뒤로 젖힌다
            HitDirection = Push.SizeSquared() > 0.0001f ? Push.GetSafeNormal() : -AC6Forward;
            const float Cross = AC6Forward.X * HitDirection.Y - AC6Forward.Y * HitDirection.X;
            HitSide = std::abs(Cross) > 0.15f ? (Cross > 0.0f ? 1.0f : -1.0f) : ((NextRandom() & 1u) ? 1.0f : -1.0f);
            HitAmplitude = 0.85f + 0.3f * static_cast<float>(NextRandom() % 1000u) / 1000.0f;
            // 강타는 대개 크게 휘청이고, 나머지는 세 변형 중 직전과 다른 것
            int Pick;
            if (HitStrength >= 0.8f && LastHitVariant != HitStagger && (NextRandom() % 100u) < 65u) Pick = HitStagger;
            else
            {
                const int Count = HitStrength >= 0.8f ? 4 : 3;
                Pick = static_cast<int>(NextRandom() % static_cast<uint32>(Count));
                if (Pick == LastHitVariant) Pick = (Pick + 1 + static_cast<int>(NextRandom() % static_cast<uint32>(Count - 1))) % Count;
            }
            HitVariant = LastHitVariant = Pick;
            switch (HitVariant)
            {
            case HitTwist:   HitDuration = 0.55f + 0.35f * HitStrength; break;
            case HitBuckle:  HitDuration = 0.6f + 0.4f * HitStrength; break;
            case HitStagger: HitDuration = 0.8f + 0.45f * HitStrength; break;
            default:         HitDuration = 0.45f + 0.4f * HitStrength; break;
            }
            HitTime = 0.0f;
        }
        LastHitCount = Health->HitCount;
    }
    HitTime += DeltaTime;
    HitAlpha = M->GetMechaCombat()->IsDashTravel()?0:HitCurve(HitTime);
    HeadHitAlpha = M->GetMechaCombat()->IsDashTravel()?0:HitCurve(HitTime - (HitVariant == HitStagger ? 0.09f : 0.05f));
    const float DownTarget = M->IsMechaDestroyed() ? 1.0f : 0.0f;
    // 쓰러질 때는 무겁게 가속하며, 수리되면 천천히 일어선다
    DownAlpha = DownTarget > DownAlpha ? std::min(1.0f, DownAlpha + DeltaTime * (0.6f + 2.4f * DownAlpha))
                                       : std::max(0.0f, DownAlpha - DeltaTime * 0.8f);
}

void UMechaAnimInstance::ApplyHitReaction(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const
{
    const float A = HitAlpha * HitAmplitude;
    const float H = HeadHitAlpha * HitAmplitude;
    const float S = HitStrength;
    const float DownEase = DownAlpha * DownAlpha * (3.0f - 2.0f * DownAlpha);
    if (std::abs(A) < 0.001f && std::abs(H) < 0.001f && DownEase <= 0.0f) return;
    const int Hip = Bone(Bones, "BD_Hips");
    if (Hip < 0) return;
    const FVector Up(0, 0, 1);
    auto Rot = [](const FVector& Axis, float Degrees) { return FQuat::MakeFromAxisAngle(Axis, FMath::DegreesToRadians(Degrees)); };
    FQuat Body = FQuat::Identity(), Head = FQuat::Identity();
    float LeftArm = 0.0f, RightArm = 0.0f; // + = 들어 올림
    if ((std::abs(A) >= 0.001f || std::abs(H) >= 0.001f) && HitDirection.SizeSquared() > 0.5f)
    {
        // Up을 (Up × 밀린 방향) 축으로 돌리면 윗몸이 밀린 쪽으로 젖혀진다
        const FVector Tilt = Up.Cross(HitDirection).GetSafeNormal();
        const FVector Fold = AC6Forward.SizeSquared() > 0.5f ? Up.Cross(AC6Forward).GetSafeNormal() : Tilt;
        const float Arm = std::max(A, 0.0f) * S;
        switch (HitVariant)
        {
        case HitTwist:
            // 맞은 어깨가 뒤로 밀리며 몸통이 돌아가고, 머리는 반대로 꺾였다 따라온다
            Body = (Rot(Up, -HitSide * A * (16.0f + 22.0f * S)) * Rot(Tilt, A * (5.0f + 6.0f * S))).Normalized();
            Head = (Rot(Up, HitSide * H * (8.0f + 10.0f * S)) * Rot(Tilt, H * 8.0f)).Normalized();
            (HitSide > 0.0f ? RightArm : LeftArm) = Arm * 30.0f;
            (HitSide > 0.0f ? LeftArm : RightArm) = -Arm * 8.0f;
            break;
        case HitBuckle:
            // 배를 맞은 것처럼 앞으로 접히고(밀린 방향과 상관없이) 머리가 떨궈진다
            Body = (Rot(Fold, A * (12.0f + 14.0f * S)) * Rot(Tilt, A * (4.0f + 5.0f * S))).Normalized();
            Head = Rot(Fold, H * (14.0f + 12.0f * S));
            LeftArm = RightArm = -Arm * 14.0f;
            break;
        case HitStagger:
        {
            // 크게 젖혀지며 옆으로 비틀거린다. 머리가 늦게 채찍처럼 꺾이고 두 팔이 허우적댄다
            const FVector Roll = HitDirection.GetSafeNormal();
            Body = (Rot(Tilt, A * (18.0f + 20.0f * S)) * Rot(Roll, HitSide * A * (6.0f + 8.0f * S))).Normalized();
            Head = (Rot(Tilt, H * (16.0f + 16.0f * S)) * Rot(Up, -HitSide * H * 10.0f)).Normalized();
            LeftArm = Arm * (24.0f + (HitSide < 0.0f ? 10.0f : 0.0f));
            RightArm = Arm * (24.0f + (HitSide > 0.0f ? 10.0f : 0.0f));
            break;
        }
        default:
            Body = Rot(Tilt, A * (12.0f + 16.0f * S));
            Head = Rot(Tilt, H * (10.0f + 12.0f * S));
            LeftArm = RightArm = Arm * 14.0f;
            break;
        }
    }
    if (DownEase > 0.0f && AC6Forward.SizeSquared() > 0.5f)
    {
        const FVector Axis = Up.Cross(AC6Forward).GetSafeNormal();
        Body = (Rot(Axis, 24.0f * DownEase) * Body).Normalized();
        Head = (Rot(Axis, 22.0f * DownEase) * Head).Normalized();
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
    // 파괴: 팔이 축 늘어진다
    LeftArm -= DownEase * 35.0f;
    RightArm -= DownEase * 35.0f;
    for (const char* Name : {"AL_LeftArm", "AR_RightArm"})
    {
        const bool bLeft = Name[1] == 'L';
        const float Degrees = bLeft ? LeftArm : RightArm;
        if (std::abs(Degrees) <= 0.01f) continue;
        const int Index = Bone(Bones, Name); if (Index < 0) continue;
        const float Sign = bLeft ? 1.0f : -1.0f; // 자세 튜닝 기준 왼팔 +Y·오른팔 -Y가 들어 올림
        Pose[Index].Rotation = (Offset(FVector(0, Sign * Degrees, 0)) * Pose[Index].Rotation).Normalized();
    }
}

namespace
{
    // A를 B로 돌리는 최소 회전
    FQuat Between(const FVector& A, const FVector& B)
    {
        const float D = std::clamp(A.Dot(B), -1.0f, 1.0f);
        FVector Axis = A.Cross(B);
        if (Axis.SizeSquared() < 1e-8f)
        {
            if (D > 0.0f) return FQuat::Identity();
            Axis = FVector(0, 0, 1).Cross(A);
            if (Axis.SizeSquared() < 1e-8f) Axis = FVector(1, 0, 0);
        }
        return FQuat::MakeFromAxisAngle(Axis.GetSafeNormal(), std::acos(D));
    }
    float Smooth01(float V) { V = std::clamp(V, 0.0f, 1.0f); return V * V * (3.0f - 2.0f * V); }
    FQuat AxisAngle(const FVector& Axis, float Degrees) { return FQuat::MakeFromAxisAngle(Axis, FMath::DegreesToRadians(Degrees)); }

    // 절차적 자세 도우미 (강하·기절 자세). 축은 바인드 자세에서 뽑는다: 발끝 방향 = 앞(F), 왼다리 → 오른다리 = 오른쪽(R), 위(U).
    // 길이 단위는 바인드 자세 기준 (키 ~2m = 200). 모든 목표는 컴포넌트 공간
    struct FPoseRig
    {
        FCompactPose& Pose;
        const TArray<FBoneInfo>& Bones;
        TArray<FMatrix> Reference;
        FVector F, R, U = FVector(0, 0, 1);
        int Root = -1, Hip = -1, Neck = -1;

        FPoseRig(FCompactPose& InPose, const TArray<FBoneInfo>& InBones) : Pose(InPose), Bones(InBones)
        {
            FCompactPose RefPose; RefPose.ResetToRefPose(Bones);
            Reference = Components(RefPose, Bones);
            Root = Bone(Bones, "Root"); Hip = Bone(Bones, "BD_Hips"); Neck = Bone(Bones, "HD_Neck");
            const int LUp = Bone(Bones, "LG_LeftUpLeg"), RUp = Bone(Bones, "LG_RightUpLeg");
            const int RFoot = Bone(Bones, "LG_RightFoot"), RToe = Bone(Bones, "LG_RightToeBase");
            if (Root < 0 || Hip < 0 || Neck < 0 || LUp < 0 || RUp < 0 || RFoot < 0 || RToe < 0) { Root = -1; return; }
            F = RefLoc(RToe) - RefLoc(RFoot); F.Z = 0.0f; F = F.GetSafeNormal();
            R = RefLoc(RUp) - RefLoc(LUp); R.Z = 0.0f; R = R.GetSafeNormal();
        }
        bool IsValid() const { return Root >= 0; }
        static FVector Loc(const FMatrix& M) { return FTransform(M).Location; }
        FVector RefLoc(int Index) const { return Loc(Reference[Index]); }
        FVector Dir(float Fw, float Rt, float Up) const { return (F * Fw + R * Rt + U * Up).GetSafeNormal(); }
        FVector Point(float Fw, float Rt, float Up) const { return F * Fw + R * Rt + U * Up; }
        TArray<FMatrix> World() const { return Components(Pose, Bones); }
        void SetWorld(int Index, const FTransform& Target, const TArray<FMatrix>& InWorld)
        {
            const int Parent = Bones[Index].ParentIndex;
            Pose[Index] = Parent >= 0 ? Target.GetRelativeTransform(FTransform(InWorld[Parent])) : Target;
        }
        // Index 마디가 Child 쪽으로 Desired 방향을 가리키게 Weight만큼 돌린다
        void Aim(int Index, int Child, const FVector& Desired, float Weight)
        {
            if (Weight <= 0.001f) return;
            const auto W = World();
            FTransform Target(W[Index]);
            const FVector Current = (Loc(W[Child]) - Target.Location).GetSafeNormal();
            const FQuat Q = FMath::Slerp(FQuat::Identity(), Between(Current, Desired.GetSafeNormal()), std::min(Weight, 1.0f)).Normalized();
            Target.Rotation = (Q * Target.Rotation).Normalized();
            SetWorld(Index, Target, W);
        }
        // Index 마디의 로컬 축 LocalAxis가 Desired 방향을 가리키게 Weight만큼 돌린다 (손에 쥔 칼날 방향 등)
        void AimAxis(int Index, const FVector& LocalAxis, const FVector& Desired, float Weight)
        {
            if (Weight <= 0.001f) return;
            const auto W = World();
            FTransform Target(W[Index]);
            const FVector Current = Target.Rotation.RotateVector(LocalAxis).GetSafeNormal();
            const FQuat Q = FMath::Slerp(FQuat::Identity(), Between(Current, Desired.GetSafeNormal()), std::min(Weight, 1.0f)).Normalized();
            Target.Rotation = (Q * Target.Rotation).Normalized();
            SetWorld(Index, Target, W);
        }
        // Index 마디의 로컬 축 LocalAxis가 Desired를, 그에 수직인 LocalEdge가 DesiredEdge 쪽을 향하게 (축 둘레 롤까지) Weight만큼 돌린다.
        void AimBasis(int Index, const FVector& LocalAxis, const FVector& LocalEdge, const FVector& Desired, FVector DesiredEdge, float Weight)
        {
            if (Weight <= 0.001f) return;
            auto Basis = [](FVector A, FVector E)
            {
                A = A.GetSafeNormal(); E = (E - A * A.Dot(E)).GetSafeNormal();
                FMatrix M = FMatrix::Identity; M.SetAxis(0, A); M.SetAxis(1, E.Cross(A)); M.SetAxis(2, E);
                return FQuat(M).Normalized();
            };
            const FVector D = Desired.GetSafeNormal();
            DesiredEdge = DesiredEdge - D * D.Dot(DesiredEdge);
            if (DesiredEdge.SizeSquared() < 1e-4f) { AimAxis(Index, LocalAxis, Desired, Weight); return; }
            const auto W = World();
            FTransform Target(W[Index]);
            const FVector CurAxis = Target.Rotation.RotateVector(LocalAxis).GetSafeNormal();
            const FVector CurEdge = Target.Rotation.RotateVector(LocalEdge).GetSafeNormal();
            const FQuat Full = (Basis(D, DesiredEdge) * Basis(CurAxis, CurEdge).Inverse()).Normalized();
            const FQuat Q = FMath::Slerp(FQuat::Identity(), Full, std::min(Weight, 1.0f)).Normalized();
            Target.Rotation = (Q * Target.Rotation).Normalized();
            SetWorld(Index, Target, W);
        }
        // 두 마디 IK: Upper(어깨·고관절)에서 Lower(팔꿈치·무릎)를 거쳐 End(손목·발목)가 Goal에 닿게. Pole 쪽으로 관절이 꺾인다
        void TwoBone(int Upper, int Lower, int End, const FVector& Goal, const FVector& Pole)
        {
            const float L1 = (RefLoc(Lower) - RefLoc(Upper)).Size();
            const float L2 = (RefLoc(End) - RefLoc(Lower)).Size();
            const auto W = World();
            const FVector A = Loc(W[Upper]);
            FVector ToGoal = Goal - A;
            const float D = std::clamp(ToGoal.Size(), std::abs(L1 - L2) + 0.5f, L1 + L2 - 0.5f);
            ToGoal = ToGoal.GetSafeNormal();
            const float Along = (L1 * L1 - L2 * L2 + D * D) / (2.0f * D);
            const float Height = std::sqrt(std::max(L1 * L1 - Along * Along, 0.0f));
            FVector Side = Pole - ToGoal * Pole.Dot(ToGoal);
            Side = Side.SizeSquared() > 1e-6f ? Side.GetSafeNormal() : U;
            const FVector Joint = A + ToGoal * Along + Side * Height;
            const FVector EndPoint = A + ToGoal * D;
            Aim(Upper, Lower, Joint - A, 1.0f);
            Aim(Lower, End, EndPoint - Joint, 1.0f);
        }
        // 상체 가지(몸통·양팔·머리)는 따로 떨어진 가지라 같은 골반 축으로 함께 돌린다. 머리는 Head만큼 더
        void RotateUpper(const FQuat& Body, const FQuat& Head)
        {
            const auto W = World();
            const FVector Pivot = Loc(W[Hip]);
            for (const char* Name : { "BD_Hips", "AL_Spine2", "AR_Spine2", "HD_Neck" })
            {
                const int Index = Bone(Bones, Name);
                if (Index < 0) continue;
                FTransform Target(W[Index]);
                Target.Location = Pivot + Body.RotateVector(Target.Location - Pivot);
                Target.Rotation = ((Index == Neck ? Head * Body : Body) * Target.Rotation).Normalized();
                SetWorld(Index, Target, W);
            }
        }
        // 가슴(BD_Spine2)부터 위만 가슴 축으로 돌린다 (골반은 그대로). 허리 위가 따로 비틀리고 옆으로 꺾인다. 머리는 Head만큼 더
        void RotateChest(const FQuat& Body, const FQuat& Head)
        {
            const int Chest = Bone(Bones, "BD_Spine2");
            if (Chest < 0) return;
            const auto W = World();
            const FVector Pivot = (Loc(W[Chest]) * 0.7f + Loc(W[Hip]) * 0.3f);
            for (const char* Name : { "BD_Spine2", "AL_Spine2", "AR_Spine2", "HD_Neck" })
            {
                const int Index = Bone(Bones, Name);
                if (Index < 0) continue;
                FTransform Target(W[Index]);
                Target.Location = Pivot + Body.RotateVector(Target.Location - Pivot);
                Target.Rotation = ((Index == Neck ? Head * Body : Body) * Target.Rotation).Normalized();
                SetWorld(Index, Target, W);
            }
        }
        // 앞으로 LeanDegrees 숙이고, 고개는 LookDegrees만큼 다시 든다
        void LeanBody(float LeanDegrees, float LookDegrees)
        {
            const FVector Axis = U.Cross(F).GetSafeNormal();
            RotateUpper(AxisAngle(Axis, LeanDegrees), AxisAngle(Axis, -LookDegrees));
        }
        // 몸 전체(골반)를 컴포넌트 공간에서 옮긴다
        void MoveRoot(const FVector& Delta)
        {
            const auto W = World();
            const int Parent = Bones[Root].ParentIndex;
            Pose[Root].Location += Parent >= 0 ? W[Parent].Inverse().TransformVector(Delta) : Delta;
        }
    };
}

void UMechaAnimInstance::ApplyReadyStance(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const
{
    const float Air = Smooth01(AirAlpha);
    const float Idle = Smooth01(IdleAlpha);
    const float Weight = std::max(Air, Idle) * (1.0f - std::clamp(AC6Weight, 0.0f, 1.0f))
        * (1.0f - std::max({ AttackWeight, Smooth01(DownAlpha), Smooth01(DropFall), Smooth01(DropHero) }));
    if (Weight <= 0.001f) return;
    FPoseRig Rig(Pose, Bones);
    if (!Rig.IsValid()) return;
    const int LUp = Bone(Bones, "LG_LeftUpLeg"), LKnee = Bone(Bones, "LG_LeftLeg"), LFoot = Bone(Bones, "LG_LeftFoot"), LToe = Bone(Bones, "LG_LeftToeBase");
    const int RUp = Bone(Bones, "LG_RightUpLeg"), RKnee = Bone(Bones, "LG_RightLeg"), RFoot = Bone(Bones, "LG_RightFoot"), RToe = Bone(Bones, "LG_RightToeBase");
    for (int I : { LUp, LKnee, LFoot, LToe, RUp, RKnee, RFoot, RToe }) if (I < 0) return;
    const float Hover = Air / std::max(Air + Idle, 0.001f);
    auto ToeHeight = [&]()
    {
        const auto WorldPose = Rig.World();
        return std::min(FPoseRig::Loc(WorldPose[LToe]).Z, FPoseRig::Loc(WorldPose[RToe]).Z);
    };
    const float GroundHeight = Idle > 0.001f ? ToeHeight() : 0.0f;
    // Give the left leg a slight lead and let both knees point out from the hips.
    Rig.Aim(LUp, LKnee, Rig.Dir(0.26f + 0.10f * Hover, -0.30f, -1.0f), Weight);
    Rig.Aim(LKnee, LFoot, Rig.Dir(-0.11f, -0.11f, -1.0f), Weight);
    Rig.Aim(LFoot, LToe, Rig.Dir(1.0f, -0.18f, -0.30f * Hover), Weight);
    Rig.Aim(RUp, RKnee, Rig.Dir(-0.03f + 0.10f * Hover, 0.33f, -1.0f), Weight);
    Rig.Aim(RKnee, RFoot, Rig.Dir(-0.18f - 0.12f * Hover, 0.13f, -1.0f), Weight);
    Rig.Aim(RFoot, RToe, Rig.Dir(1.0f, 0.20f, -0.38f * Hover), Weight);
    if (Idle > 0.001f)
        Rig.MoveRoot(Rig.U * ((GroundHeight - ToeHeight()) * (1.0f - Hover)));
}

namespace
{
    // 스킬 동작의 베는 구간 (초). 검 궤적은 이 구간에만 그린다
    struct FSkillSlash { float Start, End; };
    const FSkillSlash Skill1Slashes[] = { { 0.15f, 0.95f } };
    const FSkillSlash Skill2Slashes[] = { { 0.40f, 0.58f } };
    const FSkillSlash Skill3Slashes[] = { { 0.14f, 0.31f }, { 0.44f, 0.61f }, { 0.74f, 0.90f }, { 1.05f, 1.32f } };

    // 3번 스킬(검풍 난무) 키프레임. 방향은 F(앞)·R(오른쪽)·U(위) 성분. Arm = 위팔, Fore = 아래팔, Blade = 칼끝이 가리키는 쪽.
    // Yaw = 허리 비틀기(오른쪽 +), Lean = 앞으로 숙임, Tilt = 옆으로 꺾기(오른 어깨가 내려가면 +), Crouch = 골반 낮춤, Step = 골반을 앞으로(체중 이동).
    // 왼팔은 TwoHand면 오른팔을 좌우로 뒤집어 칼자루를 함께 쥐고, 아니면 가슴 앞에 든다
    struct FSkillKey
    {
        float Time, Yaw, Lean, Tilt, Crouch, Step;
        float Arm[3], Fore[3], Blade[3];
        bool TwoHand;
    };
    const FSkillKey Skill3Keys[] = {
        // 시각   허리    숙임  꺾기  낮춤  앞     위팔                   아래팔                 칼끝
        { 0.00f,   0.0f,  0.0f,  0.0f,  0.0f,  0.0f, { 0.3f, 0.6f,-0.7f}, { 0.8f, 0.2f,-0.4f}, { 0.9f, 0.1f,-0.3f}, false },
        { 0.14f,  50.0f, -8.0f, -6.0f, 12.0f, -8.0f, {-0.2f, 0.6f, 0.8f}, { 0.1f, 0.3f, 1.0f}, {-0.5f, 0.4f, 0.8f}, false }, // 오른 어깨 위로 치켜들고 뒤로 체중
        { 0.31f, -45.0f, 24.0f,-18.0f, 26.0f, 18.0f, { 0.8f,-0.4f,-0.3f}, { 0.7f,-0.6f,-0.4f}, { 0.5f,-0.75f,-0.4f}, false }, // 1: 사선 내려베기 (오른 위 → 왼 아래)
        { 0.44f, -58.0f, 18.0f,-16.0f, 24.0f, 14.0f, { 0.4f,-0.6f,-0.7f}, { 0.5f,-0.5f,-0.7f}, { 0.25f,-0.5f,-0.8f}, false }, // 왼 아래에서 버팀
        { 0.61f,  52.0f,-10.0f,  8.0f,  8.0f,  6.0f, { 0.6f, 0.5f, 0.6f}, { 0.4f, 0.4f, 0.85f}, { 0.3f, 0.5f, 0.8f}, false }, // 2: 올려베기 (왼 아래 → 오른 위)
        { 0.74f,   0.0f,-18.0f,  0.0f,  4.0f, -8.0f, { 0.0f, 0.25f, 1.0f}, {-0.3f, 0.0f, 1.0f}, {-0.8f, 0.0f, 0.55f}, true },  // 두 손으로 머리 위 뒤로, 몸을 젖힌다
        { 0.90f,   0.0f, 36.0f,  0.0f, 40.0f, 24.0f, { 0.9f, 0.12f,-0.2f}, { 0.85f, 0.0f,-0.5f}, { 0.8f, 0.0f,-0.6f}, true },  // 3: 내려찍기 (앞으로 내딛으며)
        { 1.05f,  90.0f,  8.0f, 12.0f, 28.0f,  4.0f, {-0.2f, 1.0f, 0.05f}, {-0.6f, 0.8f, 0.05f}, {-0.9f, 0.4f, 0.05f}, false }, // 몸을 오른쪽으로 감고 칼을 뒤로
        { 1.17f, -10.0f, 16.0f,  2.0f, 32.0f, 16.0f, { 0.9f, 0.4f, 0.05f}, { 1.0f, 0.0f, 0.05f}, { 1.0f, 0.0f, 0.05f}, false }, // 4: 마무리 휘감기 (앞을 지나)
        { 1.32f,-120.0f, 20.0f,-10.0f, 32.0f, 20.0f, { 0.3f,-1.0f, 0.05f}, { 0.6f,-0.8f, 0.0f}, { 0.5f,-0.85f, 0.05f}, false }, //    … 왼쪽 끝까지
        { 1.65f,-112.0f, 12.0f, -6.0f, 24.0f, 14.0f, { 0.3f,-1.0f,-0.2f}, { 0.6f,-0.8f,-0.2f}, { 0.5f,-0.8f,-0.3f}, false }, // 남은 자세 (끝에서 풀린다)
    };
    constexpr int Skill3KeyCount = int(sizeof(Skill3Keys) / sizeof(Skill3Keys[0]));
    // 베기 구간(키 I → I+1)인지. 7→8→9는 한 번의 긴 휘감기
    bool IsSkill3Slash(int I) { return I == 1 || I == 3 || I == 5 || I == 7 || I == 8; }
}

uint32 UMechaAnimInstance::GetSkillTrailKey() const
{
    if (!IsSkillPlaying()) return 0;
    const FSkillSlash* List = nullptr; int Count = 0;
    if (SkillId == 1) { List = Skill1Slashes; Count = 1; }
    else if (SkillId == 2) { List = Skill2Slashes; Count = 1; }
    else if (SkillId == 3) { List = Skill3Slashes; Count = 4; }
    for (int I = 0; I < Count; ++I)
        if (SkillTime >= List[I].Start && SkillTime <= List[I].End)
            return (SkillPlayCount << 4) | uint32(I + 1);
    return 0;
}

void UMechaAnimInstance::ApplySkillPose(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const
{
    if (!IsSkillPlaying()) return;
    FPoseRig Rig(Pose, Bones);
    if (!Rig.IsValid()) return;
    const int LUp = Bone(Bones, "LG_LeftUpLeg"), LKnee = Bone(Bones, "LG_LeftLeg"), LFoot = Bone(Bones, "LG_LeftFoot");
    const int RUp = Bone(Bones, "LG_RightUpLeg"), RKnee = Bone(Bones, "LG_RightLeg"), RFoot = Bone(Bones, "LG_RightFoot");
    const int LArm = Bone(Bones, "AL_LeftArm"), LFore = Bone(Bones, "AL_LeftForeArm"), LHand = Bone(Bones, "AL_LeftHand");
    const int RArm = Bone(Bones, "AR_RightArm"), RFore = Bone(Bones, "AR_RightForeArm"), RHand = Bone(Bones, "AR_RightHand");
    for (int I : { LUp, LKnee, LFoot, RUp, RKnee, RFoot, LArm, LFore, LHand, RArm, RFore, RHand }) if (I < 0) return;
    // 손 로컬 칼날 축: 손목을 돌려 칼이 원하는 쪽을 가리키게 한다
    FVector BladeAxis = FVector::ZeroVector, BladeEdge = FVector::ZeroVector;
    if (auto* Owner = Cast<AMechaCharacter>(TryGetPawnOwner()))
    {
        BladeAxis = Owner->GetMechaCombat()->GetBladeAxisInHand();
        BladeEdge = Owner->GetMechaCombat()->GetBladeEdgeInHand();
    }
    const float T = SkillTime, D = SkillDuration;
    auto Env = [&](float In, float Out) { return Smooth01(T / In) * Smooth01((D - T) / Out); };
    auto Dir = [&](float Fw, float Rt, float Up) { return Rig.Dir(Fw, Rt, Up); };
    // 두 방향 사이를 호를 따라 잇는다 (직선 보간은 반대쪽으로 갈 때 0을 지난다)
    auto Arc = [](const FVector& A, const FVector& B, float X)
    {
        const FQuat Q = FMath::Slerp(FQuat::Identity(), Between(A.GetSafeNormal(), B.GetSafeNormal()), std::clamp(X, 0.0f, 1.0f)).Normalized();
        return Q.RotateVector(A.GetSafeNormal()).GetSafeNormal();
    };
    // 칼끝이 Desired를 가리키고, 날이 Swing(휘두르는 쪽)을 향하게 손목을 돌린다. 옆면이 아니라 날로 베게 된다
    auto AimBlade = [&](const FVector& Desired, const FVector& Swing, float Weight)
    {
        if (BladeAxis.SizeSquared() < 0.5f) return;
        if (BladeEdge.SizeSquared() > 0.5f) Rig.AimBasis(RHand, BladeAxis, BladeEdge, Desired, Swing, Weight);
        else Rig.AimAxis(RHand, BladeAxis, Desired, Weight);
    };
    // 방향 A에서 B로 호를 따라 갈 때 A에서의 진행 방향 / 호 A→B 끝(B)에서 계속 나아가는 방향
    auto Toward = [](const FVector& A, const FVector& B) { const FVector a = A.GetSafeNormal(), b = B.GetSafeNormal(); return (b - a * a.Dot(b)).GetSafeNormal(); };
    auto Onward = [](const FVector& A, const FVector& B) { const FVector a = A.GetSafeNormal(), b = B.GetSafeNormal(); return (b * a.Dot(b) - a).GetSafeNormal(); };
    // 골반을 Down만큼 내리고 발은 제자리에 둔다 (두 마디 IK, 무릎은 앞쪽 바깥으로)
    auto Crouch = [&](float Down, float Spread, const FVector& Shift = FVector::ZeroVector)
    {
        if (Down <= 0.01f && Shift.SizeSquared() < 1e-4f) return;
        const auto W = Rig.World();
        const FVector LGoal = FPoseRig::Loc(W[LFoot]) - Rig.R * Spread, RGoal = FPoseRig::Loc(W[RFoot]) + Rig.R * Spread;
        Rig.MoveRoot(FVector(0, 0, -Down) + Shift);
        Rig.TwoBone(LUp, LKnee, LFoot, LGoal, Dir(1.0f, -0.35f, 0.0f));
        Rig.TwoBone(RUp, RKnee, RFoot, RGoal, Dir(1.0f, 0.35f, 0.0f));
    };
    const FVector Up = Rig.U;

    if (SkillId == 1)
    {
        // 회전 베기: 왼쪽으로 몸을 감았다가(0.15초) 칼 든 오른팔을 옆으로 뻗은 채 두 바퀴 돈다. 칼은 팔 끝에서 수평으로 바깥을 향한다
        const float W = Env(0.12f, 0.18f);
        const float Spin = Smooth01((T - 0.15f) / 0.8f);
        const float Angle = T < 0.15f ? -50.0f * Smooth01(T / 0.15f) : -50.0f + 770.0f * Spin;
        Crouch(16.0f * W, 10.0f * W);
        Rig.LeanBody(10.0f * W, 8.0f * W);
        Rig.Aim(RArm, RFore, Dir(0.35f, 1.0f, -0.05f), W);
        Rig.Aim(RFore, RHand, Dir(0.75f, 0.65f, 0.05f), W);
        // 오른쪽(+)으로 돌므로 칼은 U × 칼끝 방향으로 움직인다
        AimBlade(Dir(0.85f, 0.5f, 0.0f), Up.Cross(Dir(0.85f, 0.5f, 0.0f)), W);
        Rig.Aim(LArm, LFore, Dir(0.05f, -1.0f, -0.3f), W);
        Rig.Aim(LFore, LHand, Dir(0.25f, -0.9f, -0.35f), W);
        const float Applied = T < 0.15f ? Angle * W : Angle; // 큰 각도는 무게로 섞지 않는다 (끝은 720도 = 제자리)
        Rig.RotateUpper(AxisAngle(Up, Applied), FQuat::Identity());
    }
    else if (SkillId == 2)
    {
        // 대지 강타: 두 손으로 칼을 머리 위 뒤로 치켜들며 몸을 젖혔다가(0.42초) 깊게 주저앉으며 앞쪽 땅을 내리찍고 버틴다
        const float W = Env(0.1f, 0.35f);
        const float Raise = Smooth01(T / 0.42f), Slam = Smooth01((T - 0.42f) / 0.12f);
        const float Lean = -12.0f * Raise * (1.0f - Slam) + 34.0f * Slam;
        Crouch((10.0f * Raise * (1.0f - Slam) + 48.0f * Slam) * W, (4.0f + 12.0f * Slam) * W);
        Rig.LeanBody(Lean * W, Lean * 0.55f * W);
        const FVector RA = Arc(Dir(0.15f, 0.2f, 1.0f), Dir(0.85f, 0.15f, -0.35f), Slam);
        const FVector RF = Arc(Dir(0.0f, -0.1f, 1.0f), Dir(0.75f, -0.05f, -0.65f), Slam);
        const FVector LA = Arc(Dir(0.15f, -0.2f, 1.0f), Dir(0.85f, -0.15f, -0.35f), Slam);
        const FVector LF = Arc(Dir(0.0f, 0.1f, 1.0f), Dir(0.75f, 0.05f, -0.65f), Slam);
        const float ArmW = W * std::max(Raise, Slam);
        Rig.Aim(RArm, RFore, RA, ArmW); Rig.Aim(RFore, RHand, RF, ArmW);
        Rig.Aim(LArm, LFore, LA, ArmW); Rig.Aim(LFore, LHand, LF, ArmW);
        const FVector BladeNow = Arc(Dir(-0.75f, 0.0f, 0.65f), Dir(0.6f, 0.0f, -0.8f), Slam);
        AimBlade(BladeNow, Toward(BladeNow, Dir(0.6f, 0.0f, -0.8f)) + Onward(Dir(-0.75f, 0.0f, 0.65f), Dir(0.6f, 0.0f, -0.8f)) * Slam, ArmW);
    }
    else if (SkillId == 3)
    {
        // 검풍 난무: 사선 내려베기 → 올려베기 → 두 손 내려찍기 → 몸을 감았다 크게 휘감는 마무리.
        // 실제로 베는 것처럼 다리·골반이 먼저, 가슴이 그다음, 팔·칼이 마지막에 따라온다 (같은 키프레임을 조금씩 다른 시각으로 읽는다)
        const float W = Env(0.1f, 0.3f);
        auto V = [&](const float* P) { return Dir(P[0], P[1], P[2]); };
        auto Mirror = [&](const float* P) { return Dir(P[0], -P[1], P[2]); };
        // 키마다 날이 향할 쪽: 베기를 시작하는 키는 다음 키로 가는 방향, 베기가 끝나는 키는 그대로 계속 나아가는 방향
        auto KeyEdge = [&](int I) -> FVector
        {
            I = std::clamp(I, 1, Skill3KeyCount - 2);
            auto BladeOf = [&](int J) { return V(Skill3Keys[J].Blade); };
            if (IsSkill3Slash(I)) return Toward(BladeOf(I), BladeOf(I + 1));
            if (IsSkill3Slash(I - 1)) return Onward(BladeOf(I - 1), BladeOf(I));
            return Toward(BladeOf(I), BladeOf(I + 1));
        };
        // 시각 Time의 구간과 진행도. 베기는 가운데가 빠르게(휘두르는 맛), 나머지는 부드럽게.
        // 7→8→9는 하나의 휘감기라 8에서 멈추지 않게 7은 가속만, 8은 감속만 한다
        auto Segment = [&](float Time, int& K, float& X)
        {
            Time = std::clamp(Time, 0.0f, Skill3Keys[Skill3KeyCount - 1].Time);
            K = 0;
            while (K + 1 < Skill3KeyCount - 1 && Time >= Skill3Keys[K + 1].Time) ++K;
            const float Span = std::max(Skill3Keys[K + 1].Time - Skill3Keys[K].Time, 0.001f);
            const float L = std::clamp((Time - Skill3Keys[K].Time) / Span, 0.0f, 1.0f);
            if (K == 7) X = L * L;
            else if (K == 8) X = 1.0f - (1.0f - L) * (1.0f - L);
            else if (IsSkill3Slash(K)) X = L * L * L * (L * (L * 6.0f - 15.0f) + 10.0f);
            else X = Smooth01(L);
        };
        auto Scalar = [&](float Time, float FSkillKey::* Field)
        {
            int K; float X; Segment(Time, K, X);
            return Skill3Keys[K].*Field + (Skill3Keys[K + 1].*Field - Skill3Keys[K].*Field) * X;
        };
        // 다리·골반 (0.04초 먼저): 낮추고 앞으로 체중을 싣는다
        const float LegT = T + 0.04f;
        Crouch(Scalar(LegT, &FSkillKey::Crouch) * W, 9.0f * W, Rig.F * (Scalar(LegT, &FSkillKey::Step) * W));
        // 숙임·옆 꺾기는 골반 40%, 가슴 60%
        const float Lean = Scalar(T + 0.02f, &FSkillKey::Lean) * W;
        const float Tilt = Scalar(T, &FSkillKey::Tilt) * W;
        const FVector LeanAxis = Up.Cross(Rig.F).GetSafeNormal();
        Rig.RotateUpper(AxisAngle(LeanAxis, Lean * 0.4f), AxisAngle(LeanAxis, -Lean * 0.25f));
        Rig.RotateChest(AxisAngle(Rig.F, Tilt) * AxisAngle(LeanAxis, Lean * 0.6f), AxisAngle(LeanAxis, -Lean * 0.35f) * AxisAngle(Rig.F, -Tilt * 0.6f));
        // 팔·칼 (0.02초 늦게): 채찍처럼 몸을 따라온다
        {
            int K; float X; Segment(T - 0.02f, K, X);
            const FSkillKey& A = Skill3Keys[K];
            const FSkillKey& B = Skill3Keys[K + 1];
            const float Two = (A.TwoHand ? 1.0f - X : 0.0f) + (B.TwoHand ? X : 0.0f);
            Rig.Aim(RArm, RFore, Arc(V(A.Arm), V(B.Arm), X), W);
            Rig.Aim(RFore, RHand, Arc(V(A.Fore), V(B.Fore), X), W);
            // 칼끝은 호로, 날은 칼 축 둘레로 돌려 잇는다 (손목 롤)
            const FVector BladeNow = Arc(V(A.Blade), V(B.Blade), X);
            auto Flat = [&](const FVector& E) { return (E - BladeNow * BladeNow.Dot(E)).GetSafeNormal(); };
            const FVector P0 = Flat(KeyEdge(K)), P1 = Flat(KeyEdge(K + 1));
            const float Roll = std::atan2(P0.Cross(P1).Dot(BladeNow), P0.Dot(P1));
            const FVector EdgeNow = FQuat::MakeFromAxisAngle(BladeNow, Roll * X).RotateVector(P0);
            AimBlade(BladeNow, EdgeNow, W);
            // 왼팔: 한 손일 땐 가슴 앞 방어 자세, 두 손일 땐 오른팔을 뒤집은 쪽으로 칼자루를 함께 쥔다
            const FVector GuardArm = Dir(0.35f, -0.45f, -0.8f), GuardFore = Dir(0.9f, 0.35f, 0.15f);
            Rig.Aim(LArm, LFore, Arc(GuardArm, Arc(Mirror(A.Arm), Mirror(B.Arm), X), Two), W);
            Rig.Aim(LFore, LHand, Arc(GuardFore, Arc(Mirror(A.Fore), Mirror(B.Fore), X), Two), W);
        }
        // 허리 비틀기: 가슴 45%(제때), 골반 55%(0.05초 먼저). 머리는 비틀림의 35%를 되돌려 앞을 본다
        const float ChestYaw = Scalar(T, &FSkillKey::Yaw) * 0.45f * W;
        const float HipYaw = Scalar(T + 0.05f, &FSkillKey::Yaw) * 0.55f * W;
        Rig.RotateChest(AxisAngle(Up, ChestYaw), AxisAngle(Up, -(ChestYaw + HipYaw) * 0.35f));
        Rig.RotateUpper(AxisAngle(Up, HipYaw), FQuat::Identity());
    }
}

void UMechaAnimInstance::ApplyDropPose(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const
{
    const float Fall = Smooth01(DropFall), Hero = Smooth01(DropHero);
    if (Fall <= 0.001f && Hero <= 0.001f) return;
    FPoseRig Rig(Pose, Bones);
    if (!Rig.IsValid()) return;
    const int LUp = Bone(Bones, "LG_LeftUpLeg"), LKnee = Bone(Bones, "LG_LeftLeg"), LFoot = Bone(Bones, "LG_LeftFoot"), LToe = Bone(Bones, "LG_LeftToeBase");
    const int RUp = Bone(Bones, "LG_RightUpLeg"), RKnee = Bone(Bones, "LG_RightLeg"), RFoot = Bone(Bones, "LG_RightFoot"), RToe = Bone(Bones, "LG_RightToeBase");
    const int LArm = Bone(Bones, "AL_LeftArm"), LFore = Bone(Bones, "AL_LeftForeArm"), LHand = Bone(Bones, "AL_LeftHand"), LFinger = Bone(Bones, "AL_LeftHandMiddle1");
    const int RArm = Bone(Bones, "AR_RightArm"), RFore = Bone(Bones, "AR_RightForeArm"), RHand = Bone(Bones, "AR_RightHand");
    for (int I : { LUp, LKnee, LFoot, LToe, RUp, RKnee, RFoot, RToe, LArm, LFore, LHand, LFinger, RArm, RFore, RHand }) if (I < 0) return;
    auto Loc = &FPoseRig::Loc;
    auto Dir = [&](float Fw, float Rt, float Up) { return Rig.Dir(Fw, Rt, Up); };
    auto Point = [&](float Fw, float Rt, float Up) { return Rig.Point(Fw, Rt, Up); };
    const FVector U = Rig.U;

    if (Fall > 0.001f)
    {
        // 낙하: 두 팔을 V자로 치켜들고, 오른다리는 곧게 뻗고 왼무릎은 들어 올린다 (몸은 살짝 젖힌다)
        Rig.LeanBody(-8.0f * Fall, -6.0f * Fall);
        Rig.Aim(LArm, LFore, Dir(0.15f, -0.7f, 0.8f), Fall);
        Rig.Aim(LFore, LHand, Dir(0.2f, -0.35f, 1.0f), Fall);
        Rig.Aim(RArm, RFore, Dir(0.15f, 0.7f, 0.8f), Fall);
        Rig.Aim(RFore, RHand, Dir(0.2f, 0.35f, 1.0f), Fall);
        Rig.Aim(RUp, RKnee, Dir(-0.08f, 0.08f, -1.0f), Fall);
        Rig.Aim(RKnee, RFoot, Dir(-0.2f, 0.0f, -1.0f), Fall);
        Rig.Aim(RFoot, RToe, Dir(0.7f, 0.0f, -1.0f), Fall);
        Rig.Aim(LUp, LKnee, Dir(0.8f, -0.12f, -0.6f), Fall);
        Rig.Aim(LKnee, LFoot, Dir(-0.15f, 0.0f, -1.0f), Fall);
    }
    if(bDropFistsEnabled && Fall>0.001f)
    {
        Rig.Aim(LArm,LFore,Dir(.20f,-.45f,-.88f),Fall);
        Rig.Aim(LFore,LHand,Dir(.80f,-.15f,.20f),Fall);
        Rig.Aim(RArm,RFore,Dir(.15f,.55f,-.82f),Fall);
        Rig.Aim(RFore,RHand,Dir(.65f,.22f,-.15f),Fall);
        const auto W=Rig.World();FTransform Wrist(W[RHand]);
        const FVector Axis=(Wrist.Location-FPoseRig::Loc(W[RFore])).GetSafeNormal();
        Wrist.Rotation=(AxisAngle(Axis,160.0f*Fall)*Wrist.Rotation).Normalized();
        Rig.SetWorld(RHand,Wrist,W);
    }
    if (Hero <= 0.001f) return;

    // 착지 (레퍼런스: 타이탄 낙하): 오른발을 넓게 내딛고 왼무릎을 땅에 꿇은 깊은 자세, 상체를 숙여 왼주먹으로 몸 앞 땅을 짚고,
    // 칼 든 오른팔은 옆으로 내린다. 골반을 내린 뒤 다리는 땅에 맞춰 잡는다. 착지 직후 0.6초는 더 깊게 눌렸다 버틴다
    const float Impact = HeroTime < 0.6f ? (1.0f - HeroTime / 0.6f) * (1.0f - HeroTime / 0.6f) : 0.0f;
    const float AnkleZ = Rig.RefLoc(RFoot).Z;
    const FVector RestRight = Rig.RefLoc(RFoot);
    Rig.MoveRoot(FVector(0, 0, -(66.0f + 8.0f * Impact) * Hero));   // 골반 내리기
    Rig.LeanBody((52.0f + 10.0f * Impact) * Hero, 44.0f * Hero);
    // 오른다리: 바깥 앞으로 넓게 내딛어 발바닥을 땅에 붙이고 무릎은 바깥으로 꺾는다 (IK로 발을 고정)
    auto Lerp = [&](const FVector& X, const FVector& Y) { return X + (Y - X) * Hero; };
    Rig.TwoBone(RUp, RKnee, RFoot, Lerp(RestRight, Point(26.0f, 44.0f, AnkleZ)), Dir(0.7f, 0.7f, 0.1f));
    Rig.Aim(RFoot, RToe, Point(18.0f, 7.0f, -16.0f), Hero);  // 발바닥은 평평하게, 발끝은 살짝 바깥
    // 왼다리: 무릎을 땅에 꿇는다. 허벅지 길이로 무릎이 땅 높이에 오는 자리를 구하고, 정강이·발등은 뒤로 눕힌다
    {
        const auto World = Rig.World();
        const FVector A = Loc(World[LUp]);
        const float L1 = (Rig.RefLoc(LKnee) - Rig.RefLoc(LUp)).Size();
        const float KneeZ = Rig.RefLoc(LToe).Z * 1.6f;
        const float Drop = std::max(A.Z - KneeZ, 0.0f);
        const float Reach = std::sqrt(std::max(L1 * L1 - Drop * Drop, 0.0f));
        const FVector Knee = A + Dir(-0.35f, -0.94f, 0.0f) * Reach - U * std::min(Drop, L1);
        Rig.Aim(LUp, LKnee, Knee - A, Hero);
        Rig.Aim(LKnee, LFoot, Dir(-1.0f, -0.1f, -0.1f), Hero);
        Rig.Aim(LFoot, LToe, Dir(-1.0f, 0.0f, -0.4f), Hero);
    }
    // 왼팔: 몸 앞 가운데 땅을 주먹으로 짚는다 (팔꿈치는 바깥 뒤로). 주먹은 아래로
    {
        const auto World = Rig.World();
        const FVector Wrist = Loc(World[LHand]);
        const FVector Ground = Point(50.0f, -6.0f, AnkleZ - 4.0f);
        Rig.TwoBone(LArm, LFore, LHand, Wrist + (Ground - Wrist) * Hero, Dir(-0.3f, -1.0f, 0.4f));
        Rig.Aim(LHand, LFinger, Dir(0.25f, 0.0f, -1.0f), Hero);
    }
    // 오른팔(칼): 위팔은 옆으로 수평에 가깝게 벌리고 아래팔은 아래 앞으로 늘어뜨린다
    Rig.Aim(RArm, RFore, Dir(-0.15f, 1.0f, -0.25f), Hero);
    Rig.Aim(RFore, RHand, Dir(-0.25f, 0.45f, -1.0f), Hero);
    {
        // 칼날은 손 회전을 따라간다: 손목을 아래팔 축으로 비틀어 칼날이 몸 앞을 가로지르지 않고 옆 뒤로 향하게
        const auto World = Rig.World();
        FTransform Target(World[RHand]);
        const FVector Axis = (Target.Location - Loc(World[RFore])).GetSafeNormal();
        Target.Rotation = (AxisAngle(Axis, 160.0f * Hero) * Target.Rotation).Normalized();
        Rig.SetWorld(RHand, Target, World);
    }
}


void UMechaAnimInstance::ApplyDropFists(FCompactPose& Pose,const TArray<FBoneInfo>& Bones) const
{
    FPoseRig Rig(Pose,Bones);if(!Rig.IsValid())return;
    for(const auto& Side:{std::pair<const char*,const char*>{"AL_","Left"},{"AR_","Right"}})
    {
        const FString Base=FString(Side.first)+Side.second+"Hand";
        const int Hand=Bone(Bones,Base),Index=Bone(Bones,Base+"Index1"),Pinky=Bone(Bones,Base+"Pinky1");
        if(Hand<0||Index<0||Pinky<0)continue;
        const auto W=Rig.World();
        const FQuat Rest=FTransform(Rig.Reference[Hand]).Rotation,Now=FTransform(W[Hand]).Rotation;
        const int I2=Bone(Bones,Base+"Index2");if(I2<0)continue;
        const FVector Out=(Rig.RefLoc(I2)-Rig.RefLoc(Index)).GetSafeNormal();
        const FVector Across=(Rig.RefLoc(Pinky)-Rig.RefLoc(Index)).GetSafeNormal();
        // 손바닥 쪽 (손가락이 말려 들어가는 쪽). 예전 부호는 손등 쪽이라 주먹이 뒤집혀 쥐어졌다
        const FVector Palm=Out.Cross(Across).GetSafeNormal()*(Side.second==FString("Left")?1.0f:-1.0f);
        auto Current=[&](const FVector& V){return Now.RotateVector(Rest.Inverse().RotateVector(V));};
        for(const char* Finger:{"Index","Middle","Ring","Pinky"})
        {
            const FString N=Base+Finger;
            const int A=Bone(Bones,N+"1"),B=Bone(Bones,N+"2"),C=Bone(Bones,N+"3"),D=Bone(Bones,N+"3_end");
            if(A<0||B<0||C<0||D<0)continue;
            Rig.Aim(A,B,Current(Out*.05f+Palm*.998f),1);
            Rig.Aim(B,C,Current(Out*-.998f+Palm*.05f),1);
            const FQuat JointRest=FTransform(Rig.Reference[C]).Rotation;
            const FVector Axis=JointRest.Inverse().RotateVector((Rig.RefLoc(C)-Rig.RefLoc(B)).GetSafeNormal());
            Rig.AimAxis(C,Axis,Current(Out*-.50f-Palm*.866f),1);
        }
        const int A=Bone(Bones,Base+"Thumb1"),B=Bone(Bones,Base+"Thumb2"),C=Bone(Bones,Base+"Thumb3"),D=Bone(Bones,Base+"Thumb3_end");
        if(A>=0&&B>=0&&C>=0&&D>=0){Rig.Aim(A,B,Current(Out*.3f+Across*.65f+Palm*.4f),1);Rig.Aim(B,C,Current(Across*.9f+Palm*.2f),1);const FVector Axis=FTransform(Rig.Reference[C]).Rotation.Inverse().RotateVector((Rig.RefLoc(C)-Rig.RefLoc(B)).GetSafeNormal());Rig.AimAxis(C,Axis,Current(Across*.8f-Palm*.1f),1);}
    }
}

void UMechaAnimInstance::StartStun(float Seconds)
{
    if (!std::isfinite(Seconds)) return;
    if (Seconds <= 0.0f)
    {
        // 남은 시간을 털고 일어나는 마무리 길이로 줄인다
        if (IsStunPlaying()) StunDuration = std::min(StunDuration, StunTime + StunRecover);
        return;
    }
    StunJoltTime = 0.0f;   // 맞을 때마다 다시 움찔
    SkillId = 0;           // 기절하면 스킬 동작이 끊긴다
    if (IsStunPlaying())
    {
        StunDuration = std::max(StunDuration, StunTime + Seconds);
        return;
    }
    StunTime = 0.0f;
    StunDuration = Seconds;
    StunRecover = std::clamp(Seconds * 0.4f, 0.2f, 0.5f);
    StunSide = (NextRandom() & 1u) ? 1.0f : -1.0f;
}

float UMechaAnimInstance::GetStunAlpha() const
{
    if (!IsStunPlaying()) return 0.0f;
    return Smooth01(StunTime / 0.15f) * Smooth01((StunDuration - StunTime) / StunRecover);
}

void UMechaAnimInstance::ApplyStunPose(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const
{
    if (!IsStunPlaying()) return;
    const float Alive = 1.0f - DownAlpha;   // 파괴되면 주저앉는 자세에 넘긴다
    const float T = StunTime, Remaining = StunDuration - StunTime;
    const float Out = Smooth01(Remaining / StunRecover) * Alive;
    // 주저앉기: 감쇠 스프링으로 0.3초쯤 살짝 더 꺾였다가 자리 잡는다
    const float X = T / 0.5f;
    const float Slump = std::clamp(1.0f - std::exp(-4.0f * X) * std::cos(5.0f * X), 0.0f, 1.15f) * Out;
    // 휘청임은 주저앉은 뒤에 커진다
    const float Sway = Smooth01((T - 0.3f) / 0.6f) * Out;
    // 맞은 순간 뒤로 젖혀지는 움찔 (다시 맞으면 또). 빠르게 젖히고 천천히 돌아온다. 머리는 조금 늦게
    auto Pulse = [](float Time, float Length)
    {
        if (Time < 0.0f || Time >= Length) return 0.0f;
        const float V = Time / Length;
        return 1.4f * std::sin(3.14159265f * std::sqrt(V)) * (1.0f - V);
    };
    const float Jolt = Pulse(StunJoltTime, 0.4f) * Alive;
    const float HeadJolt = Pulse(StunJoltTime - 0.06f, 0.45f) * Alive;
    // 털고 일어나기: 마무리 동안 고개를 빠르게 좌우로 턴다
    const float RecoverU = std::clamp(1.0f - Remaining / StunRecover, 0.0f, 1.0f);
    const float ShakeOff = std::sin(3.14159265f * RecoverU) * Alive;
    if (Slump <= 0.001f && Sway <= 0.001f && Jolt <= 0.001f && ShakeOff <= 0.001f) return;

    FPoseRig Rig(Pose, Bones);
    if (!Rig.IsValid()) return;
    const int LUp = Bone(Bones, "LG_LeftUpLeg"), LKnee = Bone(Bones, "LG_LeftLeg"), LFoot = Bone(Bones, "LG_LeftFoot");
    const int RUp = Bone(Bones, "LG_RightUpLeg"), RKnee = Bone(Bones, "LG_RightLeg"), RFoot = Bone(Bones, "LG_RightFoot");
    const int LArm = Bone(Bones, "AL_LeftArm"), LFore = Bone(Bones, "AL_LeftForeArm"), LHand = Bone(Bones, "AL_LeftHand");
    const int RArm = Bone(Bones, "AR_RightArm"), RFore = Bone(Bones, "AR_RightForeArm"), RHand = Bone(Bones, "AR_RightHand");
    for (int I : { LUp, LKnee, LFoot, RUp, RKnee, RFoot, LArm, LFore, LHand, RArm, RFore, RHand }) if (I < 0) return;

    const float S = StunSide;                       // 처음 흔들리는 쪽 (기절마다 랜덤)
    const float Phase = 2.0f * 3.14159265f * 0.8f * T;  // 0.8Hz로 크게 휘청인다
    const float SwayX = std::sin(Phase);
    const float Bob = 0.5f + 0.5f * std::sin(2.0f * Phase);   // 흔들릴 때마다 무릎이 한 번씩 더 꺾인다

    // 발은 지금 자리에 둔다: 골반을 옮긴 뒤 IK로 되돌린다
    const auto Before = Rig.World();
    const FTransform LFootW(Before[LFoot]), RFootW(Before[RFoot]);

    // 골반: 무릎을 굽혀 내려앉고, 좌우로 쏠리며 위아래로 출렁인다. 움찔할 때는 뒤로 밀리며 살짝 뜬다
    Rig.MoveRoot(Rig.Point(-9.0f * Jolt + 5.0f * Slump, 8.0f * S * SwayX * Sway, -(38.0f * Slump + 6.0f * Sway * Bob) + 3.0f * Jolt));

    // 상체: 고꾸라지듯 앞으로 숙이고(움찔 땐 뒤로 젖힘), 골반 반대쪽으로 기울며 비틀린다
    const FVector Pitch = Rig.U.Cross(Rig.F).GetSafeNormal();
    const float Lean = 34.0f * Slump - 20.0f * Jolt + 3.0f * Sway * std::sin(2.0f * Phase + 0.6f);
    const float Roll = 9.0f * S * Sway * std::sin(Phase - 0.45f);
    const float Twist = 7.0f * S * Sway * std::sin(0.5f * Phase + 1.1f);
    const FQuat Body = (AxisAngle(Rig.U, Twist) * AxisAngle(Rig.F, Roll) * AxisAngle(Pitch, Lean)).Normalized();
    // 머리: 힘없이 떨궈져 몸보다 늦게 원을 그리며 돌고, 움찔할 땐 채찍처럼 뒤로 꺾인다. 마무리에서 좌우로 턴다
    const float HeadPitch = 20.0f * Slump + 6.0f * Sway * std::cos(Phase - 1.0f) - 26.0f * HeadJolt;
    const float HeadRoll = 15.0f * S * Sway * std::sin(Phase - 1.0f);
    const float HeadYaw = 10.0f * S * Sway * std::sin(0.5f * Phase - 0.3f) + 22.0f * ShakeOff * std::sin(T * 2.0f * 3.14159265f * 5.5f);
    const FQuat Head = (AxisAngle(Rig.U, HeadYaw) * AxisAngle(Rig.F, HeadRoll) * AxisAngle(Pitch, HeadPitch)).Normalized();
    Rig.RotateUpper(Body, Head);

    // 다리: 발은 그 자리, 무릎은 힘이 빠져 안쪽으로 모인다. 발바닥 각도는 그대로
    const float Knock = 0.3f * std::min(Slump, 1.0f);
    Rig.TwoBone(LUp, LKnee, LFoot, LFootW.Location, Rig.Dir(1.0f, Knock, 0.05f));
    Rig.TwoBone(RUp, RKnee, RFoot, RFootW.Location, Rig.Dir(1.0f, -Knock, 0.05f));
    {
        const auto W = Rig.World();
        FTransform L(W[LFoot]); L.Rotation = LFootW.Rotation; Rig.SetWorld(LFoot, L, W);
        FTransform R(W[RFoot]); R.Rotation = RFootW.Rotation; Rig.SetWorld(RFoot, R, W);
    }

    // 팔: 힘이 빠져 아래로 늘어지고, 몸이 흔들린 만큼 늦게 시계추처럼 흔들린다. 움찔하면 양옆으로 퍼진다
    const float Hang = 0.85f * std::min(Slump, 1.0f);
    const float SwingF = 0.28f * Sway * std::sin(Phase - 1.5f);
    const float SwingR = 0.22f * S * Sway * std::sin(Phase - 1.2f);
    Rig.Aim(LArm, LFore, Rig.Dir(0.22f + SwingF, -0.3f + SwingR, -1.0f), Hang);
    Rig.Aim(LFore, LHand, Rig.Dir(0.45f + 1.4f * SwingF, -0.1f + SwingR, -1.0f), 0.85f * Hang);
    Rig.Aim(RArm, RFore, Rig.Dir(0.3f + SwingF, 0.32f + SwingR, -1.0f), Hang);
    Rig.Aim(RFore, RHand, Rig.Dir(0.6f + SwingF, 0.15f + SwingR, -1.0f), 0.85f * Hang);
    // 칼은 힘없이 쥐어 칼끝이 앞 바닥에 끌린다 (칼날 축 = 손 로컬 -Y, Animations/Mecha/BladeGrip.json의 BladeAxis)
    Rig.AimAxis(RHand, FVector(-0.017f, -0.994f, -0.108f), Rig.Dir(0.8f + 0.5f * SwingF, 0.3f + SwingR, -0.5f), 0.9f * Hang);
    Rig.Aim(LArm, LFore, Rig.Dir(-0.25f, -1.0f, 0.35f), 0.7f * Jolt);
    Rig.Aim(RArm, RFore, Rig.Dir(-0.25f, 1.0f, 0.35f), 0.7f * Jolt);
    // 회로가 튄 듯 가끔 아래팔이 움찔거린다
    auto Twitch = [&](float Offset)
    {
        const float V = std::max(0.0f, std::sin(T * 23.0f + Offset) * std::sin(T * 7.3f + 2.0f * Offset));
        return V * V * V * Sway;
    };
    Rig.Aim(LFore, LHand, Rig.Dir(0.3f, -0.8f, -0.4f), 0.35f * Twitch(0.0f));
    Rig.Aim(RFore, RHand, Rig.Dir(0.6f, 0.8f, -0.4f), 0.35f * Twitch(1.7f));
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

void UMechaAnimInstance::ApplyIdleLook(FCompactPose& Pose, const TArray<FBoneInfo>& Bones) const
{
    // 고개를 천천히 좌우로 둘러보고(9.1초) 살짝 끄덕인다. 공격 중엔 끈다
    const float Weight = IdleAlpha * (1.0f - std::clamp(AttackWeight, 0.0f, 1.0f));
    if (Weight <= 0.001f) return;
    const int Neck = Bone(Bones, "HD_Neck"), Root = Bone(Bones, "Root");
    if (Neck < 0 || Root < 0) return;
    const auto World = Components(Pose, Bones);
    const FQuat RootRot = FTransform(World[Root]).Rotation;
    const float Yaw = 6.0f * std::sin(IdleTime * 6.2831853f / 9.1f) + 2.0f * std::sin(IdleTime * 6.2831853f / 3.3f);
    const float Pitch = 1.5f * std::sin(IdleTime * 6.2831853f / 3.8f + 1.2f);
    const FQuat Look = (FQuat::MakeFromAxisAngle(RootRot.RotateVector(FVector(0,0,1)), FMath::DegreesToRadians(Yaw * Weight)) *
        FQuat::MakeFromAxisAngle(RootRot.RotateVector(FVector(0,1,0)), FMath::DegreesToRadians(Pitch * Weight))).Normalized();
    FTransform Target(World[Neck]);
    Target.Rotation = (Look * Target.Rotation).Normalized();
    const int Parent = Bones[Neck].ParentIndex;
    Pose[Neck] = Parent >= 0 ? Target.GetRelativeTransform(FTransform(World[Parent])) : Target;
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
    const bool Dash=M->GetMechaCombat()->IsDashTravel();
    const bool Quick=Move->IsQuickBoosting()||Dash,Assault=Move->IsAssaultBoosting();
    const bool Ground=!M->IsFalling();
    const FVector Local=GetSkelMeshComponent()->GetWorldRotation().Quaternion().Inverse().RotateVector(Dash?M->GetMechaCombat()->GetDashDirection():Move->GetDriveDirection());
    const float Forward=Local.Dot(AC6Forward),Side=Local.Dot(AC6Right);
    const int Direction=std::abs(Forward)>=std::abs(Side)?(Forward>=0?0:1):(Side<0?2:3);
    int Id=0;float Time=0;
    if(Quick)
    {
        if(!bWasAC6Quick)AC6Direction=Direction;
        const float Duration=std::max(Dash?M->GetMechaCombat()->DashDuration:Move->GetQuickBoostDuration(),.001f);
        const float Elapsed=Dash?M->GetMechaCombat()->Elapsed-M->GetMechaCombat()->DashWindup:Duration-Move->GetQuickBoostRemaining();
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
