# Verify an animated Blender import in Roblox Studio

## Check the asset and its motion

1. Import into the already open place with the intended rig and scale. Keep the MeshParts separate if they need separate pivots or materials. For a local test, clear **Upload to Roblox** and keep **Add to Workspace** enabled. [Roblox Studio Importer](https://create.roblox.com/docs/studio/importer)
2. In Edit Mode, compare mesh dimensions, orientation, colors, and bone hierarchy against the source. Measure floor contact from the visible geometry. An invisible rig root can extend beyond the mesh bounding box. For a studded asset, inspect the front, back, sides, top, and underside. Hide the floor temporarily in the player view if it blocks the underside, then restore it after the check.
3. Play the imported clip in Studio. Match its duration and period to the Blender Action and check the opening and closing poses. Inspect each moving joint at rest and at both extremes, and watch through the loop boundary from the player view. A clip can loop at the correct speed while joints slide apart. Report any visual check you cannot perform.

## Diagnose joint offsets

Compare the source rest axes, the imported bind pose, and the actual motion. Inspect `Bone.Transform` during playback and compare each joint's translation and rotation with the source. A local offset on an imported pose is a clue to investigate before adjusting the clip. [Roblox Bone reference](https://create.roblox.com/docs/reference/engine/classes/Bone)

- If rest axes import incorrectly, first try aligning the export copy's axes and rebaking its poses. Compare the resulting skin deformation to the original across the whole clip.
- Remove a constant import offset only after confirming the source clip animates rotation alone and all source positions stay at their bind values. Inspect every keyframe for unexpected position changes before making a correction.
- Preserve authored translations, including root motion, hops, and sliding parts. If the source translates or its position data is uncertain, leave those channels intact and correct the import settings or retargeting. Keep the correction scoped to the affected clip.

## Repeat the sunflower test

Use the [bundled sunflower GLB](../assets/voxel-sunflower-studio-test.glb) from the installed skill. The fixture has baked square stud geometry, vertex colors, three MeshParts, five bones, and one three-second `Breeze` clip. Its source positions stay at their bind values. The expected SHA-256 is `5215006b66141288cf79c9623a48d28f6cf93617f04fb95457c086164c865136`.

1. Import that file locally as `Voxel Sunflower`, use a **Custom** rig, and enable **Anchored**. Keep **Merge Meshes** off. The [Edit Mode preparation script](../scripts/prepare-sunflower-studio-check.luau) is specific to the bundled model and the Place5 test area. After verifying the file checksum, set `verifiedRotationOnlyFixture` to `true` in the Command Bar copy and run it in Edit Mode. It checks the clip and rejects changing position keys before applying the local correction.
2. Start Play Mode in the same window and run the [playback checker](../scripts/check-sunflower-studio-play.luau) in the client Command Bar. It checks both leaf positions, movement on the stem and both leaves, step size between samples, joint offsets, floor contact, and the interval between loop events. Observe the attachments and studs in the viewport, then stop playback and verify the model in Edit Mode. The local test clip uses a temporary ID for Studio playback. [Roblox AnimationClipProvider reference](https://create.roblox.com/docs/reference/engine/classes/AnimationClipProvider#RegisterAnimationClip)
