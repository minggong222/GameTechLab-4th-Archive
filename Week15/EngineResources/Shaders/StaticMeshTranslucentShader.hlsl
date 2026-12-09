#pragma pack_matrix(row_major)
#include "VertexFactory.hlsli"
#include "GPUSceneCommon.hlsli"
#include "MaterialUV.hlsli"

cbuffer Viewconstants : register(b0)
{
    matrix VP;
    matrix View;
    matrix Projection;
    float4 ViewTimeParams;
};

cbuffer MaterialParams : register(b1)
{
    float4 BaseColor;
    float2 UVOffset;
    float2 TextureFlags;
    float2 UVTiling;
    float2 WorldUVTileSize;
    float4 Emissive;
    float4 SpecularColorShininess;
    float4 WorldUVParams;
};

cbuffer TranslucentFogConstants : register(b3)
{
    float4x4 FogInverseViewProjection;
    float4 FogCameraPosition;
    float4 FogColor;
    float4 FogDensityHeight;
    float4 FogDistanceViewport;
};

struct PS_INPUT
{
    float4 position : SV_POSITION;
    float3 normal : NORMAL;
    float4 color : COLOR;
    float2 uv : TEXCOORD0;
    float3 worldPosition : TEXCOORD1;
    float3 localPosition : TEXCOORD2;
    float3 localNormal : TEXCOORD3;
    nointerpolation uint primitiveId : TEXCOORD4;
};

Texture2D g_txColor : register(t0);
SamplerState g_Sample : register(s0);
// 머티리얼 그래프 텍스처 샘플러 이름 호환
#define ColorSampler g_Sample

#ifdef MATERIAL_GRAPH
// Crop ranges match the plume quads in Meshes/AC6Boost. The floor glow uses its original material.
float4 SampleSoftPlasmaPlume(Texture2D Atlas, SamplerState AtlasSampler, float2 UV, float4 Center)
{
    const float2 AtlasSize = float2(1774.0f, 887.0f);
    const float2 P = UV * AtlasSize;
    const bool IsOuterPlasma = P.x > 1000.0f && P.x <= 1390.0f;
    float4 Tile = float4(421, 78, 710, 839);
    if (P.x > 1390.0f) Tile = float4(1391, 170, 1735, 541);
    else if (IsOuterPlasma) Tile = float4(1010, 53, 1378, 873);
    else if (P.x > 730.0f) Tile = float4(739, 98, 982, 734);

    const float2 Local = saturate((P - Tile.xy) / (Tile.zw - Tile.xy));
    const float Side = smoothstep(0.0f, 0.20f, min(Local.x, 1.0f - Local.x));
    const float EndBlur = smoothstep(0.32f, 0.74f, Local.y);
    const float Time = ViewTimeParams.x;
    const float EdgeMotion = sin(Local.x * 12.0f + Time * 12.0f) * 0.035f
                           + sin(Local.x * 23.0f - Time * 19.0f) * 0.020f;
    const float TipEnd = (P.x > 1390.0f ? 0.75f : 0.57f) + EdgeMotion;
    const float DetailFade = 1.0f - smoothstep(0.24f, TipEnd, Local.y);
    const float2 BlurRadius = lerp(float2(31.0f, 21.0f), float2(84.0f, 69.0f), EndBlur);
    const float3 Weights = float3(0.27f, 0.46f, 0.27f);
    float4 Energy = float4(Center.rgb * Center.a, Center.a) * (Weights.y * Weights.y);
    [unroll]
    for (int Y = -1; Y <= 1; ++Y)
    {
        [unroll]
        for (int X = -1; X <= 1; ++X)
        {
            if (X == 0 && Y == 0) continue;
            float2 Tap = clamp(P + float2(X, Y) * BlurRadius, Tile.xy + 0.5f, Tile.zw - 0.5f);
            float4 Texel = Atlas.Sample(AtlasSampler, Tap / AtlasSize);
            Energy += float4(Texel.rgb * Texel.a, Texel.a) * (Weights[X + 1] * Weights[Y + 1]);
        }
    }
    Energy *= DetailFade;
    if (IsOuterPlasma)
    {
        // Transition from the atlas contour into a broad, smoothly dying exhaust haze.
        const float Drift = 0.07f * sin(Local.y * 11.0f - Time * 8.0f);
        const float HazeWidth = lerp(0.15f, 0.34f, EndBlur);
        const float Left = (Local.x - 0.42f - Drift) / HazeWidth;
        const float Right = (Local.x - 0.59f + Drift) / HazeWidth;
        const float Cloud = 0.6f * exp(-0.5f * Left * Left) + 0.4f * exp(-0.5f * Right * Right);
        const float Haze = 0.34f * smoothstep(0.22f, 0.47f, Local.y)
                         * (1.0f - smoothstep(0.50f, 1.0f, Local.y)) * Cloud;
        const float2 TintUV = lerp(Tile.xy, Tile.zw, float2(0.5f, 0.36f)) / AtlasSize;
        const float3 HazeColor = Atlas.Sample(AtlasSampler, TintUV).rgb;
        Energy += float4(HazeColor * Haze, Haze);
    }
    return float4(Energy.rgb / max(Energy.a, 0.0001f), Energy.a * Side);
}

