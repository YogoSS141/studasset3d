# Assemble and check a modular fence kit

Use this example to reuse a fence's palette, beveled square studs, posts, and 6-stud spacing across an L-shaped layout. The kit includes a straight run, a 90-degree corner, end posts, and a working gate. Use the modular approach for related kit parts and author their fitted collision barriers to suit the asset.

For an XZ path with a configurable gate bay, use the [grid fence assembler](studio-fence-grid.md).

## Assemble in Studio

1. Follow the [modular fence](asset-sets.md#modular-fence-example) and [hinged gate](asset-sets.md#hinged-garden-gate-example) examples until the assembled source models exist in Workspace. Use the closed, installed gate in Edit Mode.
2. Set an empty `originXZ` on the flat Baseplate in the [kit builder](../scripts/build-fence-kit.luau). Run it in the Command Bar. The builder clones the source modules, including their mesh textures and colliders, and places them in `Workspace > Voxel Fence Kit`.
3. Set `straightBays` to `1` to build the short run or `2` for the long run. Use a different `kitName` and clear origin for a second layout. Both variants repeat the same rails and posts at their original size, preserving stud pitch and the positions where pieces meet.

## Check the assembly

1. Select the kit model in Explorer and run the [seam checker](../scripts/check-fence-kit.luau) in the Command Bar. It reads the post and barrier geometry in Edit Mode. A healthy short kit reports six checked seams and a long kit reports eight, with zero issues.
2. Read `STUDASSET3D_FENCE` in Output. A gap is positive clearance between a barrier and its post. An overlap means their bounds extend into each other along the join axis. The checker also reports bad alignment, missing connections, and disabled barriers. Inspect the named module and post. The default tolerances are 0.05 studs and 1 degree.
3. Use front and rear three-quarter views plus a view from underneath to check how the visible pieces meet and how the square studs read. The automated measurements cover the walk barriers. They cannot show seams in the visible mesh or certify the stud finish.
4. In Play Mode, walk toward a straight rail and the corner, check the clear route past an end post, and try crossing the gate before and after opening it. Use the target experience's avatar when testing for release.

For a regression check, move a rail on a temporary clone by 0.25 studs along its length. The checker should report a gap at one named post and an overlap at the other. Remove the clone and repeat the check on the intended kit.
