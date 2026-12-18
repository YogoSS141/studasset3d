# Check a selected Blender asset from Codex

In Blender, select the mesh objects you want to check in **Object Mode**. In a Codex session with the [StudAsset3D MCP server](studio-mcp-server.md), ask `$studasset3d check the selected Blender meshes`. The `check_blender_selection` tool reads the live selection through the optional StudAsset3D Blender add-on. It preserves the scene, selection, and file. Blender and Codex must run under the same local user.

## Install the Blender add-on

Create the add-on ZIP from the skill directory. On Windows, run this in PowerShell.

~~~powershell
$addonFolder = Resolve-Path -LiteralPath 'scripts/blender_addon/studasset3d_blender'
$zipPath = Join-Path ([IO.Path]::GetTempPath()) ("studasset3d-blender-" + [guid]::NewGuid() + ".zip")
Compress-Archive -LiteralPath $addonFolder.Path -DestinationPath $zipPath
$zipPath
~~~

In **Edit → Preferences → Add-ons**, open the top-right menu, choose **Install from Disk**, and select the ZIP. Enable **StudAsset3D Blender Inspector**. Install and enable the add-on again after updating its files. [Blender Add-ons preferences](https://docs.blender.org/manual/en/5.0/editors/preferences/addons.html#installing-legacy-add-ons)

The add-on exchanges inspection requests and reports with the local skill. To disconnect Blender, disable the add-on in Preferences. Open a fresh Codex session with the existing StudAsset3D MCP registration. If several Blender instances are enabled, pass the intended file name or session ID in `blender`. Use one Blender window per instance.

If the MCP tool is unavailable, use the [local CLI](../scripts/inspect-blender-mcp.py) with the enabled add-on.

~~~powershell
python scripts/inspect-blender-mcp.py
python scripts/inspect-blender-mcp.py --blender "Garden Crate.blend"
~~~

## Read the report

- Check size in Blender units, the object's world-space origin and axes, and the scene unit scale against the asset brief. To document an asset's intended front, set the optional object custom property `StudAsset3DFrontAxis` to the known local axis, such as `+Y`. For an untagged mesh, look at the silhouette to confirm the intended front.
- Check the materials and UVs. The report flags problems with the stud normal map and reports unpacked and missing image textures it can verify. Use the [stud texture pass](blender-route.md#apply-and-check-stud-textures) to inspect spacing and visible stud coverage, including the underside of props. Complex or unrecognized materials can require visual review.
- For an intentionally smooth asset, pass `studded=false` on MCP or `--smooth` on the CLI. The inspector still checks texture portability. A packed image travels with the `.blend` file. Verify FBX or GLB embedding separately when exporting.

## Check before GLB export

Select the mesh objects intended for export in Blender Object Mode. Ask `$studasset3d check before GLB export` and include the current project limits when available. This check does not export or modify the scene. Keep the selection and modifier settings consistent between the check and the requested export.

Use `check_blender_selection` with `glb_budget`. Supply any of these positive integer limits:

- `max_triangles_per_mesh` counts triangles on each evaluated mesh in the current Blender view layer, including the effects of active modifiers.
- `max_materials_per_mesh` counts distinct materials assigned to faces on each evaluated mesh. Unused slots and repeated assignments of the same material do not add to the count.
- `max_texture_dimension` limits the width or height of each measurable source image connected to the material's active surface. Read the largest image and its dimensions in the report. Baked or resized images in the final GLB can differ from these source images.

Pass an empty `glb_budget` to measure without limits, or use the CLI. These CLI values are examples. Use your project's limits.

~~~powershell
python scripts/inspect-blender-mcp.py --glb-preflight
python scripts/inspect-blender-mcp.py --glb-preflight --max-triangles-per-mesh 5000 --max-materials-per-mesh 4 --max-texture-dimension 2048
~~~

Read `glbPreflight.status` for the overall preflight result and `objects[].glbBudget` for the individual measurements. **PASS** means the configured limits were met and any applicable paint UV check passed. **ISSUE** identifies a measured defect and takes priority over incomplete checks. **REVIEW** asks for a closer look when the result is incomplete or paint padding is tight. **NO_LIMIT** means the numbers were measured without supplied limits. Check the ordinary inspection result as well for texture packing and stud findings. If the export uses different geometry, materials, or resized textures, verify the final GLB separately.

Workflow reference [YoruSkills game asset modeling](https://github.com/yorusd1/yoruskills/blob/main/skills/game-asset-modeling/SKILL.md).

### Check paint UVs

The preflight automatically inspects unique base-color artwork on a map named `PaintUV`. For a different map name, pass `paint_uv` to `check_blender_selection` or use `--paint-uv "Artwork"` on the CLI. This also enables the preflight. Use this check for unique artwork. The repeating stud normal map is outside its scope.

For each evaluated mesh and direct base-color image, the check reports overlapping face area, collapsed UV triangles, and faces outside the main tile. It flags a gap of less than two source pixels between separate UV islands for review. Adjacent faces joined along an edge in the same UV island can share that edge. Texture packing and filtering in the final GLB can change how much padding you need.

Read `glbPreflight.paintUVStatus` for the appearance layout result. `objects[].paintUV.findings` identifies the image and zero-based evaluated face indices. Modifier-generated topology can change those indices from the editable mesh. Indirect shader links, unreadable images, and layouts beyond the scan limit require manual review. Check reused image space across separate mesh objects in the UV Editor when their paint is meant to be unique across the whole set.

To verify the check, run it on the [painted crate source](../assets/voxel-painted-crate.blend). Expect `PaintUV` to pass. On a temporary copy, move one face's paint coordinates onto another face's paint coordinates. Expect an overlap finding with both faces. Check the original again after removing the copy.

## Verify the checker

Use a temporary mesh with UVs, a declared front axis, and a packed square stud normal map connected through a tangent-space Normal Map node to the active material. Check its size, origin, and orientation against known values. On a temporary copy, unpack the image and leave the normal connected. Expect an unpacked texture finding. Disconnect the normal from the shader and expect a stud normal finding. For an untextured primitive, use the smooth option and confirm the stud requirements are skipped. Verify the selection and material graph before and after each inspection.
