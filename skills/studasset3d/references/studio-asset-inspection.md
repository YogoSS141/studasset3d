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

## Choose the check from the Studio selection

In the intended place in Edit Mode, select the item in Explorer and ask `$studasset3d check my Studio selection`. Use the same local Studio MCP setup described above.

```powershell
python scripts/inspect-studio-mcp.py --check-selection
python scripts/inspect-studio-mcp.py --check-selection --studio "My Place.rbxl"
```

- **Model under Workspace.** Check structure, floor support, joints, and studs. A rig selected by itself also uses this check, even if it contains a clip.
- **Assembled flat grid path.** Recognize the grid metadata and use the [placed path check](studio-path-grid.md#check-a-placed-path-from-codex) with 6 studs of headroom. To inspect another height, use `--check-path` with `--clearance-height`.
- **Assembled graded walkway.** Use the [placed graded walkway check](studio-graded-walkway.md#check-an-assembled-graded-walkway-from-codex) for ramps, stairs, landings, headroom, and exposed edges. `--check-path` also recognizes supported graded walkways.
- **Editable KeyframeSequence.** Select the clip under an animal rig, either alone or with its model. The [animal motion check](animal-motion-checker.md#check-the-selected-clip-from-codex) validates the clip and its contact markers before starting a short Play Mode test, then returns Studio to Edit Mode. It uses a 0.10-stud tolerance. To name a clip or set another tolerance, use `--check-motion`.

Report the route, measurements, and any review still needed. The checks can show temporary markers and move the camera to a finding. If the selection is empty, ambiguous, or unsuitable, report what to select before retrying. Ask for repairs and exports as separate actions.

## Check an asset folder

1. In Studio Edit Mode, select one Folder under Workspace and ask Codex `$studasset3d check this asset folder`. The check follows subfolders and treats each Model it encounters as one asset. Parts and clips outside those models are counted as ignored. Model structure and stud checks and both assembled walkway checks run in Edit Mode. For a full animation check, select the clip separately.
2. Use `check_asset_folder` and report each asset path and status. Include the important measured findings and the number left out. A folder scan accepts up to 40 models and lists up to six findings per asset, with measured model defects before visual review. Open an individual model for a longer report. The scan preserves asset data, selection, and camera.
3. To show a finding, ask Codex to focus it by asset and finding number or by an unambiguous description. Use `focus_folder_finding` with the returned `studioId`, `scanId`, and one-based `assetIndex` and `findingIndex`. Studio rechecks the finding and aims the camera at its position. For a finding without a precise position, it frames the model. Results are valid for ten minutes in the same Studio session or until a newer scan replaces them. Run the folder check again when the finding changes.

If the StudAsset3D server is unavailable, use the local client. The second command uses the values returned by the first and shows the first finding on the second model as an example.

```powershell
python scripts/inspect-studio-mcp.py --check-folder
python scripts/inspect-studio-mcp.py --studio "<studioId>" --focus-folder-finding "<scanId>" 2 1
```

## Check release readiness

Select the asset folder in Studio Edit Mode and ask Codex `$studasset3d check release readiness`. Use `check_release_readiness`. The summary runs the folder check and includes current Studio measurements against any Blender source [paired earlier in this Studio session](studio-import-check.md#compare-a-selected-rigid-mesh-over-mcp). Each comparison identifies its source, scale, pivot scope, and source measurement time. Run the paired check again if you edited the Blender source or reopened the place. Use the individual import check if a Blender asset has no paired result yet.

- **Needs fix** means a measured defect or a current visual failure needs correction.
- **Needs review** means a finding requires more evidence or an automated check could not complete. A rotation with an unknown front axis and an ambiguous floor-contact measurement belong here.
- **Needs visual review** means the remaining checks cover appearance. Follow the checklist for each model, including the underside of props and plants.
- **Ready** means the checks that ran came back clear and the listed visual checks were completed on the current revision. For a paired Blender import, [record the viewport result](studio-import-check.md#review-textures-in-the-studio-viewport) first. A current failed review gives **Needs fix** with the observed defect. A changed import needs a fresh review. For assets without a saved import or restore review, pass `visual_reviewed` with the exact model paths after confirming the listed checks.

For a model with a [saved GLB restore baseline](studio-import-check.md#recheck-one-restored-model), the summary remeasures size, pivot offset, and front. It uses the [recorded appearance review](studio-import-check.md#record-the-restored-models-appearance) for the current mesh and textures. A changed texture needs a fresh visual review. A measured size, pivot, or front mismatch gives **Needs fix** and includes the measured difference. The same checks apply to a release export preview.

For a graded walkway, run the [avatar traversal test](studio-graded-walkway.md#test-avatar-traversal-in-play-mode) or the [automatic gate test](studio-graded-walkway.md#test-three-gate-scenarios) before checking the folder. The summary shows each walkway's current result and test date. The latest result for each test type is saved locally by Roblox place ID or the absolute place file path, and by the walkway's unique path under Workspace. Reopen the same place and run the summary to recheck the saved result against the live walkway and gates. A changed deck, authored route, gate pose, or gate collision configuration calls for retesting. A different place, a moved model, or a copied model at a new path needs its own result.

For a Slate wall kit, use the [wall readiness workflow](studio-wall-kit.md#check-release-readiness). The summary compares the current seams and doorway clearance with the latest Play Mode result for that kit. Moved modules and changed collision settings require another walk. Use the [recorded wall review](studio-wall-kit.md#record-a-visual-review) for the visible studs, color, and seams. Collision-only changes do not invalidate that review. Use the [wall retest preview](studio-wall-kit.md#retest-changed-wall-kits) to find and run those checks from the selected folder.

Places without a verified full file path or Roblox place ID keep their results for the open Studio session. On Windows, persistent records are written under `%LOCALAPPDATA%/StudAsset3D/traversal-history`. An incomplete run still needs review. A passing gate suite counts the expected blockages when both gates are closed as a successful check.

A numbered mesh floor-gap finding marked `previewSeat` can open the [floor placement preview](studio-floor-repair.md#open-a-placement-preview-from-a-release-finding). Use the latest scan and the chosen asset and finding numbers. When the user applies that placement, report the refreshed release summary included with the result.

The report also includes the folder scan ID, so `focus_folder_finding` can frame its Studio findings. Use the [package preview and export workflow](studio-asset-package.md#preview-and-export-from-codex) separately when an asset is ready to package.

CLI example with one completed visual review.

```powershell
python scripts/inspect-studio-mcp.py --check-release
python scripts/inspect-studio-mcp.py --check-release --visual-reviewed "Workspace.Asset Folder.Crate"
```

## Retest changed walkways

1. Keep one asset folder selected in Studio Edit Mode. Ask `$studasset3d retest changed walkways` or call `preview_walkway_retests` to list stale graded walkway tests. The preview shows the change, the previous test mode, and named gates for each runnable job. Studio focuses the first runnable walkway. Missing history and gates that can no longer be identified need manual setup.
2. Show the jobs before asking for approval. Keep the folder selected. After the user approves, call `retest_walkway` once per approved job using its `jobIndex` and the same `studioId` and `previewId`. The tool checks that the walkway and gates still match the preview before Play starts. A preview expires after ten minutes of inactivity. Preview again if the approved targets change.
3. Run the jobs in order and report the observed results and refreshed release summary. Gate tests use the current open and closed poses from the two recorded gate parts. Studio returns to Edit Mode after each job. For gate jobs, allow up to six minutes each.

The CLI uses `--preview-walkway-retests` followed by `--retest-walkway PREVIEW_ID JOB_NUMBER --studio STUDIO_ID` for each approved job.

## Compare asset versions

1. In Studio Edit Mode select the accepted Model or BasePart. Ask Codex `$studasset3d save the asset version baseline`. Use `save_asset_baseline` with an absolute path to a new local JSON file in an existing directory. Keep that file for future sessions. The baseline records the asset's bounding dimensions, pivot, and the position and orientation of each ordinary Attachment.
2. Select the revised version and ask Codex `$studasset3d compare asset versions`. Use `compare_asset_version` with the saved JSON. The selected asset can be a renamed copy. Keep the reference part's path inside the asset so both versions have the same reference. Saving chooses the PrimaryPart if its path is unique, otherwise a uniquely named part near the top of the hierarchy. Each attachment is identified by its relative path. A rename appears as a removal and an addition.
3. Report dimensions and pivot changes, added or removed attachments, and the distance or angle of each changed attachment. Dimensions use part bounds along the reference part's axes. Pivot and attachment changes are measured relative to that part, so moving or rotating the whole model keeps the comparison stable. Attachment findings also give the position relative to each version's model pivot. Differences up to 0.01 stud and 1° are ignored.
4. When the revision is in Workspace, Studio marks the first change and moves the camera there. Pass `focus_attachment` with the exact relative path segments from a finding to view a particular attachment. For a removed attachment, the marker shows its former position relative to the current reference part.

Use the [folder release readiness check](#check-release-readiness) for current stud coverage, visual materials, and assembled walkway issues.

```powershell
python scripts/inspect-studio-mcp.py --save-asset-baseline "C:\Asset QA\Walkway-v1.json"
python scripts/inspect-studio-mcp.py --compare-asset-version "C:\Asset QA\Walkway-v1.json" --focus-attachment "Deck" --focus-attachment "Exit"
```

## Read the output

- `MODEL` and `COUNTS` report dimensions, pivot height above the visible base, and counts for parts, meshes, anchored parts, collidable parts, invisible colliders, and rig components. Reported bounds include hidden parts. Invisible collider parts still count for collision.
- `SUPPORT` samples nearby collidable surfaces from the lowest visible parts, using each part's collision group and excluding the model itself. A positive gap means the sampled base sits above the hit surface. A negative gap calls for checking whether the base is embedded or a surface overhead obscured the floor. The tolerance is 0.05 studs. Contact requires every sample to hit the same level, anchored block.
- For one upright, anchored, rigid MeshPart, the inspector starts with the center and four inset corners of the mesh bounds. If those points miss the flat underside, the inspector samples the lowest flat faces and checks that the same support covers their full footprint. The folder and release reports show the measured gaps under `meshSupport` and mark footprint samples with `samplePattern: mesh_footprint`. Tilted, uneven, partly supported, or unreadable meshes need review. Compare any gap with the intended placement for a hanging or floating asset.
- To lower a floating import onto its intended flat support, use the [floor placement preview](studio-floor-repair.md#preview-and-lower-an-imported-mesh).
- `JOINT` identifies missing endpoints, identical endpoints, or references outside the inspected model. An external attachment may be intentional. Inspect motion and joint clearance in Play Mode or the Animation Editor.
- `RESULT` summarizes the automated checks. `PASS` means the checks that ran found no issue. `ISSUE` marks a measured problem to inspect. `REVIEW` marks a check that needs visual confirmation or context. `INVALID` means the selection or Studio mode must be corrected before rerunning.

The script measures bounds and samples floor contact at specific points. Verify the visible shape of studs, contact outside the sampled points, animation playback, and player traversal separately. If Studio is unavailable, give the script and steps and leave those checks pending.

## Verify changes to the inspector

1. Run the inspector on several known models that cover a static prop, an imported mesh, and a rig. Before and after each run, compare the Explorer selection, model hierarchy, pivot, and part settings. A read-only report must leave those unchanged.
2. In a safe test area, inspect a level anchored block on a flat support. Raise a temporary copy by a measured distance beyond the tolerance. Check that the report identifies its exact part path and the expected gap. If joint reporting changed, test a temporary joint with a missing endpoint. Remove temporary fixtures and restore the original selection.
3. Repeat the contact and gap checks with an upright, anchored box mesh and with a mesh whose flat base uses only part of its bounds. For the narrower base, test level contact, a 0.25-stud gap, and a support that leaves part of the base overhanging. Confirm the folder release check reports the measured gap and calls for review when the support covers only part of the footprint.
4. Read the Output before reporting the result. Report the sampled contact separately from visual stud checks and Play Mode behavior.

[Roblox raycasting guide](https://create.roblox.com/docs/workspace/raycasting) · [Roblox EditableMesh reference](https://create.roblox.com/docs/reference/engine/classes/EditableMesh)
