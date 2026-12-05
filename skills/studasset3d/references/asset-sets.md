# Build a matched asset set

1. Pick one representative asset and finish it first. Check its silhouette, size in context, palette, floor contact, and square-stud finish from above and from a three-quarter angle. Use the brief and any user feedback to settle the style before multiplying the work.
2. Carry the grid, material colors, stud size, and stud spacing into the rest of the set. Adapt the silhouettes and material assignments to each asset. Give each reusable prop a clear name and its own editable mesh or collection. Place its origin where it should snap to the ground.
3. Stage the set side by side on a level surface. Check the silhouette and stud placement of each prop separately, then check scale, palette, and spacing across the group. Keep preview cameras, lights, and floors out of game exports.
4. If Roblox import is requested, keep the prop meshes separate and compare their dimensions, floor contact, pivot, and spacing with the Blender source. Verify the base-color and normal maps and inspect the set from the same front three-quarter angle. Compare the arrangement in camera or model space when the importer changes world axes. For props with gameplay collision requirements, test those interactions in Play Mode.

## Worked example

The [editable voxel garden set](../assets/voxel-garden-props.blend) uses the Harvest Crate as the first finished prop, then applies its finish to a Garden Pot and Short Fence. All three use a 0.25-unit modeling grid and a 0.75-unit pitch where the square studs fit. The crate and fence share cedar, sage, and brass. The pot uses terracotta and leaf greens.

| Prop | Roblox width ? height ? depth |
| --- | --- |
| Harvest Crate | 4.5 ? 2.75 ? 4 studs |
| Garden Pot | 4 ? 5.25 ? 4 studs |
| Short Fence | 6.5 ? 3.5 ? 1.5 studs |

In Place5 Edit Mode, the GLB imported as three separate anchored MeshParts with base-color and normal maps. The model pivot and all three bases aligned with the Baseplate, and center-to-center spacing matched the source. The crate, pot, and fence read left to right from the front, with square studs on the broad upward surfaces.

### Place5 playtest

Test walk-around clearance and barrier behavior separately. In the solo Play Mode test, the avatar circled the crate and fence on a route 2 studs outside their bounds. The pot route missed one waypoint at 2 studs and cleared all four waypoints in both directions at 3 studs. Use the target avatar and intended gameplay spacing to repeat these checks.

The avatar could step over the crate and pot. The fence blocked two initial approaches, then the avatar stepped over it in six repeated approaches from both sides. A solid control wall blocked both approaches. The imported fence needs its own collision setup and a repeat of the walk test if it must reliably block players. A collision ray through the rail gap stayed clear, and the ray through the crate opening reached the interior floor.

### Short Fence grid trial

On a 0.25-stud grid, place straight copies 6.5 studs apart along the fence length. Their feet and caps meet with two posts at each joint. For a 90-degree trial, align the nearest post on each section and space their centers 1.5 studs apart. Their caps meet and the shafts have a 0.5-stud gap. Putting both post centers on the same grid point overlaps the posts. Use a separate corner post and rail sections if the design calls for a clean single-post joint.

## Modular fence example

The [editable Blender kit](../assets/voxel-modular-fence.blend) has a **Fence Modules** scene for the rail, straight post, and corner post, plus a **Fence Corner Example** scene with a straight run and one 90-degree turn. The example uses linked mesh data, so editing the rail in the kit updates its copies in the example.

All three modules use floor-centered pivots, a 0.25-stud modeling grid, and 0.75-stud spacing for square studs on all six sides, including the underside. Post centers are 6 studs apart. Center a 4.5-stud rail halfway between the posts. At a turn, rotate the next rail 90 degrees around its vertical axis and join it to the same corner post.

### Reproduce the corner in Roblox Studio

1. Import the [textured GLB](../assets/voxel-modular-fence.glb) in Edit Mode on a horizontal Baseplate. Keep the meshes separate. For a place-local test, turn off **Upload to Roblox** and turn on **Add to Workspace**.
2. Run the [assembly script](../scripts/assemble-modular-fence.luau) in the Command Bar. Adjust the starting coordinates at the top if the default location is occupied. The script places the example at **Workspace > Voxel Modular Fence** and stores the imported reference meshes in **ServerStorage > Fence Modules**.
3. Duplicate complete module models, including their invisible walk barriers. Offset posts by 6 studs along a grid axis and put the rail between them. The rail barrier covers the opening between its two planks so ordinary walking remains blocked. Use the same checks with the destination experience's avatar.

