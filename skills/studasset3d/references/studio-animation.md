# Animate directly in Roblox Studio

This reference comes from `Workspace.PetAnimals.Lake.VoxelPlesiosaurus.LocomotionClips` in Studio Edit mode. The [native Roblox model file](../assets/voxel-plesiosaurus-studio-clips.rbxm) contains the original `StandToStep` and `Swim` as two `KeyframeSequence` objects in `VoxelPlesiosaurusStudioClips`.

| Clip | Length | Keyframes | What to study |
| --- | --- | ---: | --- |
| `StandToStep` | 0.30 s, one shot | 17 | Start at rest and bring the front paddles into the first stroke position, with smaller changes in the rear paddles, neck, head, and tail. The final pose matches the first pose of `Swim`. |
| `Swim` | 1.45 s, loop | 33 | Keep `Torso` fixed in place and stagger strokes. On each side the rear paddle reaches the corresponding extreme about 0.27 s after the front paddle. Add smaller neck, head, and tail movements. The closing pose matches the opening pose. |

Both clips have `Movement` priority and use linear pose easing. The package was serialized by Studio and loaded back in Edit mode. The 50 keyframes, 550 poses, pose transforms, weights, easing, priorities, and loop flags matched the originals. Runtime playback was outside this check.

## Rig map

The torso is the root and the rig uses `AnimationController` with an `Animator`. Rig each moving group with a `Motor6D` joint. Keyframe poses follow the connected part names and parent hierarchy. `LeftFrontFlipper`, for example, is the pose target connected through the `LeftFrontPaddle` joint. [Roblox Pose reference](https://create.roblox.com/docs/reference/engine/classes/Pose)

- Follow `Torso → NeckBase → NeckMiddle → NeckUpper → Head` for neck and head poses. The rig's `Jaw` joint connects `Head` to `LowerJaw`, which is unkeyed here.
- Follow `Torso → TailBase → TailTip` for tail poses.
- Connect `LeftFrontFlipper`, `RightFrontFlipper`, `LeftRearFlipper`, and `RightRearFlipper` directly to `Torso` for paddle poses.

## Use the reference in Studio

1. Read the two source sequences in the open place when available. Otherwise, insert the bundled `.rbxm` through Explorer into a working place and inspect the `KeyframeSequence` children inside its folder. To edit a reference clip in Animation Editor, use a rig with matching part names, joint hierarchy, and pivots. Save a draft on the working rig first and use the local animation save folder Studio creates for that rig. Then load a copy of the relevant sequence. [Roblox local animation sharing](https://create.roblox.com/docs/education/build-it-play-it-island-of-move/sharing-animations), [Animation Editor saves](https://create.roblox.com/docs/animation/editor#save-an-animation)
2. For a new animal, author the poses in Animation Editor or use Studio Luau to build the `KeyframeSequence` from poses named for its own rig. Use the examples to plan timing, the order of strokes, and the transition into locomotion. Use the motion requested in the brief when it calls for a different stroke pattern. Keep an in-place root stationary when movement is driven by the game controller.
3. Preview the requested clips on the target rig in Studio. Check the transitions, joint clearance, welds, and matching start and end poses on loops. For gameplay delivery, verify the controller, asset ownership, and playback in Play mode. Publish only when the user has authorized publication. For a rig brought in from Blender, use the [animated import check](studio-animated-import.md).

## Animate instance properties

Use a Luau tween for effects such as a light's brightness or a part's color. For a self-contained decorative lantern, put a `Script` with `RunContext = Client` directly under the intended `PointLight`. Use `script.Parent` as the tween target. Starting with a descendant search from the model can fail if the script runs before the nested light reaches the client. If the place already has a client controller for lights, keep that convention and wait for the specific target before starting the effect. [Roblox script types and locations](https://create.roblox.com/docs/scripting/locations)

### Two-second lantern flicker

1. In the already open place, use a working copy of the lantern. For the Place5 example, run [the Edit Mode installer](../scripts/install-lantern-flicker.luau) in the Command Bar. It clones `Workspace.Voxel Garden Lantern` to clear floor space as `Voxel Garden Lantern Flicker` and puts `Amber Flicker` under the copy's `Amber Light`. If that copy already exists, inspect it before proceeding. The installer stops if the destination name is taken.
2. The example uses `TweenService` to move `PointLight.Brightness` from 0.65 to 2.10 over one second with sine easing. Reversing over one second brings it back to 0.65. A repeat count of `-1` keeps the two-second cycle running. The script's `CycleSeconds`, `DimBrightness`, and `PeakBrightness` attributes control the effect. [Roblox TweenService reference](https://create.roblox.com/docs/reference/engine/classes/TweenService)
3. Start Play Mode in the same window and inspect the lamp and the light it casts in the player view. Run [the Play Mode checker](../scripts/check-lantern-flicker.luau) from the client Command Bar. It samples the default range, checks at least three two-second cycles for jumps, and confirms the original stays steady at 1.50. It prints `LANTERN_FLICKER_PLAY PASS` on success. Stop the playtest and verify the copy and its script in Edit Mode. If Studio is unavailable, give the steps and identify playback as pending.
