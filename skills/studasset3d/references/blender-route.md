# Blender mesh route

Use when the user selects Blender. Deliver an editable .blend and export FBX only when requested. Confirm available tools before starting. A base mesh generated from a reference is optional. If the tool needs a single image, use one clear full-subject view and retain the remaining views to check proportions. Identify which tool made the geometry and what was changed afterward.

1. Create an isolated collection per asset. Build or clean up the silhouette, keeping flat shading or hard edges where they define the voxel style. Use named objects for material regions or rigid pieces the user will edit independently. For an armature, retain the objects and hierarchy required by the project rig.
2. Set target dimensions and inspect scale, front, floor contact, and pivot. Inspect face normals, visible seams, and triangulated counts. Keep geometry within the target's measured performance budget and [Roblox's current mesh specifications](https://create.roblox.com/docs/art/modeling/specifications).
3. Apply the [stud texture pass](#apply-and-check-stud-textures) before delivery, unless the user requests a smooth finish. Keep the editable material colors and pack the texture images.
4. If FBX is requested, export only the target objects. If Studio import is also requested, check the import settings and result. In the [Studio Importer](https://create.roblox.com/docs/studio/importer), keep `Merge Meshes` off when the asset needs separate pieces. Verify where the importer will write or upload data before confirming. Read back actual dimensions and front direction. Inspect colors, splits, and alignment, and test rig motion if required. For animated rigs, also follow the [animated Studio import check](studio-animated-import.md). For skinned meshes with a flat vertex-color palette, run the [automatic Studio import check](studio-import-check.md).

For a read-only report on selected Blender meshes, use the [Blender MCP inspection](blender-inspection.md). Check the measured geometry and image packing before reviewing the stud finish visually.

After importing one rigid mesh, use the [paired Blender and Studio check](studio-import-check.md#compare-a-selected-rigid-mesh-over-mcp) to measure scale, direction, and pivot and check which texture channels arrived.

## Apply and check stud textures

Match the beveled square cap on the native Plastic Parts in Place5's PetAnimals collection. The [square normal atlas](../assets/stud-normal-atlas.png) has a flat swatch in its left half and one beveled square stud in its right half. The [round stud reference](../assets/stud-reference.png) remains available when a brief calls for round studs. In Blender, load it as Non-Color, connect it through a tangent-space Normal Map node to Principled BSDF Normal, and pack the image into the blend file.

1. For props, environment pieces, and plants, project UVs onto the stud tile on all six sides, including the underside. Use each face plane to keep the squares aligned and the pitch even. Let rows continue across material boundaries when the geometry is coplanar. For living creatures and characters, project the stud tile on broad upward surfaces and keep fine facial features smooth. Where a small surface cannot support a complete stud, use the flat swatch with nondegenerate UVs.
2. Check from above and from a three-quarter angle in Material Preview or a render. For inanimate assets, inspect all side directions and the underside, moving the floor out of the preview when needed. For rigs, check a pose from each clip so the texture follows the mesh without visible splits.
3. For a textured Roblox import, embed a baked base-color atlas with the source palette and the OpenGL normal atlas in the GLB. Give each palette strip enough padding to prevent color bleed. Verify the stud pattern and palette after import. Studio's importer can favor the base-color texture over vertex colors on the same primitive, so include the color regions in the base-color image. In [SurfaceAppearance](https://create.roblox.com/docs/art/modeling/surface-appearance), the normal map adds the apparent relief without changing the mesh or its collision.

Workflow reference: [UIverse's Roblox Blender skill](https://github.com/VynoxGames/claude-roblox-blender-skill-uiverse), especially comparing multiple views before export and keeping separately editable mesh objects.
