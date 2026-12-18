# Native Studio blockout

Use [`build-static.luau`](../scripts/build-static.luau) when the asset can be described as boxes with flat colors. It returns `buildStaticModel(spec)`. The function validates the block list and creates a new unparented `Model`. It needs Roblox Studio's Luau environment. Run it in the Command Bar or through an available Studio script execution tool targeting the verified Edit session.

Use these keys in the spec:

| Key | Value |
|---|---|
| `name` | Nonempty model name |
| `cell` | Grid size in studs, at least `0.05` |
| `blocks` | Nonempty ordered array of block records |
| `blocks[i].name` | Unique, meaningful block name |
| `blocks[i].min` | `Vector3` of integer grid coordinates at the lower corner |
| `blocks[i].size` | `Vector3` of positive integer grid extents |
| `blocks[i].color` | `Color3`, for example from `Color3.fromHex` |
| `blocks[i].studs` | Optional. Use `"all"` on blocks for props, environment pieces, and plants. Use `true` for top only or `false` for smooth. Omitted values keep the top-only default. |
| `blocks[i].collide` | Optional boolean. Collision defaults to off. |

Coordinates are X width, Y up, and negative Z front. Build the lowest visible layer at grid Y=0 and place the desired floor pivot at the local origin. Each block becomes one anchored Plastic Part. Set collision on selected structural parts if the asset needs it. The initial model pivot is the local origin.

## Build, place, and inspect

1. Confirm the intended open place is in Edit mode and the target hierarchy has room for a new model name. For Command Bar or MCP execution, wrap the helper source in a function expression and bind the returned function to `buildStaticModel`.
2. Block out the primary forms in large color groups, using `studs = false` for the preview blocks. In the intended Edit mode viewport, run the [blockout review](voxel-blockout.md) before adding stepped details and studs. For the bulldog example, check the torso, paws, head, muzzle, ears, and tail before adding the face and collar. Continue from the reviewed grid and use separately named blocks so fine features can stay smooth.
3. Before parenting, check the bounding box and compare the boxes on all three grid axes. A pair overlaps only when the intersection has positive extent on all three axes. For each intended solid section, check that the pieces connect through shared faces with positive contact area. This catches floating details while allowing face contact. For an animated build, set up the joints and physics before integrating it.
4. Apply the stud finish below. Use `model:PivotTo()` to put the model on a clear floor location in the intended hierarchy. Check that the feet or base meet the floor and keep the model clear of nearby assets. Confirm the model path in Explorer and inspect the result from front, side, and three-quarter views. If previewing in the open place, leave the camera on a three-quarter view that shows the face and studded surfaces.

## Apply and check studs

1. Match the beveled square studs from Place5's PetAnimals collection. Inspect a nearby exemplar's `Material` and `TopSurface` and check for a separate `Texture` object. The PetAnimals models use Plastic Parts with `TopSurface = Enum.SurfaceType.Studs`. The [VoxelPlesiosaurus example](voxel-plesiosaurus.md) uses native Plastic Parts with `TopSurface = Enum.SurfaceType.Studs`.
2. For props, environment pieces, and plants, set `studs = "all"` on the intended blocks and verify `FrontSurface`, `BackSurface`, `LeftSurface`, `RightSurface`, `TopSurface`, and `BottomSurface`. For living creatures and characters, set `studs = true` on broad upward surfaces and `studs = false` on fine facial details. Use a custom tiled texture if the native stud size cannot fit the design.
3. For a custom tiled image, check its face, scale, and visibility in Studio. Match the spacing to the existing asset or supplied reference.
4. Read back the intended surface settings, then zoom in to check clearly visible studs and clean seams. Inspect all six sides of inanimate assets, including the underside. Inspect living creatures from a three-quarter angle. For a surface-only update, compare the Part count, dimensions, and pivot to the original. Finish the stud pass before reporting that a studded asset is ready.

To review an existing exemplar without editing it, select its model and run the [read-only asset inspector](studio-asset-inspection.md). For a specific native block, read its face settings, material, and color directly. For imported meshes, inspect their appearance and collision in Studio and measure triangle counts in the source mesh tool.

References: [Roblox Studio interface](https://create.roblox.com/docs/studio/overview), [SurfaceType](https://create.roblox.com/docs/reference/engine/enums/SurfaceType), [Motor6D](https://create.roblox.com/docs/reference/engine/classes/Motor6D).
