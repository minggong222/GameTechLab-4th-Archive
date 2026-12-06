Texture2D SceneColor : register(t0);
SamplerState LinearClamp : register(s0);

cbuffer BoostBlurConstants : register(b0)
{
    float2 Lateral;
    float Radial;
    float Aspect;
};

struct FSInput
{
    float4 Position : SV_POSITION;
    float2 UV : TEXCOORD0;
};

FSInput mainVS(uint VertexID : SV_VertexID)
{
    FSInput Output;
    Output.UV = float2((VertexID << 1) & 2, VertexID & 2);
    Output.Position = float4(Output.UV * float2(2, -2) + float2(-1, 1), 0, 1);
    return Output;
}

float4 mainPS(FSInput Input) : SV_Target
{
    const float2 Centered = Input.UV * 2.0f - 1.0f;
    const float Edge = smoothstep(0.24f, 0.90f, length(Centered));
    const float4 Center = SceneColor.Sample(LinearClamp, Input.UV);
    if (Edge <= 0.0f)
        return Center;

    // Sample toward the travel direction and toward the center for outward streaks.
    const float2 Offset = (Lateral / float2(Aspect, 1.0f) - Centered * Radial) * Edge;
    float3 Color = Center.rgb * 0.34f;
    Color += SceneColor.Sample(LinearClamp, Input.UV + Offset * 0.25f).rgb * 0.26f;
    Color += SceneColor.Sample(LinearClamp, Input.UV + Offset * 0.50f).rgb * 0.19f;
    Color += SceneColor.Sample(LinearClamp, Input.UV + Offset * 0.75f).rgb * 0.13f;
    Color += SceneColor.Sample(LinearClamp, Input.UV + Offset).rgb * 0.08f;
    return float4(Color, Center.a);
}
