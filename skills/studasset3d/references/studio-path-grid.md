# Preview and assemble a modular footpath in Studio

Use this workflow in Edit Mode to check a path of straight, corner, and optional end modules against one level support. Change the waypoints or templates and rerun the preview until the route fits, then assemble the path in Workspace.

## Prepare the modules

Keep the source kit outside the planned footprint or in ReplicatedStorage. Place each template pivot at the grid cell center in X and Z, with its local Y origin at the deck underside. Use an upright rectangular block Part or a Model with one direct block Part named `WalkSurface`. This part defines the deck seam, top height, and support footprint. Additional rectangular Parts in a Model participate in obstacle and module overlap checks. Keep the geometry grid-aligned relative to the template pivot. [Roblox pivot documentation](https://create.roblox.com/docs/reference/engine/classes/PVInstance#PivotTo)

| Template | Connections in local coordinates | Example for a 4-stud cell |
| --- | --- | --- |
| `straight` | Centered openings on −X and +X | Block size 4 × 1 × 2 with its pivot at the bottom center |
| `turn` | Centered openings on +X and +Z | Block size 4 × 1 × 4 with its pivot at the bottom center |
| `endPiece` | One opening on +X into the path | Block size 3 × 1 × 2 with its center shifted 0.5 studs toward +X from the pivot |

Each opening reaches half a cell from the pivot. A square corner deck can be wider than a connecting straight deck if it spans the straight deck's full width. The deck tops must align. For a single Part, use its `PivotOffset` to position the pivot. The 4 × 1 × 2 straight block uses `CFrame.new(0, -0.5, 0)`. The example end block uses `CFrame.new(-0.5, -0.5, 0)`. With no `endPiece`, the endpoints use the straight template. A path with no turns can omit `turn`.

Apply the beveled square studs from the [Studio surface workflow](studio-builder.md#apply-and-check-studs) to all six sides of new outdoor modules, including the underside. The preview preserves native Part surface properties and face textures. Check the finish on the source modules from multiple angles.

## Preview a route

Wrap the [preview helper source](../scripts/preview-path-grid.luau) in a function expression in the Studio Command Bar and bind its return value to `previewPathGrid`. Then call it with the intended instances.

~~~luau
local templates = game:GetService("ReplicatedStorage"):WaitForChild("Path Modules", 2)
assert(templates, "Missing Path Modules")

local spec = {
    originXZ = Vector2.new(0, 0),
    cellSize = 4,
    path = {
        Vector2.new(0, 0),
        Vector2.new(2, 0),
        Vector2.new(2, 2),
    },
    floor = workspace:FindFirstChild("Baseplate"),
    straight = templates:FindFirstChild("Straight"),
    turn = templates:FindFirstChild("Turn"),
    endPiece = templates:FindFirstChild("End"),
}
local preview, issues = previewPathGrid(spec, "preview")
for _, issue in ipairs(issues) do
    warn(issue.code, issue.message)
end
~~~

The waypoints are integer XZ grid cells relative to `originXZ`. Each step places one module, including the first and last cells, and the example expands to five modules with a turn at the third cell. Supply an open route of up to 64 modules. Diagonal runs, zero-length runs, crossings, and retraced cells report an input error. `floor` is an anchored, collidable, level block Part in Workspace. The preview seats the template pivots at the floor top unless you supply `baseY` as a world height.

Find the translucent modules under `Workspace.__StudAsset3DPathPreview`. Green bars mark passing seams. Red bars mark failed seams. Red regions mark support problems and overlaps, and red boxes highlight blocking parts. Rerun to replace the preview. Call `previewPathGrid(nil, "clearPreview")` to dismiss it. You can put the preview under a Workspace Folder or Model with `spec.previewParent`. To clear that preview, pass the same `previewParent` in the spec. The preview model uses `Archivable = false`, and its geometry is anchored with collisions, touches, and queries disabled. [Roblox Instance.Archivable](https://create.roblox.com/docs/reference/engine/classes/Instance#Archivable)

The second return value is an array of issues. Each issue has `code`, `module` (the expanded cell index), `label`, `message`, `frame`, and `size`. Seam issues also include `nextModule` and the measured `distance` in studs. `module_overlap` includes `otherModule`, while `obstacle` includes `blockingPart` and `blockingPath`. Ground gap and penetration include `distance`.

| Code | What the preview checks |
| --- | --- |
| `seam_gap`, `seam_overlap` | Adjacent deck edges fall short of or extend past each other. |
| `seam_offset` | The shared seam fails to span the narrower deck. |
| `seam_height` | The deck surfaces meet at different heights. |
| `module_overlap` | Block volumes from two path modules intersect. One issue is reported per affected pair. |
| `obstacle` | A placed module intersects a Workspace part's bounding box. |
| `unsupported` | The deck footprint extends beyond the designated floor. |
| `ground_gap`, `ground_penetration` | The deck sits above the designated floor or module geometry extends below the floor top, including a route completely below it. |

The checks have a 0.01-stud tolerance. Part boundaries that only touch can form a valid seam. Obstacle checks use bounding boxes, so inspect marked irregular meshes in the viewport. Check Terrain, slopes, multiple floor heights, and avatar clearance separately. [Roblox WorldRoot.GetPartBoundsInBox](https://create.roblox.com/docs/reference/engine/classes/WorldRoot#GetPartBoundsInBox)

## Assemble the route

Call `previewPathGrid(spec, "apply")` with the same spec. Give the output a unique Workspace name in `spec.name` or use the default `StudAsset3DFootpath`. Assembly runs the support, seam, and obstacle checks again against the current scene and templates. If a check fails, the call returns `nil, issues, preview` and the refreshed preview marks the problems in red. If the checks pass, the call returns the assembled `Model` and an empty issue array, then dismisses the preview. An occupied output name reports an error.

The assembled modules preserve the templates' collision settings, transparency, materials, studs, textures, and decorative descendants. Use Archivable templates and descendants, anchor every Part, and set the walk surface to collide. Assembly accepts static templates free of scripts, joints, and constraints. Studio's Undo command removes the assembled path in one step. [Roblox ChangeHistoryService](https://create.roblox.com/docs/reference/engine/classes/ChangeHistoryService)

## Check a placed path from Codex

In Studio Edit Mode, select the assembled path Model, then ask `$studasset3d Check the selected path in Roblox Studio.` This uses the [Studio MCP connection](studio-asset-inspection.md#check-the-selection-from-codex) and reads the live deck positions. Select the entire assembled grid path with its numbered `PathModule` children. Existing grid paths work from their module order and pivots. New assemblies also store their original `PathCell` positions so the checker can tell which direction each seam should face after a module moves.

Run the [MCP client](../scripts/inspect-studio-mcp.py) from the skill folder. Set `--studio` if several places are connected.

```powershell
python scripts/inspect-studio-mcp.py --check-path
python scripts/inspect-studio-mcp.py --check-path --clearance-height 7
```

Green bars mark matching seams. Red bars mark gaps, overlaps, lateral offsets, or height differences. The default overhead check allows 6 studs above each deck and uses the Default collision group. A red `headroom` finding identifies the lowest blocking part for each affected module and reports the approximate space available there. The camera frames the first finding when markers are available. A deck that loses anchoring or collision also gets a finding. Correct the target and run the same check again.

This check covers assembled grid paths with upright, grid-aligned block decks. For ramps or stairs, use the [graded walkway workflow](studio-graded-walkway.md). The overhead query uses part bounding boxes. Check Terrain overhangs and actual avatar movement in Play Mode. [Roblox spatial query documentation](https://create.roblox.com/docs/reference/engine/classes/WorldRoot#GetPartBoundsInBox)

## Preview a single module replacement

1. In Studio Edit Mode, select one installed `PathModule` in a flat grid path and one separate static replacement template. The template uses an anchored, collidable block Part or a Model with an anchored, collidable block named `WalkSurface`. Set its pivot to the corresponding point on the deck.
2. Ask Codex `$studasset3d preview a path module replacement`. Call `preview_path_module_replacement`. The proposed blocks appear at the installed module's pivot. The tool checks neighboring seams and deck height, headroom, collidable overlaps in Workspace, and names, positions, and directions of the installed module's attachments. Existing attachment names must match within 0.01 stud and 1°. Lower headroom and incompatible connections have red markers.
3. Show the findings and the proposed module. When the preview passes and the user asks to apply, call `apply_path_module_replacement` with the returned `studioId` and `previewId`. Keep both items selected. The tool rechecks the slot and installs the previewed copy with the same module index, cell, name, and pivot as one Studio Undo action. A new preview is required if the selection, module, or template changes. Previews expire after five minutes. Known external joints, constraints, or object references to the installed module block the swap until those links are handled.

The CLI uses the same preview and Apply actions.

```powershell
python scripts/inspect-studio-mcp.py --preview-path-module-replacement
python scripts/inspect-studio-mcp.py --studio "<studioId>" --apply-path-module-replacement "<previewId>"
```

## Test avatar traversal before Apply

1. Preview an interior module in an assembled flat grid path with a walkable neighbor on each end. Use uniquely named Workspace objects for the path and the template. Keep the same selection and use the passing preview before it expires.
2. Ask Codex `$studasset3d test avatar traversal`. Call `test_path_module_replacement` with the returned `studioId` and `previewId`. The test rechecks the preview, starts Play Mode, and fits the replacement only in the running copy. It copies the spawned avatar rig and uses its walk speed and collision groups. It drives the rig from the previous module through the replacement to the next module, then back through both seams with jumping disabled.
3. Report both directions and the number of seams crossed. Each arrival must be grounded on the intended deck. The test can report stalls, collisions, and falls. It returns to Edit Mode and places a red marker at each failed direction's stopping point. A passing test leaves the current module in place until the user asks to Apply.

The test follows the centers of three decks. The project's ordinary Play Mode scripts still run, so a door can block the route when it closes during play. Player-specific movement scripts, ramps, stairs, and endpoint modules are outside this test.

```powershell
python scripts/inspect-studio-mcp.py --studio "<studioId>" --test-path-module-replacement "<previewId>"
```

## Add Studio toolbar buttons

Add two ModuleScripts as children of the local plugin Script. Name them `PreviewPathGrid` and `CreatePathGridToolbar` and give them the source of the [path helper](../scripts/preview-path-grid.luau) and [toolbar helper](../scripts/create-path-grid-toolbar.luau). In the plugin Script, define `spec` using the route example above and register the buttons. The toolbar starts its own Undo recording when placing the route. [Roblox Studio plugins](https://create.roblox.com/docs/studio/plugins)

~~~luau
local previewPathGrid = require(script.PreviewPathGrid)
local createPathGridToolbar = require(script.CreatePathGridToolbar)

createPathGridToolbar(plugin, previewPathGrid, function()
    return spec
end)
~~~

Click **Preview Path**, then **Assemble Path**. Assemble uses the last previewed waypoints and rechecks the current scene and templates. Click Preview Path again after editing the route or swapping templates.

## Check preview and assembly

1. Run the sample route on a clear, level floor large enough to contain the module footprints. Expect five modules, four green seam markers, and an empty issue list. Inspect the corner orientation and the source template's stud coverage underneath.
2. Put an anchored test block at deck height in a straight module and rerun. Expect an `obstacle` naming the block and a red box. Move it above the module with a clear gap and rerun. The obstacle issue should clear.
3. On temporary template copies, shorten the straight block along local X by 0.5 studs for a `seam_gap`, then lengthen it beyond the original size for `seam_overlap` and `module_overlap`. Restore the dimensions, then change `baseY` to 0.25 studs above the floor top for `ground_gap` or below the floor surface for `ground_penetration`. Move the route past the floor edge for `unsupported`.
4. Restore the clear route and run Preview Path. Add a blocker after the green preview, then click Assemble Path. Expect a red marker for the new blocker and no placed model. Remove the blocker and click Assemble Path again. Expect one model containing the five modules with their original surfaces and collisions. Undo once to remove the entire model, then redo to restore it. Clear any remaining preview and remove the temporary test objects when finished.
