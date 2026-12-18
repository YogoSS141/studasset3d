# Transfer editable assets between Studio places

Use a native `.rbxm` model file for a studded prop, an animal with editable keyframes, or a modular kit with attachment points. The [asset package module](../scripts/package-studio-asset.luau) copies a model and records a fingerprint for checking the imported version. The source model stays in its original hierarchy.

## Preview and export from Codex

In Roblox Studio Edit Mode, select one complete Model under Workspace and use the [local MCP connection](studio-asset-inspection.md#check-the-selection-from-codex). Ask `$studasset3d Preview a package of the selected asset.` The preview names the model, suggests an `.rbxm` filename, and counts parts, joints, attachments, editable clips, and keyframes. Its [portability report](#check-package-portability) shows which mesh and texture components still depend on asset links.

Use `preview_asset_package` and, after the user asks to save the shown package, `export_asset_package` from the [local MCP server](studio-mcp-server.md). Pass the preview's `studioId`, `previewId`, and the absolute output path. For the [CLI fallback](../scripts/inspect-studio-mcp.py), run these commands from the skill directory. Replace the placeholders with the preview ID and the new file's path in an existing local directory.

```powershell
python scripts/inspect-studio-mcp.py --preview-package
python scripts/inspect-studio-mcp.py --export-package "<preview-id>" --output "C:/My Exports/My Asset.rbxm"
```

- If several Studio windows are connected, pass the same exact `--studio` name or ID for both commands.
- Use `--allow-hosted` on the preview only after reviewing the hosted entries and deciding to keep their Roblox asset links. Those entries still require access in the destination place.
- Export rechecks that the same model, placement, and package contents match the preview. Studio serializes a detached copy and reimports it for verification before the client writes the verified bytes. Choose a new filename if the destination exists.
- Use [Import release packages from Codex](#import-release-packages-from-codex) to test the saved file in a destination place and check playback or modular fit where relevant.

## Export a release folder

1. Select one asset Folder in Studio Edit Mode. Ask `$studasset3d export release-ready assets` and give the intended existing local output directory. For paired Blender imports, the preview reads the [recorded visual results](studio-import-check.md#review-textures-in-the-studio-viewport) and reports failed or pending reviews. For other assets, supply the confirmed `visual_reviewed` model paths. Use `preview_release_export` with `outputDirectory`.
2. Review the final filenames, why each other model was skipped, and the portability report for each model. Models must pass release readiness and the portable package check. The preview picks distinct filenames and adds a numeric suffix when a name is already taken. Keep the folder selected.
3. After the user approves the list, call `export_release_folder` with its `studioId`, `previewId`, and `outputDirectory`. It rechecks release readiness and package contents, verifies every `.rbxm`, then writes the approved files without replacing any existing file. Preview again if the folder, approved models, or destination changed. If another process claims a filename during the final write, report any verified files already written.

Use `--preview-release-export --output-directory DIRECTORY` and repeat `--visual-reviewed MODEL_PATH` for reviewed models in the CLI. To apply, use `--export-release-folder PREVIEW_ID --output-directory DIRECTORY --studio STUDIO_ID`.

## Import release packages from Codex

1. In the destination place, select one Folder under Workspace in Studio Edit Mode. Ask `$studasset3d import release packages` and give the absolute paths to the local StudAsset3D `.rbxm` files. Use `preview_release_import` with the paths in `files` and the intended `studio` if several places are open.
2. Review the verified model names, counts, hosted links, and skipped packages. An existing child with the same name blocks that file. If two packages contain the same model name, the first verified package gets that name. Studio checks the saved package fingerprint before any model enters the destination.
3. After the user approves, call `import_release_packages` with the preview's `studioId` and `previewId`. Studio places the approved editable models at their saved positions and selects them. One Undo removes the batch. Preview again if a file changes, the selection changes, or another item takes a planned name.
4. Check the studs, connection points, and any required gameplay in the destination. Hosted links still need access there.

For the CLI, repeat `--preview-release-import PACKAGE_PATH` for each file. To place the models, use `--import-release-packages PREVIEW_ID --studio STUDIO_ID`.

## Check package portability

- Native Part geometry and color are stored as Studio properties. A built-in Studio resource is available through Studio. For a linked mesh or texture, the package stores the URI and the destination still needs access. The preview lists each assigned component, such as mesh geometry, color, and the normal map used for studs. A missing assignment or place-scoped resource is shown separately.
- If a mesh depends on links or place content, keep its matching local Blender `.glb` export for reimport. To check an existing file, pass its absolute path as `backupGlb` to `preview_asset_package`. For `preview_release_export`, pass `backupGlbs` with the exact Studio model path in `model` and the absolute GLB path in `file`.
- The backup check verifies embedded mesh data and the expected material channels. When the [import file was recorded](studio-import-check.md#track-the-source-file-during-import), `sourceMatch` reports `MATCH` for identical file bytes and `MISMATCH` when the bytes differ, even if both files contain all expected maps. The report shows `NO_RECORD` for earlier imports, `STALE` if the model's recorded mesh or texture references changed, and `UNVERIFIED` when the provided GLB could not be read. A recorded import without a provided file reports `NO_CANDIDATE`. For a saved place, the preview can read local history after reopening on the same computer. Replacing the MeshPart or changing its mesh or texture references requests a recheck. A copied Model gets its own result, even when it has the original name.
- Use the [GLB import checks](studio-import-check.md) for scale, pivot, and appearance after reimport. A file match covers the recorded source bytes. Package portability and visual checks still apply. Studio-specific attachments, settings, and authored clips remain in the Studio asset.

```powershell
python scripts/inspect-studio-mcp.py --preview-package --backup-glb "C:/My Exports/Crate.glb"
python scripts/inspect-studio-mcp.py --preview-release-export --output-directory "C:/My Exports" --release-backup-glb "Workspace.Release.Crate" "C:/My Exports/Crate.glb"
```

[Roblox Content reference](https://create.roblox.com/docs/reference/engine/enums/ContentSourceType) · [Khronos glTF specification](https://registry.khronos.org/glTF/specs/2.0/glTF-2.0.html)

## Prepare and export

1. In Edit Mode, put the module source in a ModuleScript called **AssetPackage** in ServerStorage. Select the complete source Model in Explorer. Include the rig and its KeyframeSequences together, or every kit module and its connection attachments under the same Model.
2. Run the following in the Command Bar. If it reports a problem, inspect the listed object or property before preparing a new copy.

```luau
local packageModule = require(game.ServerStorage.AssetPackage)
local selection = game:GetService("Selection")
local selected = selection:Get()
assert(#selected == 1, "Select one source Model.")
local wrapper, report = packageModule.prepare(selected[1])
if wrapper then
    wrapper.Parent = game.ServerStorage
    selection:Set({wrapper})
    print("Package ready", report.counts.parts, report.counts.clips)
else
    warn(table.concat(report.issues, "\n"))
end
```

3. Right-click the selected package Folder in Explorer, choose **Save to File**, and save an `.rbxm` model file. Save the complete Folder so the fingerprint travels with the model. [Roblox Studio model-file workflow](https://create.roblox.com/docs/education/build-it-play-it-island-of-move/sharing-animations)

## Import and verify

1. In the destination test place, install the same ModuleScript in ServerStorage. In Edit Mode, use **Insert From File** on a staging container such as ServerStorage and select the saved `.rbxm`. Select the imported package Folder.
2. Run the following to verify the imported model and place a clean copy in Workspace. Use a free test location and move the copy into position as needed.

```luau
local packageModule = require(game.ServerStorage.AssetPackage)
local selection = game:GetService("Selection")
local selected = selection:Get()
assert(#selected == 1, "Select one package Folder.")
local asset, report = packageModule.extract(selected[1])
if asset then
    asset.Parent = workspace
    selection:Set({asset})
    print("Verified asset", report.counts.parts, report.counts.joints, report.counts.clips)
else
    warn(table.concat(report.issues, "\n"))
end
```

3. For a prop, check the stud finish from all sides and test collision where applicable. For a rig, open the editable clips and preview at least two cycles on the imported joints. The [animal motion gallery](animal-motion-gallery.md) has the squirrel's expected walk and idle behavior. For a kit, snap two copied modules together at their attachments and test the route in Play Mode.

The check covers supported instance classes, relative positions and pivots, geometry properties, attributes, tags, internal joints, named attachments, `ObjectValue` references, and native `KeyframeSequence` data. The placement of the entire model can change without changing the intended fingerprint. Use trusted files and compare the asset visually after import. The fingerprint checks the recorded data for changes and can be regenerated by anyone who prepares a package.

## Review dependencies

- By default, prepares models built from supported primitives, attachments, joints, and editable keyframes. The module rejects source containers, package links, non-archivable descendants, missing joint endpoints, links to instances outside the model, custom collision groups, and material variants. A scripted rig can use a temporary script-free copy for this transfer. Add the reviewed playback code and account for place services separately.
- For a supplied MeshPart, texture, surface map, or hosted Animation, call `inspect(model, {allowHosted = true})` and check each `report.hosted` entry before using the same option with `prepare`. The file stores the external asset URI. The destination experience still needs access to the mesh, texture, or animation. The module rejects in-memory or opaque Content. [Roblox asset permissions](https://create.roblox.com/docs/projects/assets/privacy)
- Native KeyframeSequences are editable clips. Preview them in Studio and publish only when authorized if the experience needs playable online AnimationIds. Verify access as the destination owner. [Roblox AnimationClipProvider](https://create.roblox.com/docs/reference/engine/classes/AnimationClipProvider)

## Module API

- `inspect(model, options?)` reads the instance tree and returns a report.
- `prepare(model, options?)` returns an unparented package Folder and a report, or `nil` and the findings. The Folder contains the asset clone.
- `verify(wrapper)` checks an imported package and returns its enclosed Model and report on success. It leaves the tree untouched.
- `extract(wrapper)` verifies the package and returns a detached Model with its original authored attributes. The caller chooses where to parent it. The imported package stays available for verification.

A report contains `ok`, `issues`, `hosted`, `counts`, `portability`, and `digest` when available. Code running in a Studio plugin may use the [engine serializer](https://create.roblox.com/docs/reference/engine/classes/SerializationService) to verify native `.rbxm` bytes before parenting the returned instances.
