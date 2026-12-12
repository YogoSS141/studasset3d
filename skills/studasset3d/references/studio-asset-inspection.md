# Inspect one asset in Roblox Studio

Use this check for an existing model or after a build. The [inspector script](../scripts/inspect-studio-asset.luau) reads Studio state and writes a report to Output.

1. Reuse the intended open Studio window in Edit Mode. Confirm the full path in Explorer and select one `Model` under `Workspace`. Select a complete asset or a single module when you need a more specific report.
2. Paste the script into the Command Bar and run it. Read the `STUDASSET3D_INSPECT` lines in Output. Confirm the model path before using the measurements.
3. Report any issue by its full instance path. Compare dimensions and pivot with the brief. Review sampled floor support and collision settings against the intended use. Inspect studs visually and test collisions in Play Mode when gameplay depends on them.

## Check the selection from Codex

In the intended place, enter Edit Mode and select one Model under Workspace. Ask Codex: `$studasset3d Check the selected asset in Roblox Studio.` The check needs Python 3.10 or newer and Studio's **Enable Studio as MCP server** setting. It uses the local server built into Studio. [Roblox Studio MCP setup](https://create.roblox.com/docs/studio/mcp)

Run the [MCP client script](../scripts/inspect-studio-mcp.py) from the installed skill folder. It reuses the packaged structure and stud checkers.

```powershell
python scripts/inspect-studio-mcp.py
python scripts/inspect-studio-mcp.py --studio "My Place.rbxl" --kind inanimate
```

- Use `--studio` with the exact name or ID when several Studio instances are connected. The command asks for a single valid selection in Edit Mode.
- The command checks structure, sampled support, and joint endpoints. For studs it reads `StudAsset3DKind` from the model. Use `--kind` only when the asset type is known and the attribute needs an override. This option is temporary. Animals still need declared upper faces for precise checks, as described in the [stud checker](studio-stud-checker.md). If the stud rule is unknown, the structural report remains available and the stud check needs review.
- The result names the model and reports measured findings. Studio draws temporary stud markers and frames the first measured stud defect when a camera and markers are available. The command preserves the selection and asset geometry. Use the viewport to confirm native studs and mesh details, and Play Mode for motion or avatar traversal.
- If the local connection fails, run the Command Bar checks above in the intended window and report which steps you could verify.

## Read the output

- `MODEL` and `COUNTS` report dimensions, pivot height above the visible base, and counts for parts, meshes, anchored parts, collidable parts, invisible colliders, and rig components. Reported bounds include hidden parts. Invisible collider parts still count for collision.
- `SUPPORT` samples nearby collidable surfaces from the lowest visible parts, using each part's collision group and excluding the model itself. A positive gap means the sampled bounds sit above the hit surface. A negative gap calls for checking whether the base is embedded or a surface overhead obscured the floor. The tolerance is 0.05 studs. Only consistent hits on a level, anchored block can confirm contact with a level, anchored block. Mesh bounds, tilted parts, uneven support, and unanchored parts require a viewport check. Compare gaps with the intended placement for a hanging or floating asset.
- `JOINT` identifies missing endpoints, identical endpoints, or references outside the inspected model. An external attachment may be intentional. Inspect motion and joint clearance in Play Mode or the Animation Editor.
- `RESULT` summarizes the automated checks. `PASS` means the checks that ran found no issue. `ISSUE` marks a measured problem to inspect. `REVIEW` marks a check that needs visual confirmation or context. `INVALID` means the selection or Studio mode must be corrected before rerunning.

The script measures bounding boxes. It cannot confirm the visible shape of studs, exact mesh contact, animation playback, or whether a player can cross a barrier. If Studio is unavailable, give the script and steps and leave those checks pending.

## Verify changes to the inspector

1. Run the inspector on several known models that cover a static prop, an imported mesh, and a rig. Before and after each run, compare the Explorer selection, model hierarchy, pivot, and part settings. A read-only report must leave those unchanged.
2. In a safe test area, inspect a level anchored block on a flat support. Raise a temporary copy by a measured distance beyond the tolerance. Check that the report identifies its exact part path and the expected gap. If joint reporting changed, test a temporary joint with a missing endpoint. Remove temporary fixtures and restore the original selection.
3. Read the Output before reporting the result. Keep visual stud checks, exact mesh contact, and Play Mode behavior separate from the automated report because it samples geometry and reads properties.

[Roblox raycasting guide](https://create.roblox.com/docs/workspace/raycasting)
