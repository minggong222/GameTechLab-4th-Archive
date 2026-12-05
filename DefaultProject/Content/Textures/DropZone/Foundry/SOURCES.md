# Boss foundry texture sources

The foundry uses 2K color and DirectX normal maps. Runtime assets are organized by type under Content/Meshes/DropZone, Content/Materials/DropZone, and Content/Textures/DropZone. The two playable levels are DropZoneMain and DropZoneBoss.

| Source | Use | License |
| --- | --- | --- |
| [Metal 056 A](https://ambientcg.com/view?id=Metal056A) | Armor and guard rails | CC0 |
| [Metal 037](https://ambientcg.com/view?id=Metal037) | Frames, pipes and pistons | CC0 |
| [Metal Walkway 010](https://ambientcg.com/view?id=MetalWalkway010) | Walkways and catwalks | CC0 |
| [Metal Plate 03](https://polyhaven.com/a/metal_plate_03) | Steps and press bed | CC0 |
| [Lava 004](https://ambientcg.com/view?id=Lava004) | Molten channel and falls | CC0 |

`ArmorAndWarningAtlas.png` and `MachineAndHeatAtlas.png` use the supplied 1536 × 1024 images. Mesh UVs select the required panels and masks. `IndustrialMarkingsAtlas.png` is the 2048 × 2048 label atlas made for this scene. The soot and rust decals reuse the project’s `QuarryRubbleStainAtlas.png`.


The current combat deck uses the existing project WornPlate color and normal textures. Each beveled floor panel has its own UVs.

## Industrial pipe kit

[Modular Industrial Pipes 01](https://polyhaven.com/a/modular_industrial_pipes_01) by Jorge Camacho, CC0. The foundry uses the valve-and-gauge and flange elbow meshes, converted from glTF to OBJ, with their original 2K color and DirectX normal maps.
