#include "EnginePCH.h"
#include "StaticMeshDetailsPanel.h"
#include "Editor/StaticMeshEditor/StaticMeshEditor.h"
#include "Asset/LOD/StaticMeshLODGenerator.h"
#include "Asset/AssetManager.h"
#include "Render/Mesh.h"
#include "Components/StaticMeshComponent.h"
#include "Editor/Details/PropertyEditor.h"

FStaticMeshDetailsPanel::FStaticMeshDetailsPanel(FStaticMeshEditor& InEditor)
	: FStaticMeshEditorPanel(InEditor, "Details")
{
}

void FStaticMeshDetailsPanel::DrawContent()
{
	UStaticMesh* Mesh = Editor.GetMesh();
	if (!Mesh)
	{
		return;
	}

	if (UStaticMeshComponent* Preview = Editor.GetMeshComponent())
	{
		FPropertyEditor::DrawMeshMaterialSlots(Preview);
		ImGui::TextWrapped("Edit the slots above, then save as mesh defaults.");
		if (ImGui::Button("Save Material Defaults"))
		{
			for (int32 Slot = 0; Slot < Preview->GetNumMaterials(); ++Slot)
				if (UMaterialInterface* Override = Preview->GetOverrideMaterial(Slot))
					Mesh->SetDefaultMaterial(Slot, Override);
			FString Error;
			if (Mesh->SaveMaterialDefaults(Error))
			{
				Preview->ClearOverrideMaterials();
				MaterialStatus = "Material defaults saved.";
			}
			else MaterialStatus = Error;
		}
		ImGui::SameLine();
		if (ImGui::Button("Reload Material Defaults"))
		{
			FString Error;
			if (Mesh->LoadMaterialDefaults(Error))
			{
				Preview->ClearOverrideMaterials();
				MaterialStatus = "Material defaults reloaded.";
			}
			else MaterialStatus = Error;
		}
		if (ImGui::Button("Reset All To Imported Materials"))
		{
			Preview->ClearOverrideMaterials();
			Mesh->ResetDefaultMaterials();
			MaterialStatus = "Imported materials restored. Save Material Defaults to keep this change.";
		}
		if (!MaterialStatus.empty()) ImGui::TextWrapped("%s", MaterialStatus.c_str());
		ImGui::Separator();
	}
	if (ImGui::CollapsingHeader("LOD Settings", ImGuiTreeNodeFlags_DefaultOpen))
	{
		ImGui::Text("LOD Count: %u", Mesh->GetLODCount());
		for (uint32 LOD = 0; LOD < Mesh->GetLODCount(); ++LOD)
		{
			const FStaticMeshData& Data = Mesh->GetLODMeshData(LOD);
			ImGui::Text("LOD%u: %d tris, %d verts", LOD, Data.Indices.Num() / 3, Data.Vertices.Num());
		}

		ImGui::Spacing();
		ImGui::DragFloat3("Screen Thresholds", Mesh->ScreenThresholds.data(), 0.005f, 0.001f, 1.0f, "%.3f");
		if (ImGui::Button("Generate LODs"))
		{
			FLODGenerateRequest Request;
			Request.ScreenThresholds = Mesh->ScreenThresholds;
			const FLODGenerateResult Result = UAssetManager::GenerateStaticMeshLODs(*Mesh, Request);
			if (!Result.bSuccess)
			{
				KRS_LOG(Warning, "GenerateStaticMeshLODs failed: {}", Result.FailureReason);
			}
		}
	}
}
