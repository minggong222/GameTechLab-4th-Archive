#include "EnginePCH.h"
#include "ParticleSystemDetailsPanel.h"

#include "Editor/Details/PropertyEditor.h"
#include "Editor/ParticleSystemEditor/DistributionCustomization.h"
#include "Particles/ParticleModule.h"
#include "Particles/Module/ParticleModuleSpawn.h"

FParticleSystemDetailsPanel::FParticleSystemDetailsPanel(FParticleSystemEditor& InEditor)
	: FParticleSystemEditorPanel(InEditor, "Details")
{
	RegisterDistributionCustomizations();
}

void FParticleSystemDetailsPanel::DrawContent()
{
	UObject* Target = Editor.GetSelectedObject();
	if (!Target)
	{
		ImGui::TextDisabled("Select an emitter or module.");
		return;
	}
	UParticleModule* Module = Cast<UParticleModule>(Target);

	const char* Reason = nullptr;
	if (Module && !Editor.IsModuleCompatible(Editor.GetSelectedEmitter(), Module, &Reason))
	{
		ImGui::PushStyleColor(ImGuiCol_Text, IM_COL32(230, 80, 70, 255));
		ImGui::TextWrapped("This module has no effect: %s", Reason);
		ImGui::PopStyleColor();
		ImGui::Separator();
	}

	const uint32 BytesBefore = Module ? Module->RequiredBytes() : 0;
	if (FPropertyEditor::DrawObjectProperties(Target))
	{
		// Burst는 한 번 실행되면 완료 상태가 남으므로 편집 시 프리뷰를 처음부터 재생한다.
		if (Module && (Module->RequiredBytes() != BytesBefore || Cast<UParticleModuleSpawn>(Module)))
		{
			Editor.NotifyStructureChanged();
		}
		else
		{
			Editor.NotifyPropertyEdited();
		}
	}
}
