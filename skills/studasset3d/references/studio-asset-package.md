# Transfer editable assets between Studio places

Use a native `.rbxm` model file for a studded prop, an animal with editable keyframes, or a modular kit with attachment points. The [asset package module](../scripts/package-studio-asset.luau) copies a model and records a fingerprint for checking the imported version. The source model stays in its original hierarchy.

## Preview and export from Codex

In Roblox Studio Edit Mode, select one complete Model under Workspace and use the [local MCP connection](studio-asset-inspection.md#check-the-selection-from-codex). Ask `$studasset3d Preview a package of the selected asset.` The preview names the model, suggests an `.rbxm` filename, and counts parts, joints, attachments, editable clips, and keyframes. Review any issues and hosted asset references before requesting the export.

Use `preview_asset_package` and, after the user asks to save the shown package, `export_asset_package` from the [local MCP server](studio-mcp-server.md). Pass the preview's `studioId`, `previewId`, and the absolute output path. For the [CLI fallback](../scripts/inspect-studio-mcp.py), run these commands from the skill directory. Replace the placeholders with the preview ID and the new file's path in an existing local directory.

```powershell
python scripts/inspect-studio-mcp.py --preview-package
python scripts/inspect-studio-mcp.py --export-package "<preview-id>" --output "C:/My Exports/My Asset.rbxm"
```

- If several Studio windows are connected, pass the same exact `--studio` name or ID for both commands.
- Use `--allow-hosted` on the preview only after reviewing the hosted entries and deciding to keep their Roblox asset links. Those entries still require access in the destination place.
- Export rechecks that the same model, placement, and package contents match the preview. Studio serializes a detached copy and reimports it for verification before the client writes the verified bytes. Choose a new filename if the destination exists.
- Use **Import and verify** below to test the saved file in a destination place and check playback or modular fit where relevant.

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

A report contains `ok`, `issues`, `hosted`, `counts`, and `digest` when available. Code running in a Studio plugin may use the [engine serializer](https://create.roblox.com/docs/reference/engine/classes/SerializationService) to verify native `.rbxm` bytes before parenting the returned instances.