#include MATERIAL_GRAPH_INCLUDE
#endif

float FogTransmittance(float3 Position)
{
    if (FogDensityHeight.x <= 0.0f || FogDistanceViewport.x <= 0.0f)
        return 1.0f;

    float3 Ray = Position - FogCameraPosition.xyz;
    float Distance = length(Ray);
    float Start = FogDensityHeight.w;
    if (Distance <= Start ||
        (FogDistanceViewport.y > 0.0f && Distance > FogDistanceViewport.y))
        return 1.0f;

    float Length = Distance - Start;
    float StartHeight = FogCameraPosition.z + Ray.z * (Start / Distance);
    float Falloff = FogDensityHeight.y;
    float A = abs(Falloff * (Position.z - StartHeight));
    float HeightExponent = -Falloff *
        (min(StartHeight, Position.z) - FogDensityHeight.z);
    float G;
    if (A < 0.01f)
        G = 1.0f - A * 0.5f + A * A / 6.0f;
    else
        G = (1.0f - exp(-A)) / A;
    float LogTau = log(FogDensityHeight.x) + log(Length) +
        HeightExponent + log(G);
    if (!isfinite(LogTau))
        return 1.0f;

    float T = LogTau >= 4.382026635f ? 0.0f
            : LogTau <= -80.0f ? 1.0f
            : exp(-exp(LogTau));
    return max(saturate(T), 1.0f - FogDistanceViewport.x);
}

PS_INPUT mainVS(FVertexFactoryInput input, uint InstanceId : SV_InstanceID)
{
	PS_INPUT output;
	const uint PrimId = LoadScenePrimitiveId(InstanceId);
	const FPrimitiveSceneData Prim = LoadScenePrimitive(InstanceId);
	const FVFIntermediates VF = VF_GetIntermediates(input, Prim.LocalToWorld, Prim.LocalToWorld);

    float4 WorldPosition = float4(VF.WorldPosition, 1.0f);
    output.position = mul(mul(WorldPosition, View), Projection);
    output.color = VF.Color;
    output.uv = VF.UV;
    output.normal = VF.WorldNormal;
    output.worldPosition = WorldPosition.xyz;
    output.localPosition = VF.LocalPosition;
    output.localNormal = VF.LocalNormal;
    output.primitiveId = PrimId;
    return output;
}

float4 mainPS(PS_INPUT input) : SV_TARGET
{
#if VF_MESH_PARTICLE || VF_LANDSCAPE_CDLOD
	const FPrimitiveSceneData Prim = LoadScenePrimitive(0u);
#else
	const FPrimitiveSceneData Prim = PrimitiveSceneData[input.primitiveId];
#endif
	float3 ProjectedT, ProjectedB;
    float2 ResolvedUV = ResolveMaterialUV(input.uv, input.worldPosition, input.normal,
        input.localPosition, input.localNormal, Prim.LocalToWorld,
        UVTiling, UVOffset, WorldUVTileSize, WorldUVParams.x > 0.5f, ProjectedT, ProjectedB);

    float4 texColor;
#ifdef MATERIAL_GRAPH
    float3 ToCam = normalize(FogCameraPosition.xyz - input.worldPosition);
    FMaterialGraphOutput GraphOutput = EvaluateMaterialGraph(ResolvedUV, input.worldPosition, ToCam, normalize(input.normal), input.color, ViewTimeParams.x);
#ifdef MATERIAL_GRAPH_HAS_OPACITY_MASK
    clip(GraphOutput.OpacityMask - 0.001f);
#endif
#ifdef MATERIAL_GRAPH_HAS_BASE_COLOR
    texColor = GraphOutput.BaseColor;
#else
    texColor = g_txColor.Sample(g_Sample, ResolvedUV) * BaseColor;
#endif
#ifdef MATERIAL_GRAPH_HAS_EMISSIVE_COLOR
    float3 ActiveEmissive = GraphOutput.EmissiveColor;
#ifdef MATERIAL_GRAPH_HAS_EMISSIVE_FACTOR
    ActiveEmissive *= GraphOutput.EmissiveFactor;
#endif
    texColor.rgb += ActiveEmissive;
#endif
#else
    texColor = g_txColor.Sample(g_Sample, ResolvedUV);
#if VF_MESH_PARTICLE
    texColor *= input.color * BaseColor;
#endif
    texColor.rgb += Emissive.rgb;
#endif

    texColor.a *= FogTransmittance(input.worldPosition);
    return texColor;
}
