#include "EnginePCH.h"
#include "Render/PostProcess/CameraOverlayRenderer.h"
#include "Render/RenderCommand.h"
#include "Render/RenderResourceManager.h"
#include "Render/SceneView.h"

namespace
{
    struct alignas(16) FBoostBlurData
    {
        float Right;
        float Down;
        float Radial;
        float Aspect;
    };
    static_assert(sizeof(FBoostBlurData) == 16);
}

void FCameraOverlayRenderer::Init(FRenderer* InRenderer)
{
    Renderer = InRenderer;
    Shader = FRenderResourceManager::GetShaderProgram("EngineResources/Shaders/CameraOverlay.hlsl");

    PipelineState.Shader = Shader;
    PipelineState.Topology = EPrimitiveTopology::TriangleList;
    PipelineState.RasterizerState = ERasterizerState::SolidNone;
    PipelineState.BlendState = EBlendState::AlphaBlend;          // SrcAlpha / InvSrcAlpha (RenderDevice.cpp)
    PipelineState.DepthStencilState = EDepthStencilState::Disabled;

    ConstantBuffer = RenderCommand::CreateConstantBuffer(sizeof(FCameraOverlayData));
    assert(Shader && Shader->VertexShader && Shader->PixelShader && ConstantBuffer);

    BoostBlurPipeline = PipelineState;
    BoostBlurPipeline.Shader = FRenderResourceManager::FindShaderProgram("EngineResources/Shaders/BoostBlur.hlsl");
    BoostBlurPipeline.BlendState = EBlendState::Opaque;
    BoostBlurConstants = RenderCommand::CreateConstantBuffer(sizeof(FBoostBlurData));
}

bool FCameraOverlayRenderer::PrepareBoostBlurOutput(const FTexture2D* Source)
{
    const auto* BlurShader = BoostBlurPipeline.Shader;
    if (!Source || !BlurShader || !BlurShader->VertexShader || !BlurShader->PixelShader ||
        !BoostBlurConstants || !BoostBlurConstants->GetBuffer())
        return false;

    const uint32 Width = Source->GetWidth();
    const uint32 Height = Source->GetHeight();
    if (BoostBlurOutput && BoostBlurOutput->GetWidth() == Width &&
        BoostBlurOutput->GetHeight() == Height && BoostBlurOutput->GetFormat() == Source->GetFormat())
        return true;

    FTextureDesc Desc{};
    Desc.Width = Width;
    Desc.Height = Height;
    Desc.Format = Source->GetTextureFormat();
    Desc.BindFlags = ETextureBindFlags::RenderTarget | ETextureBindFlags::ShaderResource;
    auto Output = RenderCommand::CreateTexture2D(Desc);
    if (!Output || !Output->GetRawPtr() || !Output->GetRTV() || !Output->GetSRV())
        return false;
    BoostBlurOutput = std::move(Output);
    return true;
}

void FCameraOverlayRenderer::RenderBoostBlur(const FSceneView& View, FTexture2D* Source)
{
    const FQuat Rotation = View.ViewRotation.Quaternion();
    const FBoostBlurData Data{
        View.BoostBlur.Dot(Rotation.GetRightVector()),
        -View.BoostBlur.Dot(Rotation.GetUpVector()),
        std::abs(View.BoostBlur.Dot(Rotation.GetForwardVector())),
        static_cast<float>(Source->GetWidth()) / Source->GetHeight()
    };
    RenderCommand::BindPipelineState(BoostBlurPipeline);
    RenderCommand::BindVertexBuffer(nullptr);
    RenderCommand::BindSamplerState(0, ESamplerState::LinearClamp, EShaderBindFlagBits::Pixel);
    RenderCommand::UpdateBufferData(BoostBlurConstants.get(), &Data, sizeof(Data));
    RenderCommand::BindConstantBuffer(0, BoostBlurConstants.get(), EShaderBindFlagBits::Pixel);
    RenderCommand::BindShaderResource(0, Source, EShaderBindFlagBits::Pixel);
    RenderCommand::Draw(3);
    RenderCommand::BindShaderResource(0, static_cast<FTexture2D*>(nullptr), EShaderBindFlagBits::Pixel);
}

bool FCameraOverlayRenderer::OnRender(const FSceneView& View, uint32 Width, uint32 Height, bool bVignette, bool bOverlay)
{
    if (!Shader || !ConstantBuffer || !Width || !Height) return false;

    FCameraOverlayData Data{};
    Data.FadeColor.V[0] = View.OverlayColor.R;
    Data.FadeColor.V[1] = View.OverlayColor.G;
    Data.FadeColor.V[2] = View.OverlayColor.B;
    Data.FadeColor.V[3] = bOverlay ? FMath::Clamp(View.OverlayColor.A, 0.0f, 1.0f) : 0.0f;
    Data.ViewSize.V[0] = static_cast<float>(Width);
    Data.ViewSize.V[1] = static_cast<float>(Height);
    Data.VignetteIntensity = bVignette ? View.VignetteIntensity : 0.0f;
    Data.VignettePower = 2.0f;
    Data.LetterboxAmount = bOverlay ? FMath::Clamp(View.LetterboxAmount, 0.0f, 1.0f) : 0.0f;
    Data.LetterboxAspect = std::max(View.LetterboxAspect, 0.1f);
    Data.DamageVignetteOpacity = bOverlay ? FMath::Clamp(View.DamageVignetteOpacity, 0.0f, 1.0f) : 0.0f;
    Data.DamageVignetteCoverage = FMath::Clamp(View.DamageVignetteCoverage, 0.0f, 1.0f);

    RenderCommand::BindPipelineState(PipelineState);
    RenderCommand::BindVertexBuffer(nullptr);
    RenderCommand::UpdateBufferData(ConstantBuffer.get(), &Data, sizeof(Data));
    RenderCommand::BindConstantBuffer(0, ConstantBuffer.get(), EShaderBindFlagBits::Pixel);
    RenderCommand::Draw(3);
    return true;
}
