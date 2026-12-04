#include "EnginePCH.h"
#include "MechaAnimInstance.h"
#include "Components/MechaCombatComponent.h"
#include "Animation/AnimNodeBase.h"
#include "Components/SkeletalMeshComponent.h"
#include "Components/MechaMovementComponent.h"
#include "Gameplay/Actor/MechaCharacter.h"
#include <algorithm>
#include <cmath>

namespace
{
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
}
void UMechaAnimInstance::NativeInitializeAnimation()
{
    CurrentOffsets.Reset();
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
    LandingTime = std::max(0.0f, LandingTime - LastDelta);
    LandingAlpha = std::sin(LandingTime / 0.3f * 3.14159265f);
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
    const auto Reference = Components(Output.Pose, Bones);
    for (const auto& Pair : Offsets)
    {
        const int Index = Bone(Bones, Pair.first);
        if (Index < 0) continue;
        FVector Degrees = Pair.second;
        if (Pair.first == "LG_LeftUpLeg" || Pair.first == "LG_RightUpLeg") Degrees.X -= LandingBend * LandingAlpha;
        if (Pair.first == "LG_LeftLeg" || Pair.first == "LG_RightLeg") Degrees.X += 2 * LandingBend * LandingAlpha;
        if (Pair.first == "LG_LeftFoot" || Pair.first == "LG_RightFoot") Degrees.X -= LandingBend * LandingAlpha;
        const float Bend = DirectionBend + QuickBoostAlpha * 6.0f;
        if (Pair.first == "LG_LeftUpLeg" || Pair.first == "LG_RightUpLeg") Degrees.X -= Bend;
        if (Pair.first == "LG_LeftLeg" || Pair.first == "LG_RightLeg") Degrees.X += 2 * Bend;
        if (Pair.first == "LG_LeftFoot" || Pair.first == "LG_RightFoot") Degrees.X -= Bend;
        if (Pair.first == "AL_LeftForeArm") Degrees.Z += Bend;
        if (Pair.first == "AR_RightForeArm") Degrees.Z -= Bend;
        if(auto* M=Cast<AMechaCharacter>(TryGetPawnOwner()))if(M->GetMechaCombat()->IsAttacking())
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
    // Body, arms and head are separate branches in this asset. Rotate all around the same hip pivot.
    auto World = Components(Output.Pose,Bones);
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
            Output.Pose[Index] = Bones[Index].ParentIndex >= 0 ? Target.GetRelativeTransform(FTransform(World[Bones[Index].ParentIndex])) : Target;
        }
    }
    World = Components(Output.Pose,Bones);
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
            Output.Pose[Index] = Target.GetRelativeTransform(FTransform(World[Bones[Index].ParentIndex]));
        }
    }
    World = Components(Output.Pose,Bones);
    const FVector RestFoot = (FTransform(Reference[LF]).Location + FTransform(Reference[RF]).Location) * 0.5f;
    const FVector PoseFoot = (FTransform(World[LF]).Location + FTransform(World[RF]).Location) * 0.5f;
    const int Parent = Bones[Root].ParentIndex;
    Output.Pose[Root].Location += Parent >= 0 ? World[Parent].Inverse().TransformVector(RestFoot - PoseFoot) : RestFoot - PoseFoot;
}

bool UMechaAnimInstance::SetDirectionalPose(float Side, float Yaw, float Back)
{
    if (!std::isfinite(Side) || !std::isfinite(Yaw) || !std::isfinite(Back) || Side < 0 || Side > 10 || Yaw < 0 || Yaw > 45 || Back < 0 || Back > 20) return false;
    SideLeanLimit=Side; StanceYawLimit=Yaw; BackBend=Back; return true;
}
