# Assemble a fence from a grid in Studio

Use the grid assembler when the layout has multiple runs, 90-degree corners, or a gate at a particular bay. It uses the original straight posts, corner posts, and rails at their 6-stud spacing. The installed gate keeps its prompt, hinges, and collision barriers.

## Build a U in Place5

1. In Edit Mode, set up the [modular fence](asset-sets.md#modular-fence-example). For a gate, install the [hinged garden gate](asset-sets.md#hinged-garden-gate-example) and leave it closed. Use a level, anchored Baseplate with space for the route and the leaf swing.
2. Wrap the [grid assembler source](../scripts/assemble-fence-grid.luau) in a function expression in the Command Bar to bind its returned function to buildFenceGrid. Then call the function with this layout. Adjust originXZ and name to suit the place.

~~~luau
local kit = buildFenceGrid({
    name = "Voxel Fence Grid U",
    originXZ = Vector2.new(32, 30),
    path = {
        Vector2.new(0, 0),
        Vector2.new(0, 2),
        Vector2.new(3, 2),
        Vector2.new(3, 0),
    },
    gate = {bay = 4, hinge = "from"},
})
~~~

The path is an ordered list of integer Vector2 waypoints in X and Z. Each grid unit is one 6-stud bay. Longer runs are expanded one bay at a time. The first bay is 1, so bay 4 is the middle of the U's crossbar. Use hinge = "to" to put the hinge at the other end, or omit gate for a continuous fence. The world XZ origin uses the original 0.25-stud modeling grid. Supply an open path of up to 64 bays.

The assembler rejects diagonal or zero-length segments, repeated grid positions (including crossings and backtracking), invalid gate positions, footprints off the Baseplate, and obstructions along the modules or in the leaf's swept bounds. Obstruction messages name the module or swing and the part in the way. Checks use conservative bounding boxes and include BaseParts with CanQuery off. The check covers parts on the flat Baseplate. Inspect Terrain or detailed mesh contours separately. A rejected layout leaves no kit in Workspace. [Roblox spatial queries](https://create.roblox.com/docs/reference/engine/classes/WorldRoot#GetPartBoundsInBox)

## Verify the assembled layout

1. Select the model and run the [read-only seam checker](../scripts/check-fence-kit.luau). The U has seven bays, eight posts, two corner posts, and fourteen seams. Expect zero issues. The checker measures walk barriers and checks the corner and gate orientation.
2. Check the visible joints and square studs from both sides and inspect the finish underneath. The assembler clones the source surface maps. If a source uses a blank or incorrect map, fix the source before assembling again.
3. In Play Mode, walk into a rail and the closed gate. Stand outside the swing, open the gate with its prompt, and walk through. Stop Play to edit the layout or retest an obstruction.

For a regression check, place a small anchored test block on a bay and then in the leaf swing. Both builds should be rejected with the block named. A path that crosses an earlier bay should be rejected at its repeated grid coordinate. Remove the test block and use a temporary copy of the U to verify that a 0.25-stud rail shift reports one gap and one overlap.
