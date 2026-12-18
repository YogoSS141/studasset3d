# Use StudAsset3D as a local MCP server

The [StudAsset3D server](../scripts/studasset3d-mcp.py) exposes named tools in Codex. It runs locally over standard input and output. For the Roblox tools, enable **Studio as MCP server** and open the intended place in Edit Mode. For the Blender tools, enable the [StudAsset3D Blender add-on](blender-inspection.md).

## Install in Codex

Install [uv](https://docs.astral.sh/uv/getting-started/installation/) and use Python 3.11 or later. uv can obtain a compatible Python and resolves the server dependencies on its first launch. Point Codex at the installed skill. If you use another installation directory, change the script path.

```powershell
$script = Join-Path $HOME '.agents/skills/studasset3d/scripts/studasset3d-mcp.py'
codex mcp add studasset3d -- uv run --no-project --script "$script"
codex mcp get studasset3d
```

Start a fresh Codex session after registering the server. If the initial dependency setup or a longer Studio playtest reaches Codex's timeout, set `startup_timeout_sec = 60` and `tool_timeout_sec = 120` under `[mcp_servers.studasset3d]` in the Codex configuration. [Codex MCP settings](https://learn.chatgpt.com/docs/extend/mcp?surface=cli#other-configuration-options)

For the three-scenario gate test, use `tool_timeout_sec = 360` in that section so the session can complete all three walks and return to Edit Mode.

## Use the tools

| Tool | What it does |
| --- | --- |
| `check_blender_selection` | [Reads selected Blender meshes](blender-inspection.md) in Object Mode. Reports dimensions, origin, axes, UVs, and texture portability. Optional `glb_budget` runs the [GLB preflight](blender-inspection.md#check-before-glb-export). Optional `paint_uv` enables preflight for a custom-named [paint UV map](blender-inspection.md#check-paint-uvs). |
| `check_blender_studio_import` | [Compares one Blender mesh with its selected Studio import](studio-import-check.md#compare-a-selected-rigid-mesh-over-mcp). Requires the intended `studs_per_unit` and checks geometry and texture channels. |
| `preview_glb_restore` | [Previews restoring a local GLB](studio-import-check.md#preview-restoring-a-local-glb) for the selected single-mesh Model. Requires the absolute `file` path. Reports source match, required data, reference measurements, and import settings. If settings are missing, supply `verifiedSettings` only after manual verification. |
| `verify_glb_restore` | [Checks the result in Studio](studio-import-check.md#verify-the-restored-model-in-studio) for the two selected single-mesh Models. Pass the preview's `model` as `sourceModel` and `importSettings.front` as `expectedFront`, then review color and studs in the viewport. |
| `save_glb_restore_baseline` | [Saves the original measurements](studio-import-check.md#recheck-one-restored-model) for the selected restored Model after both selected Models pass. Uses the same inputs as `verify_glb_restore`. Adds place metadata when requested. |
| `recheck_glb_restore` | [Compares one selected restored Model](studio-import-check.md#recheck-one-restored-model) with its saved size, pivot offset, and world front, and reports the current visual verdict. |
| `record_glb_restore_visual_review` | [Records the viewport verdict](studio-import-check.md#record-the-restored-models-appearance) for the restored Model using the review ID from its recheck. |
| `begin_glb_import` | [Captures the local GLB before import](studio-import-check.md#track-the-source-file-during-import). Provide its absolute path. |
| `record_glb_import` | Binds the confirmed file to the new selected rigid Model, including a multi-mesh kit. Saved places can retain Studio references and reuse the fingerprint in local history. Requires the original `file`, `studioId`, and `importId`. Optional `settings` stores the confirmed scale, pivot option, and intended Studio world front. |
| `focus_import_visual` | [Frames a paired import for visual texture review](studio-import-check.md#review-textures-in-the-studio-viewport). Choose `front`, `upper`, `opposite`, or `underside`. |
| `record_import_visual_review` | Records the paired import's observed `pass`, `fail`, or `pending` verdict in the open Studio session. Requires the latest view's `studioId` and `reviewId` and a reason for failure. |
| `preview_import_rotation` | [Previews an upright import's turn](studio-import-check.md#preview-an-import-orientation-correction) about its current pivot after the paired Blender check. |
| `apply_import_rotation` | Applies the approved turn in one Studio Undo action and reruns the paired comparison. Requires the preview's `studioId` and `previewId`. |
| `preview_seat_import` | Shows the flat support, drop distance, and planned pivot for one selected upright, anchored import. |
| `apply_seat_import` | Rechecks the approved support and clearance, lowers the import, and verifies contact in one Studio Undo action. A successful placement from a numbered folder finding returns a refreshed release summary. Requires the preview's `studioId` and `previewId`. |
| `test_seat_import` | Runs the [placement regression](studio-floor-repair.md#run-the-placement-regression) on temporary copies in Studio Edit Mode. |
| `check_wall_kit` | [Checks the selected Slate wall kit](studio-wall-kit.md#check-a-wall-kit) in Edit Mode. Reports expected seams, authored stud-row alignment, and doorway collision. Shows temporary markers on findings. |
| `save_wall_restore_baseline` | [Saves the original Slate layout measurements](studio-wall-kit.md#verify-a-restore-from-glb) to a new local JSON. For a legacy restore, accepts its independently confirmed GLB fingerprint. |
| `verify_wall_kit_restore` | [Checks a restored Slate layout](studio-wall-kit.md#verify-a-restore-from-glb) against its recorded GLB and the original baseline JSON. Use `recordResult` on request to keep a passing result for release readiness. |
| `test_wall_traversal` | [Walks the selected Slate wall kit](studio-wall-kit.md#test-avatar-traversal-in-play-mode) with a copy of the Studio avatar. Tests open doorways and straight walls in both directions, then repeats the doorway walks with temporary Play Mode obstructions. |
| `focus_wall_visual` | [Frames the selected wall kit](studio-wall-kit.md#record-a-visual-review) for its visual inspection in Edit Mode. |
| `record_wall_visual_review` | [Records the observed wall kit verdict](studio-wall-kit.md#record-a-visual-review) for the focused revision and includes it in release checks. |
| `preview_wall_retests` | [Previews stale Slate wall kit tests](studio-wall-kit.md#retest-changed-wall-kits) in the selected folder and shows kits whose wall checks need attention. |
| `retest_wall_kit` | [Runs one approved wall kit retest](studio-wall-kit.md#retest-changed-wall-kits) from the active Studio preview and refreshes the folder's release summary. |
| `check_selection` | Chooses the [model, flat or graded walkway, or editable clip check](studio-asset-inspection.md#choose-the-check-from-the-studio-selection). A valid clip starts a local playtest and returns to Edit Mode. |
| `check_asset_folder` | [Checks the models in one selected Workspace folder](studio-asset-inspection.md#check-an-asset-folder) in Edit Mode. Returns totals and numbered findings. |
| `focus_folder_finding` | Rechecks a chosen folder finding and frames it in Studio. Set `previewSeat` for a marked mesh floor gap to open its placement preview. Requires `studioId`, `scanId`, `assetIndex`, and `findingIndex` from the current results. |
| `check_release_readiness` | [Summarizes the selected asset folder](studio-asset-inspection.md#check-release-readiness), including paired Blender imports, saved GLB restore measurements and appearance, and graded walkway and Slate wall traversal tests. |
| `preview_walkway_retests` | [Lists stale walkway tests](studio-asset-inspection.md#retest-changed-walkways) in the selected folder and focuses the first runnable walkway in Edit Mode. |
| `retest_walkway` | Runs one approved preview job using `studioId`, `previewId`, and `jobIndex`, then returns an updated release summary. |
| `save_asset_baseline` | [Saves a version baseline](studio-asset-inspection.md#compare-asset-versions) of the selected Studio asset to a new local JSON. |
| `compare_asset_version` | [Checks size, pivot, and attachment changes against a saved baseline](studio-asset-inspection.md#compare-asset-versions) and frames a change in the Studio viewport. |
| `preview_stud_repair` | Shows [proposed stud additions or adjustments](studio-stud-checker.md#preview-and-apply-from-codex) on a selected model. |
| `apply_stud_repair` | Applies the active stud preview on request, rechecks the stud grid, and records one Studio Undo action. Requires `studioId` and `previewId`. |
| `preview_path_module_replacement` | [Previews swapping one installed flat-path module](studio-path-grid.md#preview-a-single-module-replacement). Checks seams, headroom, overlaps, and attachments. |
| `test_path_module_replacement` | [Walks a copy of the spawned avatar across a passing preview](studio-path-grid.md#test-avatar-traversal-before-apply) in both directions without jumping. Requires `studioId` and `previewId`. |
| `test_graded_walkway` | [Walks the selected assembled graded walkway](studio-graded-walkway.md#test-avatar-traversal-in-play-mode) without jumping. Checks a linear route, one T-junction, two linked T-junctions, or [two four-way junctions with two corridors](studio-graded-walkway.md#test-an-alternate-corridor). |
| `test_gate_scenarios` | [Tests both gates open, the primary gate closed, and both gates closed](studio-graded-walkway.md#test-three-gate-scenarios) in one Play session on a selected two-corridor walkway with two prepared gates. |
| `apply_path_module_replacement` | Applies the current passing module preview on request with one Studio Undo action. Requires `studioId` and `previewId`. |
| `preview_asset_package` | Shows [package portability](studio-asset-package.md#check-package-portability), including components stored as links. Use optional `backupGlb` to check a matching local file. |
| `export_asset_package` | Writes the verified package on request. Requires `studioId`, `previewId`, and `output` as an absolute path to a new `.rbxm` file in an existing local directory. |
| `preview_release_export` | [Previews ready .rbxm files](studio-asset-package.md#export-a-release-folder) and lists skipped assets with component dependencies. Optional `backupGlbs` identifies matching local GLBs by model path. |
| `export_release_folder` | Exports the approved folder preview to its original `outputDirectory` using `studioId` and `previewId`. |
| `preview_release_import` | [Verifies local .rbxm packages for the selected destination folder](studio-asset-package.md#import-release-packages-from-codex) and reports conflicts without placing models. |
| `import_release_packages` | Places the verified models from the approved preview in one Undo action. Requires its `studioId` and `previewId`. |

Select the asset in Studio and ask Codex `$studasset3d check my Studio selection`, `$studasset3d preview stud repair`, or `$studasset3d preview a package of the selected asset`. Pass the tool's optional `studio` field as the exact title or ID when more than one Studio session is connected. For package previews, keep the default `allow_hosted = false` until the user reviews the hosted Roblox asset links and asks to keep them. For Blender, select meshes in Object Mode and ask `$studasset3d check the selected Blender meshes`.

Show the preview first, then use its returned `studioId` and `previewId` after the user requests Apply or Export. Keep the same model selected in the same Studio session. A preview can expire or be replaced by a newer one. A blocked or invalid result includes a reason to report before retrying. After a connection error during Apply, check the selected model before retrying. Export verifies a Studio serialization round trip and the bytes received, then publishes the local file without overwriting an existing destination. Reimport the saved file into the intended test place for visual and gameplay checks as applicable.
