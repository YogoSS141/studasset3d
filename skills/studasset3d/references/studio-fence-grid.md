# Assemble a fence from a grid in Studio

Use the grid assembler when the layout has multiple runs, 90-degree corners, or a gate at a particular bay. It uses the original straight posts, corner posts, and rails at their 6-stud spacing. The installed gate keeps its prompt, hinges, and collision barriers.

## Preview and build a U in Place5

1. In Edit Mode, set up the [modular fence](asset-sets.md#modular-fence-example). For a gate, install the [hinged garden gate](asset-sets.md#hinged-garden-gate-example) and leave it closed. Use a level, anchored Baseplate with space for the route and the leaf swing.
2. Wrap the [grid assembler source](../scripts/assemble-fence-grid.luau) in a function expression in the Command Bar to bind its returned function to buildFenceGrid. Then call the function with this layout. Adjust originXZ and name to suit the place.

~~~luau
local spec = {
    name = "Voxel Fence Grid U",
    originXZ = Vector2.new(32, 30),
    path = {
        Vector2.new(0, 0),
        Vector2.new(0, 2),
        Vector2.new(3, 2),
        Vector2.new(3, 0),
    },
    gate = {bay = 4, hinge = "from"},
}
local preview, issues = buildFenceGrid(spec, "preview")
for _, issue in ipairs(issues) do
    warn(issue.message)
end
~~~

The path is an ordered list of integer Vector2 waypoints in X and Z. Each grid unit is one 6-stud bay. Longer runs are expanded one bay at a time. The first bay is 1, so bay 4 is the middle of the U's crossbar. Use hinge = "to" to put the hinge at the other end, or omit gate for a continuous fence. The world XZ origin uses the original 0.25-stud modeling grid. Supply an open path of up to 64 bays.

Look for translucent rails, posts, and the closed gate panel under `Workspace.__StudAsset3DFencePreview`. The amber arrow follows the gate from closed to open. Red footprints mark blocked areas, red boxes mark blocking parts, and the arrow turns red if the swing is blocked. Adjust the layout and rerun preview to replace the displayed model. The preview has no collisions, prompts, or scripts and uses `Archivable = false` to stay out of place saves. [Roblox Instance.Archivable](https://create.roblox.com/docs/reference/engine/classes/Instance#Archivable)

The second return value is an array of issues. Each entry includes `code`, `label`, `message`, `frame`, and `size`. An `obstacle` also provides `blockingPart` and `blockingPath`. A `gate_swing_overlap` provides the preview `blockingModule`. A `beyond_baseplate` marks a footprint past the floor edge. An empty array means the space checks passed. Invalid paths and missing or invalid source modules still raise errors.

After checking the layout, call `local kit = buildFenceGrid(spec)` with the same `spec`. Run the helper and recreate the same layout in the Command Bar if you are issuing a new command. The build rechecks the current Workspace and clears the matching preview on success. A rejected build leaves the preview available for inspection. Call `buildFenceGrid(nil, "clearPreview")` to dismiss it without placing the kit. To build directly, call `buildFenceGrid(spec)`.

The assembler rejects diagonal or zero-length segments, repeated grid positions (including crossings and backtracking), invalid gate positions, footprints off the Baseplate, and obstructions along the modules or in the leaf's swept bounds. Obstruction messages name the module or swing and the part in the way. Checks use conservative bounding boxes and include BaseParts with CanQuery off. The check covers parts on the flat Baseplate. Inspect Terrain or detailed mesh contours separately. A rejected layout leaves no kit in Workspace. [Roblox spatial queries](https://create.roblox.com/docs/reference/engine/classes/WorldRoot#GetPartBoundsInBox)

## Verify the assembled layout

1. Select the model and run the [read-only seam checker](../scripts/check-fence-kit.luau). The U has seven bays, eight posts, two corner posts, and fourteen seams. Expect zero issues. The checker measures walk barriers and checks the corner and gate orientation.
2. Check the visible joints and square studs from both sides and inspect the finish underneath. The assembler clones the source surface maps. If a source uses a blank or incorrect map, fix the source before assembling again.
3. In Play Mode, walk into a rail and the closed gate. Stand outside the swing, open the gate with its prompt, and walk through. Stop Play to edit the layout or retest an obstruction.

For a regression check, place a small anchored test block on a rail bay and rerun preview. Check that the rail footprint and the block turn red and that an `obstacle` issue names the block. Move the block into the leaf swing beyond the closed panel and check that the swing arrow turns red. Call the build with the block in place and check that it rejects the layout while retaining the preview. Remove the block and rebuild with the preview still visible. Check that the final kit replaces the preview and passes the seam check. A path that crosses an earlier bay should still be rejected at its repeated grid coordinate. Use a temporary copy of the U to verify that a 0.25-stud rail shift reports one gap and one overlap.
