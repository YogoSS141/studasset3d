# VoxelPlesiosaurus

This Roblox Studio asset is the package's worked example. Read it to match the style, plan a similar build, or compare a result. The measurements describe the source model.

## Verified in Studio Edit mode

| Item | Result |
|---|---|
| Explorer path | `Workspace.PetAnimals.Lake.VoxelPlesiosaurus` |
| Bounding extents (X × Y × Z) | `10.875 × 10.25 × 13.0625` studs |
| Geometry | 136 native `Part` objects. All 136 use `Plastic` and `TopSurface = Studs`. |
| Root | `PrimaryPart = Torso` |
| Rig | 124 `WeldConstraint` objects, 11 `Motor6D` joints, `AnimationController` with `Animator` |
| Physics snapshot | 1 anchored part and 1 collidable part |
| Local clips | `LocomotionClips` contains the `KeyframeSequence` objects `StandToStep` and `Swim`. |

## What to borrow

- Lead with the stepped neck, compact head, broad layered back, and four paddles. Keep clear gaps between paddles and the torso so the silhouette holds at gameplay size.
- Define large color regions before small highlights. Actual colors include blue `#4F618C` and `#566B97`, darker blue `#455681`, cream `#F6EBD5` and `#ECDFC7`, and near-black `#13151D` for accents.
- Build the neck, jaw, each paddle, and tail as distinct motion groups if the new creature needs similar movement. The existing rig has `Head`, `Jaw`, three neck joints, four paddle joints, and two tail joints.
- Inspect profile for neck length and paddle spacing, front for symmetry and belly contrast, and three-quarter for the stepped surfaces and visible studs. Use a new palette and proportions when the brief calls for a different animal.

For the original clips, joint map, and measured timing, see the [native Studio animation reference](studio-animation.md).
