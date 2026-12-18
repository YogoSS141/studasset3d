# Check a Blender import in Roblox Studio

## Compare a selected rigid mesh over MCP

Open Blender with the [updated StudAsset3D add-on](blender-inspection.md) and Roblox Studio with [Studio MCP enabled](studio-mcp-server.md). Select one rigid mesh in Blender **Object Mode** and its matching `MeshPart` in Studio **Edit Mode**. You can also select the Studio `Model` if it contains only that mesh. Its model pivot will be compared to the Blender object origin. Keep the selections in place until the report returns.

Ask Codex `$studasset3d check the Blender import in Studio` and specify the intended scale. Use `studs_per_unit=1` for a one-to-one transfer, or enter the scale you intended when exporting. Use `blender` and `studio` to identify the exact file or place when several are connected. The checker reads both selections and creates no import, upload, or asset edits. [Roblox scale and import settings](https://create.roblox.com/docs/art/blender#import-settings)

- **Size and pivot.** Compare width, height, and depth in studs, and the pivot offset from the geometry center. Moving the whole mesh across the scene has no effect. The exact check uses vertex bounds, a Blender mesh upright along +Z with a cardinal front in the horizontal plane, and perpendicular local axes in Studio. Size differences greater than 0.02 stud or 1% of the expected dimension, whichever is larger, are flagged. The pivot threshold is 0.02 stud per axis.
- **Direction.** Declare the Blender object's actual local front with the `StudAsset3DFrontAxis` custom property. In Studio, pass the observed local front as `studio_front` or use the same attribute on the `MeshPart`. Use signed axes such as `+Y` or `-Z`. Studio local up defaults to `+Y` and can be supplied through `studio_up` if the importer baked a different axis into the mesh. The expected transfer maps Blender world `(X, Y, Z)` to Studio world `(X, Z, -Y)`. For example, a Blender mesh facing world `+Y` should end up facing Studio world `-Z` under this convention. Verify the actual local axis from the mesh silhouette. Run the comparison before deliberately rotating the import in the place. The angular tolerance is 2 degrees. An absent front is reported for review.
- **Materials.** Compare identifiable color, normal, roughness, and metalness image channels connected to the active Blender surface with those assigned in Studio. For a smooth asset use `studded=false`. Check flat and vertex colors, UV placement, and actual visible stud coverage in Studio. A channel assignment alone cannot establish that both images look the same. Merged or indirect materials can require review. [Roblox mesh texturing](https://create.roblox.com/docs/parts/meshes)

`PASS` covers the automated measurements. `ISSUE` identifies a measured discrepancy or a Blender source finding. `REVIEW` identifies a check that needs more evidence or visual inspection. For skinned or animated imports, use the rig check below.

The paired check remembers the measured Blender source for this import in the open Studio session. The [folder release summary](studio-asset-inspection.md#check-release-readiness) compares those values with the current Studio mesh. Run the paired check again after changing the Blender source. Select the single-mesh Model when you want to compare the model pivot.

## Track the source file during import

Use this when the backup needs to match the exact local file chosen in Studio. Start with the intended place open in Edit Mode.

1. Before opening Studio's Importer, call `begin_glb_import` with the absolute GLB path in `file`. Keep its `studioId` and `importId`. The capture records the file's SHA-256 digest for ten minutes.
2. Open that exact file in Studio's Importer. Check the path and keep **Upload to Roblox** off for a local import. Select the newly imported rigid Model in Workspace. For a multi-module kit, select the parent Model containing all the imported MeshParts before recording.
3. Once the file and selected import are confirmed, call `record_glb_import` with the same `file`, `studioId`, and `importId`. Include `settings` with the confirmed scale in studs per Blender unit (`studsPerUnit`), the **Set Pivot to Scene Origin** option (`pivot`: `scene_origin` on, `importer_default` off), and the intended Studio world `front` (`+X`, `-X`, `+Z`, or `-Z`). Record the desired front after any planned orientation correction. The tool rechecks the file and binds the record to the new import. Omit `settings` if any of the three values is unknown. The same capture can only be recorded once.

The Importer leaves confirmation of the local path to you. Record the file actually selected in its dialog. When Studio cannot verify the imported content references, the tool leaves the source unrecorded. Run the usual visual review after recording.

For a saved local place or a published Roblox place, the record writes the file fingerprint, the recorded mesh and texture revision, and any confirmed import settings to local history on this computer. It adds references to the imported Model and each MeshPart under `ServerStorage.StudAsset3DGlbImportHistory`. Save the place through your usual workflow to retain those references when reopening. The tool reports session-only storage if it cannot identify the place, write the local history, or link the model. A model copied on its own or into another place has no history. A changed mesh or texture reference makes the saved source stale. Anonymous, unsaved places keep the record for the open Studio session. [Roblox ObjectValue references](https://create.roblox.com/docs/reference/engine/classes/ObjectValue)

Replace the Studio placeholder with the exact title or ID of the open place.

```powershell
python scripts/inspect-studio-mcp.py --begin-glb-import "C:/My Exports/Crate.glb" --studio "<Studio place title or ID>"
python scripts/inspect-studio-mcp.py --record-glb-import IMPORT_ID "C:/My Exports/Crate.glb" --studio STUDIO_ID --import-scale=1 --import-pivot=scene_origin --import-front=+Z
```

## Preview restoring a local GLB

Select the original single-mesh Model in the intended place in Edit Mode. Ask `$studasset3d restore from GLB` and give the absolute path to the local file. The `preview_glb_restore` tool reads the selected Model and compares the GLB fingerprint with its current [import record](#track-the-source-file-during-import). It reports the original mesh size along its local axes and the pivot offset from its center in those same axes.

- **Ready (`RESTORE_PREVIEW`).** The file matches the recorded import, contains the required embedded mesh and textures, and has recorded or manually verified settings. Show the candidate path, scale, pivot option, intended front, and reference measurements. The preview leaves the selection and scene intact.
- **Settings not recorded (`MANUAL_SETTINGS_REQUIRED`).** The file matches, but the import record has no settings. Verify all three values from the source or an earlier confirmed import. Then rerun with `verifiedSettings` (or the three CLI options above). The review applies to this preview and does not change the original history. Repeat the verified settings if previewing again before opening the Importer.
- **Blocked.** Report the file mismatch (`MISMATCH`), missing record (`NO_RECORD`), changed original (`STALE`), or candidate validation findings. Stop before opening the Importer.

After approval, rerun the preview for the same Model and file immediately before opening the Importer. Proceed only if the preview still passes for that Model and file. Open that exact local file, keep **Upload to Roblox** off, and use the previewed scale and pivot settings. Give the restored Model a distinct name and place it beside the original. Keep the original as the comparison and run the [Studio restore check](#verify-the-restored-model-in-studio). Studio-side edits such as attachments, scripts, and placement are outside the GLB recovery.

For a regression test, use a recorded [complete painted crate](../assets/voxel-painted-crate.glb). The [flipped-UV GLB](../assets/voxel-painted-crate-flipped-uv.glb) must be blocked by a fingerprint mismatch even though both maps are embedded. Import the matching file as a new Model and check its 6 ? 4 ? 4 stud size, pivot 2 studs below the mesh center, upright arrow, and studs on six sides.

```powershell
python scripts/inspect-studio-mcp.py --preview-glb-restore "C:/My Exports/Crate.glb" --studio "exact Studio title or ID"
```

## Verify the restored model in Studio

In Studio Edit Mode, select the original and restored single-mesh Models together. Ask `$studasset3d verify the GLB restore`. Pass the exact original Model path from the preview as `sourceModel` and the preview's `importSettings.front` as `expectedFront` to `verify_glb_restore`. Either selection order works. The check reads the two live models and leaves their placement and selection intact.

Identify the observed local front of each mesh as `sourceLocalFront` and `restoredLocalFront`, or use a verified `StudAsset3DFrontAxis` attribute on each MeshPart. The meshes should use local +Y as up. The local front is the side of the mesh that shows the front artwork or silhouette. The preview's world front is the direction that side should face after placement. If a local front is unknown, verify it in Studio to complete the comparison.

- **Size and pivot.** The check compares width, height, and depth along corresponding mesh axes, with size tolerance of 0.02 stud or 1%, whichever is larger. It compares the Model pivot offset from the mesh center with a tolerance of 0.02 stud per axis. Placing the restored model beside the original has no effect.
- **Front.** The check compares the restored mesh's world front to the intended direction from the preview, with a tolerance of 2 degrees.
- **Appearance.** Check that the paint motif and visible studs match in the Studio viewport. A measured `PASS` covers size, pivot, and front. `ISSUE` lists measured discrepancies by check. `REVIEW` calls for missing axis evidence.

```powershell
python scripts/inspect-studio-mcp.py --verify-glb-restore "Workspace.Crate Original" --restore-front=+Z --source-local-front=-Z --restored-local-front=-Z --studio "exact Studio title or ID"
```

## Recheck one restored model

With both Models still selected, ask `$studasset3d save the GLB restore baseline`. Call `save_glb_restore_baseline` with the same source path, intended world front, and observed local fronts used for the pair check. The tool runs the comparison again and saves the original size, pivot offset, and intended front only when all three checks pass. The saved measurements link to the restored Model and its MeshPart through metadata in ServerStorage. Save the place through your usual workflow to keep that metadata across sessions.

Select only the restored Model and ask `$studasset3d recheck the GLB restore` to use `recheck_glb_restore`. It compares the current size, pivot offset, and front with the saved measurements, even if the original Model has been removed from the place. Moving the restored Model across the scene leaves these measurements unchanged. A copy of the restored Model has no saved measurements of its own. If the geometry reference changes, confirm its mesh front and request a fresh save with the two Models selected. The report includes a separate `visualReview` for paint and studs.

```powershell
python scripts/inspect-studio-mcp.py --save-glb-restore-baseline "Workspace.Crate Original" --restore-front=+Z --source-local-front=-Z --restored-local-front=-Z --studio "exact Studio title or ID"
python scripts/inspect-studio-mcp.py --recheck-glb-restore --studio "exact Studio title or ID"
```

### Record the restored model's appearance

Run `recheck_glb_restore` on the restored Model and keep that Model selected. Inspect the paint and studs from both three-quarter angles and check the underside for props and plants. Ask `$studasset3d record the GLB restore visual review` to call `record_glb_restore_visual_review` with the `studioId` and `reviewId` from the recheck. Use `pass` after the required views pass, `fail` with the observed defect, or `pending` with any remaining check. If the model or its appearance changes during the review, run the recheck again before recording.

The verdict is stored with the restored Model's baseline. Save the place through your usual workflow to keep it across sessions. A baseline without a verdict starts at `PENDING`. A different texture or a revision Studio cannot verify requires a visual review. The size, pivot, and front findings remain independent of the visual verdict.

```powershell
python scripts/inspect-studio-mcp.py --record-glb-restore-visual REVIEW_ID pass --studio STUDIO_ID
```

## Review textures in the Studio viewport

Run the [paired import check](#compare-a-selected-rigid-mesh-over-mcp) and verify the actual local front. Keep that import selected in Studio Edit Mode. Ask `$studasset3d review the GLB textures in Studio` to use `focus_import_visual` in the current viewport:

- **Front** (`front`). Compare the visible paint placement, legibility, and direction with the Blender source or its approved reference.
- **Upper three-quarter** (`upper`) and **opposite three-quarter** (`opposite`). Check the front, back, both sides, and top for the expected surface finish.
- **Underside** (`underside`). Check the bottom of inanimate props and plants, with the surface unobstructed.

The tool positions the camera using the observed mesh front, including when the entire import is rotated. It returns the paired measurements and leaves the visual verdict open. Mark an obstructed or inaccessible view as pending and report paint or stud discrepancies even when every texture channel is assigned.

To include the result in [release readiness](studio-asset-inspection.md#check-release-readiness), keep the single-mesh Model selected and ask `$studasset3d record the GLB import visual review`. Call `record_import_visual_review` with the latest view's `studioId` and `reviewId`. Choose `pass` after all required views pass, `fail` with the observed defect, or `pending` with what remains to check. The result is stored in the open Studio session. Changes to the model's geometry or texture references, a new Blender pairing, or reopening Studio require a new review. When Studio cannot verify a revision, report the visual findings and leave the release review pending.

After the pair is established, the same camera action is available through the local Studio client:

```powershell
python scripts/inspect-studio-mcp.py --focus-import-visual front --studio "exact Studio title or ID"
python scripts/inspect-studio-mcp.py --record-import-visual-review REVIEW_ID fail --visual-review-reason "The arrow points down." --studio STUDIO_ID
```

## Preview an import orientation correction

Run the paired import check with the mesh's visible local front. Keep the same `MeshPart` or single-mesh Model selected in Edit Mode. Confirm that the Blender-derived world front is the intended placement direction.

1. Ask `$studasset3d preview a GLB import orientation correction` to run `preview_import_rotation`. It reports the measured and expected world directions, the pivot position, and the signed turn around world Y. The preview leaves the import's pose intact. An already aligned import needs no turn. Tilted imports and meshes joined to other parts require manual review.
2. After the user requests Apply, run `apply_import_rotation` with the exact `studioId` and `previewId`. A changed selection, pairing, or pose requires a fresh preview. The tool rotates about the same pivot position and verifies the updated directions, mesh size, and pivot offset. Studio records one Undo action.
3. Report the returned paired comparison and inspect the visible front in Studio. Material findings can still require work after the direction passes. After a connection error during Apply, check the current direction before retrying.

From the skill folder, you can run the same actions without the StudAsset3D MCP wrapper after the paired check has registered the import in that open Studio session:

```powershell
python scripts/inspect-studio-mcp.py --preview-import-rotation --studio "exact Studio title or ID"
python scripts/inspect-studio-mcp.py --apply-import-rotation PREVIEW_ID --studio STUDIO_ID
```

## Verify the paired check

Use an asymmetric rigid mesh with an off-center origin and a packed normal map. Import it into a test place and select its single-mesh model to compare the model pivot. Verify the observed local front and the expected world direction. Once the comparison passes, test a temporary copy with a 25% size increase, 90-degree turn, pivot offset, and cleared normal map. Check that the report identifies each change. Omit the Studio front on an otherwise passing untagged mesh to verify that the report asks for review.

### Verify a painted voxel crate round trip

Use the [editable Blender source](../assets/voxel-painted-crate.blend) as the source for both comparisons. The source has separate color and stud UV maps. The prepared GLBs use one shared export UV, with the stud image remapped into the color layout and the tangent directions preserved.

1. In the intended open test place, import the [complete GLB](../assets/voxel-painted-crate.glb) and the [GLB without the normal map](../assets/voxel-painted-crate-no-normal.glb) through Studio's Importer. Use distinct model names, keep **Upload to Roblox** off, and use identical scale and pivot settings. For this fixture, use 1 stud per Blender unit and enable **Set Pivot to Scene Origin**. The model's pivot should sit 2 studs below the mesh center. Compare each top-level single-mesh Model separately. [Studio Importer settings](https://create.roblox.com/docs/studio/importer)
2. In Blender Object Mode, keep the original painted crate selected for both runs. In Studio Edit Mode, select the complete import and run the [paired check](#compare-a-selected-rigid-mesh-over-mcp) at scale 1. Confirm the actual Studio local front from the arrow. Expect width 6, height 4, depth 4, a pivot 2 studs below the center, and assigned color and normal maps. The check expects world +Z for the front and +Y for up. In the Studio test run with the Studio Default preset, the arrow faced world -Z on both imports, so the check correctly reported a 180-degree `FRONT_MISMATCH`. Record the direction before aligning either model.
3. Repeat with the comparison import while keeping the same Blender source and the studded option enabled. Expect the same size, pivot, and observed orientation. The color channel should still be present and `MATERIAL_MAP_MISSING` should list only `normal`. If both imports face world -Z, use the [orientation correction](#preview-an-import-orientation-correction) on each. Check that both previews show a 180-degree turn and preserve the pose until applied. After alignment, the complete import should pass and the comparison should report only the missing normal map. Undo each correction once and confirm its original direction and pivot position.
4. In the open Studio viewport, look at the arrow on the front and check that it points up on both models. Use opposing three-quarter views, one of them from below, to check all six studded sides of the complete import. The comparison import should show the same paint on smooth surfaces. Record the map assignments and the visible results separately. If only the package or measurement check ran, leave the importer and viewport results pending.
5. Import the [GLB with the mirrored front UV](../assets/voxel-painted-crate-flipped-uv.glb) as a third QA variant with the same settings and the same Blender source. Its embedded color and normal images match the complete GLB. The front face samples those images with its vertical UV direction reversed. After aligning the import as needed, expect the paired measurements to pass. Use `front` to verify that the blue arrow points down, and use `underside` to confirm that the stud detail still renders. The downward arrow is a visual failure.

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

