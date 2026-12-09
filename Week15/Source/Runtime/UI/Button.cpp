
#include "EnginePCH.h"
#include "UI/Button.h"
#include <algorithm>

void UButton::OnPointerDrag(float X)
{
	if (OnDragFraction && CachedRect.W > 0.0f)
		OnDragFraction(std::clamp((X - CachedRect.X) / CachedRect.W, 0.0f, 1.0f));
}

void UButton::Paint(FUIDrawList& DrawList, float ParentOpacity) const
{
	if (!IsVisible()) return;
	FLinearColor Color = bPressed ? PressedColor : (bHovered ? HoveredColor : NormalColor);
	Color.A *= ParentOpacity * RenderOpacity;
	DrawList.AddRect(CachedRect, Color);
	Super::Paint(DrawList, ParentOpacity);   // 라벨
}
