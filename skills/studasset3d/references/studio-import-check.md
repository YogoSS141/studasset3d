# Check a Blender import in Roblox Studio

Use the automatic check for a Blender armature with named skinned meshes, flat Principled materials exported as vertex colors, and optional looping Actions. For a studded export with a baked base-color atlas, inspect the color and normal maps in Studio. The vertex palette check reads vertex swatches. The checker reads the source and the imported model in separate apps. It works with the standard import orientation used by the Bulldog example (Blender -Y forward and +Z up, armature origin as pivot).

1. Export and import the rig as described in the [Blender guide](blender-route.md). Keep MeshParts separate and preserve all bones. Guide the Importer with a custom rig and **Keep Zero Influence Bones** if the root does not deform the mesh. Keep the imported clips in the Animation Editor's local save folder, `ServerStorage/RBX_ANIMSAVES/<model>`.
2. Run Blender in the background with [the script that builds the check](../scripts/build-studio-check.py). Pass the imported model's unique Workspace name. Each `--clip` maps a Studio clip to a cyclic Blender Action. Add `--armature` for scenes with several rigs. `--studs-per-unit` defaults to 1. Use `--forward=-X`, `--forward=+X`, or `--forward=+Z` if you rotated the whole model in Studio after import.
3. Copy the generated file into Studio's Command Bar and run it in **Edit** mode. Check the Output for the `STUDASSET3D_CHECK EDIT` summary. This measures each named MeshPart relative to the model pivot, checks bone parents and orientation, compares vertex swatches with the Blender materials, and compares each loop's duration and opening and closing poses.
4. For playback, start **Test** (F5), switch the **Client / Server** toggle to **Server**, and run the same code again. Inspect the `STUDASSET3D_CHECK PLAY` summary. The script plays each clip on a temporary copy, checks its duration, waits for a loop event, and confirms that at least one bone moved. The copy is removed after each clip.

For the bundled [Voxel Bulldog](../assets/voxel-bulldog-animations.blend), run this from the repository root or use the full path to the Blender executable if it is outside your PATH.

```sh
blender -b skills/studasset3d/assets/voxel-bulldog-animations.blend --python-exit-code 1 --python skills/studasset3d/scripts/build-studio-check.py -- --model "VoxelBulldog Blender Test" --clip Idle=AN_VoxelBulldog_Idle_loop --clip Walk=AN_VoxelBulldog_Walk_loop --output bulldog-check.luau
```

Use the exact name of the model in your place. Use the locally saved clips named `Idle` and `Walk` for this command. For a rig without clips, omit `--clip` and run the Edit checks only.

The palette check allows one 8-bit value per color channel. If Studio cannot read an edited mesh through its asset API, the palette result is `UNVERIFIED`. Compare the swatches visually and report that limitation. Check paw contact, intersections, and the intended look in the viewport separately. Play mode uses locally registered clip IDs, so live-game asset permissions and replication need their own test.

