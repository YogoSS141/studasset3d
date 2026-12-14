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
| `check_blender_selection` | [Reads selected Blender meshes](blender-inspection.md) in Object Mode. Reports dimensions, origin, axes, UVs, and texture portability. |
| `check_blender_studio_import` | [Compares one Blender mesh with its selected Studio import](studio-import-check.md#compare-a-selected-rigid-mesh-over-mcp). Requires the intended `studs_per_unit` and checks geometry and texture channels. |
| `check_selection` | Chooses the [model, flat or graded walkway, or editable clip check](studio-asset-inspection.md#choose-the-check-from-the-studio-selection). A valid clip starts a local playtest and returns to Edit Mode. |
| `check_asset_folder` | [Checks the models in one selected Workspace folder](studio-asset-inspection.md#check-an-asset-folder) in Edit Mode. Returns totals and numbered findings. |
| `focus_folder_finding` | Rechecks a chosen folder finding and frames it in Studio. Requires `studioId`, `scanId`, `assetIndex`, and `findingIndex` from the current results. |
| `check_release_readiness` | [Summarizes the selected asset folder](studio-asset-inspection.md#check-release-readiness), including paired Blender imports, current or locally saved graded walkway tests, and pending visual checks. |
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
| `preview_asset_package` | Shows [the proposed .rbxm package](studio-asset-package.md#preview-and-export-from-codex), including its suggested filename, contents, and any hosted asset links. |
| `export_asset_package` | Writes the verified package on request. Requires `studioId`, `previewId`, and `output` as an absolute path to a new `.rbxm` file in an existing local directory. |
| `preview_release_export` | [Previews ready .rbxm files](studio-asset-package.md#export-a-release-folder) with their destination names and lists skipped assets. |
| `export_release_folder` | Exports the approved folder preview to its original `outputDirectory` using `studioId` and `previewId`. |
| `preview_release_import` | [Verifies local .rbxm packages for the selected destination folder](studio-asset-package.md#import-release-packages-from-codex) and reports conflicts without placing models. |
| `import_release_packages` | Places the verified models from the approved preview in one Undo action. Requires its `studioId` and `previewId`. |

Select the asset in Studio and ask Codex `$studasset3d cek pilihan saya`, `$studasset3d pratinjau perbaikan stud`, or `$studasset3d pratinjau paket aset terpilih`. Pass the tool's optional `studio` field as the exact title or ID when more than one Studio session is connected. For package previews, keep the default `allow_hosted = false` until the user reviews the hosted Roblox asset links and asks to keep them. For Blender, select meshes in Object Mode and ask `$studasset3d cek aset Blender`.

Show the preview first, then use its returned `studioId` and `previewId` after the user requests Apply or Export. Keep the same model selected in the same Studio session. A preview can expire or be replaced by a newer one. A blocked or invalid result includes a reason to report before retrying. After a connection error during Apply, check the selected model before retrying. Export verifies a Studio serialization round trip and the bytes received, then publishes the local file without overwriting an existing destination. Reimport the saved file into the intended test place for visual and gameplay checks as applicable.
