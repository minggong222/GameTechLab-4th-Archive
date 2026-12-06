#pragma once

#include "Math/Matrix.h"
#include "Math/Vector4.h"

constexpr uint32 ObjectSlotBytes = 256;

struct FPerObjectConstants
{
	FMatrix World;
	FMatrix NormalMatrix;
	FVector4 ShadowFlags; // x: bReceiveShadow
};

inline FPerObjectConstants MakePerObjectConstants(const FMatrix& World, bool bReceiveShadow = true)
{
	FPerObjectConstants Result{};
	Result.World = World;
	Result.NormalMatrix = World.Inverse().GetTransposed();
	Result.ShadowFlags.X = bReceiveShadow ? 1.0f : 0.0f;
	return Result;
}

static_assert(sizeof(FPerObjectConstants) == sizeof(FMatrix) * 2 + sizeof(FVector4));
static_assert(sizeof(FPerObjectConstants) <= ObjectSlotBytes);

// UberLit.hlsl의 PerObject(b0)와 MaterialParams(b2)에 대응한다.
struct FForwardObjectConstants
{
	FMatrix World;
	FMatrix View;
	FMatrix Projection;
	FMatrix NormalMatrix;
	FVector4 ShadowFlags; // x: 그림자 수신, y: 디버그 웨이트 본 번호 + 1 (0이면 끔), z: 히트맵 와이어프레임 오버레이 (0: 솔리드, 1: 틴트, 2: 흰색)
};

struct FForwardMaterialConstants
{
	FVector4 BaseColor;
	FVector4 Emissive;
	FVector4 SurfaceParams;
	FVector4 UVTransform;
	FVector4 SpecularColorShininess;
	FVector4 WorldUVParams;
	FVector4 UVScrollAndFlags;
	FVector4 SpecularOverrideFlags; // x: 정반사 색/세기 override, y: 광택 지수 override
};

static_assert(sizeof(FForwardObjectConstants) == 272);
static_assert(sizeof(FForwardMaterialConstants) == 128);
static_assert(offsetof(FForwardMaterialConstants, SpecularColorShininess) == 64);
static_assert(offsetof(FForwardMaterialConstants, SpecularOverrideFlags) == 112);

struct FViewConstants
{
	FMatrix VP;
	FMatrix View;
	FMatrix Projection;
	FVector4 ViewTimeParams;
};
static_assert(sizeof(FViewConstants) == 208);

struct FBossVisibilityConstants
{
	FMatrix World;
	FMatrix NormalMatrix;
	FMatrix ViewProjection;
	FVector4 Tint;
	FVector4 ViewportAndWidth;
};
static_assert(sizeof(FBossVisibilityConstants) == 224);

// Flags x 그림자 수신 여부, y 데칼 수신 여부, z 디버그 웨이트 본 번호 오프셋, w 프록시별 데이터 (랜드스케이프: 섹션 슬롯 번호)
struct FPrimitiveSceneData
{
	FMatrix LocalToWorld;
	FMatrix NormalMatrix;
	FVector4 Flags;
};
static_assert(sizeof(FPrimitiveSceneData) == 144);

inline FPrimitiveSceneData MakePrimitiveSceneData(
	const FMatrix& World,
	bool bReceiveShadow = true,
	bool bReceiveDecal = true,
	float DebugWeightBoneOffset = 0.0f,
	float UserData = 0.0f)
{
	FPrimitiveSceneData Result{};
	Result.LocalToWorld = World;
	Result.NormalMatrix = World.Inverse().GetTransposed();
	Result.Flags.X = bReceiveShadow ? 1.0f : 0.0f;
	Result.Flags.Y = bReceiveDecal ? 1.0f : 0.0f;
	Result.Flags.Z = DebugWeightBoneOffset;
	Result.Flags.W = UserData;
	return Result;
}

struct FDrawBatchConstants
{
	uint32 StartInstance = 0;
	uint32 HeatmapWireMode = 0;
	uint32 Pad[2]{};
};
static_assert(sizeof(FDrawBatchConstants) == 16);

