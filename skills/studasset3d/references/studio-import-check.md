# Check a Blender import in Roblox Studio

## Compare a selected rigid mesh over MCP

Open Blender with the [updated StudAsset3D add-on](blender-inspection.md) and Roblox Studio with [Studio MCP enabled](studio-mcp-server.md). Select one rigid mesh in Blender **Object Mode** and its matching `MeshPart` in Studio **Edit Mode**. You can also select the Studio `Model` if it contains only that mesh. Its model pivot will be compared to the Blender object origin. Keep the selections in place until the report returns.

Ask Codex `$studasset3d cek hasil impor Blender ke Studio` and specify the intended scale. Use `studs_per_unit=1` for a one-to-one transfer, or enter the scale you intended when exporting. Use `blender` and `studio` to identify the exact file or place when several are connected. The checker reads both selections and creates no import, upload, or asset edits. [Roblox scale and import settings](https://create.roblox.com/docs/art/blender#import-settings)

- **Size and pivot.** Compare width, height, and depth in studs, and the pivot offset from the geometry center. Moving the whole mesh across the scene has no effect. The exact check uses vertex bounds, a Blender mesh upright along +Z with a cardinal front in the horizontal plane, and perpendicular local axes in Studio. Size differences greater than 0.02 stud or 1% of the expected dimension, whichever is larger, are flagged. The pivot threshold is 0.02 stud per axis.
- **Direction.** Declare the Blender object's actual local front with the `StudAsset3DFrontAxis` custom property. In Studio, pass the observed local front as `studio_front` or use the same attribute on the `MeshPart`. Use signed axes such as `+Y` or `-Z`. Studio local up defaults to `+Y` and can be supplied through `studio_up` if the importer baked a different axis into the mesh. The expected transfer maps Blender world `(X, Y, Z)` to Studio world `(X, Z, -Y)`. For example, a Blender mesh facing world `+Y` should end up facing Studio world `-Z` under this convention. Verify the actual local axis from the mesh silhouette. Run the comparison before deliberately rotating the import in the place. The angular tolerance is 2 degrees. An absent front is reported for review.
- **Materials.** Compare identifiable color, normal, roughness, and metalness image channels connected to the active Blender surface with those assigned in Studio. For a smooth asset use `studded=false`. Check flat and vertex colors, UV placement, and actual visible stud coverage in Studio. A channel assignment alone cannot establish that both images look the same. Merged or indirect materials can require review. [Roblox mesh texturing](https://create.roblox.com/docs/parts/meshes)

`PASS` covers the automated measurements. `ISSUE` identifies a measured discrepancy or a Blender source finding. `REVIEW` identifies a check that needs more evidence or visual inspection. For skinned or animated imports, use the rig check below.

The paired check remembers the measured Blender source for this import in the open Studio session. The [folder release summary](studio-asset-inspection.md#check-release-readiness) compares those values with the current Studio mesh. Run the paired check again after changing the Blender source. Select the single-mesh Model when you want to compare the model pivot.

### Verify the paired check

Use an asymmetric rigid mesh with an off-center origin and a packed normal map. Import it into a test place and select its single-mesh model to compare the model pivot. Verify the observed local front and the expected world direction. Once the comparison passes, test a temporary copy with a 25% size increase, 90-degree turn, pivot offset, and cleared normal map. Check that the report identifies each change. Omit the Studio front on an otherwise passing untagged mesh to verify that the report asks for review.

## Check a skinned rig and its clips

Use the automatic check for a Blender armature with named skinned meshes, flat Principled materials exported as vertex colors, and optional looping Actions. For a studded export with a baked base-color atlas, inspect the color and normal maps in Studio. The vertex palette check reads vertex swatches. The checker reads the source and the imported model in separate apps. It works with the standard import orientation used by the Bulldog example (Blender -Y forward and +Z up, armature origin as pivot).

1. Export and import the rig as described in the [Blender guide](blender-route.md). Keep MeshParts separate and preserve all bones. Guide the Importer with a custom rig and **Keep Zero Influence Bones** if the root does not deform the mesh. Keep the imported clips in the Animation Editor's local save folder, `ServerStorage/RBX_ANIMSAVES/<model>`.
2. Run Blender in the background with [the script that builds the check](../scripts/build-studio-check.py). Pass the imported model's unique Workspace name. Each `--clip` maps a Studio clip to a cyclic Blender Action. Add `--armature` for scenes with several rigs. `--studs-per-unit` defaults to 1. Use `--forward=-X`, `--forward=+X`, or `--forward=+Z` if you rotated the whole model in Studio after import.
3. Copy the generated file into Studio's Command Bar and run it in **Edit** mode. Check the Output for the `STUDASSET3D_CHECK EDIT` summary. This measures each named MeshPart relative to the model pivot, checks bone parents and orientation, compares vertex swatches with the Blender materials, and compares each loop's duration and opening and closing poses.
4. For playback, start **Test** (F5), switch the **Client / Server** toggle to **Server**, and run the same code again. Inspect the `STUDASSET3D_CHECK PLAY` summary. The script plays each clip on a temporary copy, checks its duration, waits for a loop event, and confirms that at least one bone moved. The copy is removed after each clip.

For the bundled [Voxel Bulldog](../assets/voxel-bulldog-animations.blend), run this from the repository root or use the full path to the Blender executable if it is outside your PATH.

```sh
blender -b skills/studasset3d/assets/voxel-bulldog-animations.blend --python-exit-code 1 --python skills/studasset3d/scripts/build-studio-check.py -- --model "VoxelBulldog Blender Test" --clip Idle=AN_VoxelBulldog_Idle_loop --clip Walk=AN_VoxelBulldog_Walk_loop --output bulldog-check.luau
```

Use the exact name of the model in your place. Use the locally saved clips named `Idle` and `Walk` for this command. For a rig without clips, omit `--clip` and run the Edit checks only.

The palette check allows one 8-bit value per color channel. If Studio cannot read an edited mesh through its asset API, the palette result is `UNVERIFIED`. Compare the swatches visually and report that limitation. Check paw contact, intersections, and the intended look in the viewport separately. Play mode uses locally registered clip IDs, so live-game asset permissions and replication need their own test.

