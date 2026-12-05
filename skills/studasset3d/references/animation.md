# Animating voxel assets

Use this guide after the user opts in to animation or includes motion in the brief. Use the motion style and anatomy requested for the asset.

For animal animation, start with the [animal motion gallery](animal-motion-gallery.md) to choose a comparable example and its Play Mode checks. Match the gait to the animal, its speed, and its environment. For an unmatched or unfamiliar movement, use the [species motion references](animal-motion.md) and follow their footage and frame-study steps.

## Plesiosaurus references

### Roblox Studio

For animation created directly in Studio, use the [native Studio clips and rig guide](studio-animation.md). The examples are `StandToStep`, a transition into motion, and `Swim`, a loop with staggered paddle strokes.

### Blender

Open [VoxelPlesiosaurus animations](../assets/voxel-plesiosaurus-animations.blend) in Blender 5.2 or newer. It contains the editable rig and the two approved Actions from `VoxelPlesiosaurus`. Idle is selected on open. To switch clips, select the armature and choose the other Action in the Dope Sheet's Action Editor. Set playback to the range for that clip, then scrub or play from frame 1.

| Clip | Action | Loop at 24 fps | Motion to study |
| --- | --- | --- | --- |
| Idle | `AN_VoxelPlesiosaurus_Idle_loop` | Frames 1–81, about 3.33 s | Subtle body and neck motion with follow-through in the head and tail. |
| Swim | `AN_VoxelPlesiosaurus_Swim_loop` | Frames 1–41, about 1.67 s | In-place swim. All four flippers sweep forward and backward together at a fixed height. Left and right mirror each other, with all flippers reversing on the same frames. |

## Bulldog quadruped reference

Open the editable [Voxel Bulldog rig](../assets/voxel-bulldog-animations.blend) in Blender 5.2 or newer. The [concept sheet](../assets/voxel-bulldog-concept.png) shows the source proportions and palette. The body is a continuous skinned mesh with five editable materials. Both eyes are grouped in a single mesh. The square stud normal map is packed in the file.

| Clip | Action | Playback at 24 fps | Motion to study |
| --- | --- | --- | --- |
| Idle | `AN_VoxelBulldog_Idle_loop` | Frames 1–80, 3.33 s | All four paws stay planted while the torso breathes and the head, ears, and tail move gently. |
| Walk | `AN_VoxelBulldog_Walk_loop` | Frames 1–32, 1.33 s | In-place lateral-sequence walk. The rear left, front left, rear right, and front right paws contact in that order. |

The file opens on Idle. To switch clips, select `ARM_VoxelBulldog` and choose the Action in the Dope Sheet's Action Editor. Set the timeline end to 80 for Idle or 32 for Walk. Each Action stores an extra matching end pose after the playback range. The in-place Walk uses approximately 0.99 Blender units per second as its matching forward speed at the example scale. Recheck paw contact if you change the playback speed or asset scale.

### Blender to Roblox Studio validation

The Bulldog was tested in Studio Play mode using the same two Blender Actions. The imported body measured **8.25 ? 4.5 ? 5 studs** (length ? width ? height). Studio preserved the body, separate eyes, and all 18 bones. The model faced forward along its local -Z axis, with the pivot and resting paws on the baseplate. Repeat the test with the [automatic Studio import check](studio-import-check.md).

- Export the meshes, armature, and both baked Actions as a GLB. If the importer flags scale animation, check the exported tracks and remove only scale channels whose values equal the rest scale throughout. Keep the translation and rotation tracks.
- In Studio's 3D Importer, use **Custom** rig and **Keep Zero Influence Bones** to retain the root. Check the separate meshes and the swatches after import. In this test, the original linear vertex colors read back darker in Studio. A Studio-specific copy with vertex color values encoded as sRGB matched all five source swatches within one 8-bit channel value.
- In the Play client, register each local sequence with `AnimationClipProvider:RegisterAnimationClip()` and play it with the rig's `Animator`. The active-ID registration variant was rejected in the client/server Play session. Idle looped at 3.33 s with all four paws nearly fixed. Walk looped in place at 1.33 s, with about 0.36 studs of lift at each paw. All 18 starting and ending poses matched in both clips, and the model pivot stayed fixed. This was a local playback test.

## Rabbit hop reference

Open the editable [Voxel Cottontail Rabbit rig](../assets/voxel-rabbit-animations.blend) in Blender 5.2 or newer. The [concept sheet](../assets/voxel-rabbit-concept.png) shows the proportions and five-color palette. The body is a single skinned mesh, with both eyes grouped as their own mesh. The square stud normal map is packed in the file.

| Clip | Action | Playback at 24 fps | Motion to study |
| --- | --- | --- | --- |
| Idle | `AN_VoxelRabbit_Idle_loop` | Frames 1–72, 3.00 s | Breathing, ear motion, and a small tail flick while all four feet stay planted. |
| Hop | `AN_VoxelRabbit_Hop_loop` | Frames 1–32, 1.33 s | In-place bound. The rabbit crouches, pushes off with the hind feet, clears the floor with all four feet, catches the landing with the forefeet, and settles. |

The scene opens on Idle. Select `ARM_VoxelRabbit` and choose Hop in the Action Editor, then set the timeline end to 32 to preview it. Blender frames 5, 8.5, 15, 21.5, and 28 show the five phases. The final pose, one frame past each playback range, matches the first.

In a local Roblox Studio test, both clips played in a loop and all 18 endpoint poses matched. The checker preserved the two meshes, the 5.50 × 3.50 × 6.75 stud dimensions (length × width × height), and all five swatches. A separate five-pose check measured about 0.73 studs under the lowest foot near the apex and confirmed forefeet land first. When adapting the loop, recheck the lowest point of each sole and the order of contacts. Repeat the [automatic Studio import check](studio-import-check.md) after export.

## Apply the motion to a new asset

1. Choose clips that fit the subject and the user's brief. Borrow timing, poses, and rhythm from the references where they fit. Place pivots and map moving groups to the new anatomy before authoring keyframes.
2. In Blender, use a named Action per clip and keep Actions available after switching. For native Roblox Studio models, follow the place's rig conventions and use `Motor6D` joints for moving groups when appropriate. Weld details to their own group and keep moving joints free of cross-group welds. For light, color, or other instance-property effects, use the [Studio property animation workflow](studio-animation.md#animate-instance-properties).
3. Preview in the chosen app. Scrub the extremes and intermediate frames to check pivots, seams, and unwanted intersections. Compare the first and last poses of each loop. For synchronized strokes, confirm each flipper reverses on the same frames and check tip height across the entire loop.
