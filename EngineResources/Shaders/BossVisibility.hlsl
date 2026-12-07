#pragma pack_matrix(row_major)
#include "VertexFactory.hlsli"

cbuffer BossVisibility : register(b0)
{
    matrix World;
    matrix NormalMatrix;
    matrix ViewProjection;
    float4 Tint;
    float4 ViewportAndWidth;
};

struct PSInput
{
    float4 Position : SV_POSITION;
    float3 Normal : NORMAL;
};

PSInput mainVS(FVertexFactoryInput Input)
{
    const FVFIntermediates VF = VF_GetIntermediates(Input, World, NormalMatrix);
    PSInput Output;
    Output.Position = mul(float4(VF.WorldPosition, 1), ViewProjection);
    Output.Normal = VF.WorldNormal;
    const float Expand = ViewportAndWidth.z;
    if (Expand > 0 && Output.Position.w > 1e-6f)
    {
        const float4 Direction = mul(float4(VF.WorldNormal, 0), ViewProjection);
        const float2 Viewport = max(ViewportAndWidth.xy, 1.0f);
        const float2 Pixels = (Direction.xy * Output.Position.w - Output.Position.xy * Direction.w) * Viewport;
        const float2 Unit = Pixels * rsqrt(max(dot(Pixels, Pixels), 1e-12f));
        Output.Position.xy += Unit * (2.0f * Expand / Viewport) * Output.Position.w;
    }
    return Output;
}

float4 mainPS(PSInput Input) : SV_Target
{
    if (ViewportAndWidth.z > 0) return Tint;
    const float FaceLight = abs(dot(normalize(Input.Normal), normalize(float3(-0.4f, -0.3f, 0.8f))));
    return float4(Tint.rgb * (0.52f + 0.48f * FaceLight), Tint.a);
}
