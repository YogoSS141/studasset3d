# Preview a modular footpath in Studio

Use this workflow in Edit Mode to check a path of straight, corner, and optional end modules against one level support. Change the waypoints or templates and rerun the preview until the route fits.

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

Find the translucent modules under `Workspace.__StudAsset3DPathPreview`. Green bars mark passing seams. Red bars mark failed seams. Red regions mark support problems and overlaps, and red boxes highlight blocking parts. Rerun to replace the preview. Call `previewPathGrid(nil, "clearPreview")` to dismiss it. The preview model uses `Archivable = false`, and its geometry is anchored with collisions, touches, and queries disabled. This helper only creates previews. [Roblox Instance.Archivable](https://create.roblox.com/docs/reference/engine/classes/Instance#Archivable)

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

## Check the preview

1. Run the sample route on a clear, level floor large enough to contain the module footprints. Expect five modules, four green seam markers, and an empty issue list. Inspect the corner orientation and the source template's stud coverage underneath.
2. Put an anchored test block at deck height in a straight module and rerun. Expect an `obstacle` naming the block and a red box. Move it above the module with a clear gap and rerun. The obstacle issue should clear.
3. On temporary template copies, shorten the straight block along local X by 0.5 studs for a `seam_gap`, then lengthen it beyond the original size for `seam_overlap` and `module_overlap`. Restore the dimensions, then change `baseY` to 0.25 studs above the floor top for `ground_gap` or below the floor surface for `ground_penetration`. Move the route past the floor edge for `unsupported`.
4. Clear the preview and remove the temporary test objects when finished.
