#pragma once
#include "Render/Renderer.h"
#include "Render/PipelineState.h"

struct FSceneView;

struct alignas(16) FCameraOverlayData
{
	FVector4 FadeColor;
	FVector2 ViewSize;
	float VignetteIntensity;
	float VignettePower;
	float LetterboxAmount;
	float LetterboxAspect;
	float DamageVignetteOpacity;
	float DamageVignetteCoverage;
};
static_assert(sizeof(FCameraOverlayData) == 48);

class FCameraOverlayRenderer
{
public:
	void Init(FRenderer* InRenderer);
	bool OnRender(const FSceneView& View, uint32 Width, uint32 Height, bool bVignette, bool bOverlay);
	bool PrepareBoostBlurOutput(const FTexture2D* Source);
	void RenderBoostBlur(const FSceneView& View, FTexture2D* Source);
	TUniquePtr<FTexture2D>& GetBoostBlurOutput() { return BoostBlurOutput; }
private:
	FRenderer* Renderer = nullptr;
	FShaderProgram* Shader = nullptr;
	FPipelineState PipelineState;
	TUniquePtr<FConstantBuffer> ConstantBuffer;
	FPipelineState BoostBlurPipeline;
	TUniquePtr<FConstantBuffer> BoostBlurConstants;
	TUniquePtr<FTexture2D> BoostBlurOutput;
};