In Place5, the seven placed modules met at six seams with no geometry overlap. Square studs remained visible on the tops and vertical faces after import. The module UVs also cover the underside. In solo Play Mode, the avatar was blocked from both sides of a straight and a turned rail, and from both sides of the 90-degree joint at two diagonal angles. It also followed the open route around the ends. These tests covered walking.

For short and long runs with a working gate and a read-only seam report, follow the [Studio fence kit walkthrough](studio-fence-kit.md).

## Hinged garden gate example

The [editable gate](../assets/voxel-garden-gate.blend) includes two fence posts to show the fit. Rotate the gate leaf around its local Z axis to check the swing. The posts are spaced 6 studs apart, and the hinge sits 1.25 studs inward from the first post center. The leaf uses the fence palette and has square studs on all six sides.

1. Assemble the modular fence. In Edit Mode, import the [gate leaf GLB](../assets/voxel-garden-gate.glb) at its default scale with **Add to Workspace** and **Set Pivot to Scene Origin** enabled. Turn off **Upload to Roblox** for place-local testing.
2. Run the [gate installer](../scripts/install-garden-gate.luau) in the Command Bar. In the example, it extends **Start Post** by one bay and creates **Workspace > Voxel Garden Gate**.
3. In Play Mode, activate the gate prompt. Check that the leaf swings 90 degrees, the closed barrier blocks a straight walk from both sides, and the open gate lets the same avatar cross. Try to close it while an avatar stands in the swing path. It should stay open until the path clears and the prompt is activated again.

The Place5 solo playtest passed all four walk approaches, a close attempt with an occupied swing path, and another blocked approach after closing. The local import kept the color and stud textures, including the underside. The test covered one avatar and ordinary walking.

## Handheld watering can example

The [editable watering can](../assets/voxel-watering-can.blend) places the object origin inside the brass grip. The handle opening is modeled into the mesh, and the square stud texture covers all six sides, including the underside.

1. In Edit Mode, import the [watering can GLB](../assets/voxel-watering-can.glb) with **Add to Workspace** and **Set Pivot to Scene Origin** enabled. Turn off **Upload to Roblox** for a place-local test.
2. Run the [installer](../scripts/install-watering-can.luau) in the Command Bar. It creates **StarterPack > Voxel Watering Can** and places a display copy beside the garden when the garden is present. The Roblox Tool attaches a small invisible Handle to the right hand and welds the visible mesh to that Handle. A Nozzle attachment marks the front of the spout.
3. In Play Mode, equip the tool, inspect it from the side, and walk straight ahead. Check that the hand still meets the grip, the spout points forward, and the body and spout clear the avatar's legs. Check the same fit again after unequipping and re-equipping.

The Place5 R15 avatar walked 17.5 studs with the can held steady, the spout facing forward, and the body and spout clear of the avatar. The fitted grip shifts the can 0.27 studs outward to clear the right leg. Check fit again on characters with different proportions.

## Tomato growth stages example

The [editable Blender set](../assets/voxel-tomato-stages.blend) has one pot and three static meshes for sprout, flowering, and fruiting. The stems share one soil-centered pivot. The plant and pot have square studs on all six sides, including underneath the leaves and pot.

1. Import the [Roblox Color GLB](../assets/voxel-tomato-stages-roblox-color.glb) in Edit Mode. Enable **Add to Workspace** and **Set Pivot to Scene Origin**. Keep the four meshes under **Tomato Color Meshes**, keep vertex colors enabled, and turn off **Upload to Roblox** for this test.
2. Run the [installer](../scripts/install-tomato-stages.luau) in the Command Bar to create **Workspace > Voxel Tomato Stages**. The color is stored on mesh vertices, and the beveled stud caps are geometry. The [textured GLB](../assets/voxel-tomato-stages.glb) is also available for an import that can load its color and normal maps.
3. Save and reopen a local copy to check that the colors and stud pattern still render. Then stand near the pot in Play Mode and press **E** three times. Check that only one stage is visible, the pot stays still, and the stem uses the same soil point every time.

The reopened Place5 copy retained the colors and stud relief. The solo playtest switched from sprout to flowering to fruiting and back to sprout at a fixed soil pivot.
