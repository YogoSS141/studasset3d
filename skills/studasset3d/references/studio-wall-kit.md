# Assemble and check a Slate Wall Kit

Use the existing imported Slate meshes in Roblox Studio Edit Mode. The original L layout uses a Model containing `Slate Straight`, `Slate Corner`, and `Slate Doorway`. Each module is an anchored, collidable MeshPart in a Model, at the original scale. The connection faces are 2 studs thick and the wall is 8 studs high.

## Check a wall kit

Select the original L Model or a Model made by the assembler. Ask Codex `$studasset3d check wall kit`. Use `check_wall_kit` with the local StudAsset3D MCP server, or run [the Studio CLI](../scripts/inspect-studio-mcp.py) with `--check-wall-kit`. Specify the intended Studio session when several are open.

The check measures the signed gap, sideways offset, height offset, and facing at each expected joint. A negative gap indicates overlap. The stud-row check compares the alignment of the authored connection faces within 0.05 studs and 1 degree. Review the actual square stud texture in the viewport after changing any mesh or material.

The doorway has a 4 × 6 stud design opening. The collision check sweeps a centered 3 × 5 stud box through the opening from both directions. The inset accounts for the imported mesh's collision along the jambs and lintel. A sweep hit names the blocking object. A bounds-only hit calls for visual review. This check measures clearance in Edit Mode. Run an avatar traversal in Play Mode when the experience requires one.

On a finding, the viewport frames the first affected joint or blocker. Red markers identify affected locations. Markers expire after two minutes or clear on the next wall check.

## Verify a restore from GLB

1. Use [GLB source capture](studio-import-check.md#track-the-source-file-during-import) in the recovery place. Capture the file before opening the Importer. Keep **Upload to Roblox** off. After the local import, record the file for the selected parent Model containing its MeshParts. Keep that parent when arranging the modules inside it so the import record stays linked.
2. In the original place, select the original Slate layout in Edit Mode. Save the measured layout with `save_wall_restore_baseline`, giving an absolute new JSON `output` path. Only a layout with passing seams can be saved.
3. In the recovery place, select the restored layout in Edit Mode. Ask `$studasset3d verify wall kit restore`. Pass the absolute GLB `file` and the saved `baseline` to `verify_wall_kit_restore`. The local JSON carries the reference between places.

   ```powershell
   python inspect-studio-mcp.py --studio "Original place" --save-wall-restore-baseline "C:\QA\wall-baseline.json"
   python inspect-studio-mcp.py --studio "Recovery place" --verify-wall-kit-restore "C:\QA\Slate Wall Kit.glb" --wall-restore-baseline "C:\QA\wall-baseline.json"
   ```

The verifier compares the GLB bytes with the selected model's import record and checks for embedded geometry, color, and normal maps. It compares named module sizes, world directions, and centers relative to the reported anchor module. Whole-kit translation is allowed. For each affected seam, it returns the measured result or marks it unchecked if the layout is incomplete. Rotate the doorway 90 degrees on a temporarily recorded test import to verify that both the module and its connection are reported.

For an older restore without an import record, include the independently confirmed SHA-256 as `recordedSha256` when saving the baseline, or use `--wall-glb-sha256` in the CLI. The verifier labels this match `BASELINE`. When the kit has a current import record, the verifier uses it and labels the match `IMPORT_RECORD`. A stale import record blocks verification. Check color and studs in the viewport and test R15 traversal separately when needed.

When asked to save a passing result for release review, rerun the verifier with `recordResult: true` or add `--record-wall-restore-result` to the verification command. The result follows the selected restored Model through a reference in `ServerStorage.StudAsset3DWallRestoreResults`. Save the place through your usual workflow to retain the result after reopening.

## Assemble another layout

1. In Studio, select the existing Slate kit as the source. Choose an unused Model name and a clear floor location for the center of the first module. The assembler copies the installed meshes and materials.
2. Save a local layout JSON such as the example below. `origin` is the world `[X, Y, Z]` in studs, with `Y` at floor level. `quarterTurns` rotates the first module around world Y in 90-degree steps. The route connects each module's exit to the next module's entry. Set a corner's optional `reverse` to enter through the other end and turn the other way. Keep the generated module names so the checker can identify the expected joints.

   ```json
   {
     "name": "Slate Courtyard Wall",
     "origin": [40, 0, 20],
     "quarterTurns": 0,
     "route": [
       {"kind": "Straight"},
       {"kind": "Corner"},
       {"kind": "Doorway"},
       {"kind": "Straight"}
     ]
   }
   ```

3. Run the CLI with `--preview-wall-kit` and the layout file. The preview checks for a name already in use, segment overlap, and collidable objects within the reserved footprint, including the doorway. With the same source selected, run `--assemble-wall-kit` with the reviewed file when asked to place the layout. Studio rechecks the scene, selects the new Model, and reports the installed seams and doorway clearance. One Undo removes the assembly.

   ```powershell
   python inspect-studio-mcp.py --studio "STUDIO_ID" --preview-wall-kit .\wall-layout.json
   python inspect-studio-mcp.py --studio "STUDIO_ID" --assemble-wall-kit .\wall-layout.json
   ```

## Test avatar traversal in Play Mode

Select an assembled wall kit over level, collidable ground with clear approaches extending at least 4.5 studs to each side of the test modules. Ask Codex `$studasset3d test wall traversal`. Use `test_wall_traversal` with the StudAsset3D MCP server or `--test-wall-traversal` with the Studio CLI. Choose the exact Studio session if more than one is open. Allow more tool time for layouts with many modules.

The test copies the avatar spawned by the open experience and walks it without jumping. In the open scenario, each doorway should allow passage, and each straight wall should stop the avatar. Each module is approached from both sides. In the obstructed scenario, a temporary Play Mode collider blocks each doorway and the test repeats the doorway walks. A layout with no doorways runs only the straight-wall checks.

Read the expected and observed result for each trip. A blocked result includes the module, the direction, the stopping point, and the collider hit. An avatar that cannot start, loses support, or stops without an identifiable collider leaves an incomplete trip. Unexpected stops are marked in the Edit Mode viewport when the selected kit still matches the one tested. The test removes its avatar and obstructions and stops Play Mode.

## Check release readiness

Keep the kit under an asset Folder in Workspace. Select the kit and run the avatar traversal test, then select the Folder and ask Codex for the release readiness summary. The asset row shows the current seam and doorway measurements under `wallCheck` and the latest avatar scenarios and test date under `traversalCheck`.

A passing kit is **Ready** after the current visual review is confirmed. A measured seam gap gives **Needs fix**. A change to the module's position, collision settings, or authored joints marks the previous avatar result **Stale** and calls for another walk. An unchecked or incomplete walk needs review. Moving the model to a new path or testing a separate copy calls for its own result.

For a restored kit with a recorded verification, the asset row also shows `wallRestoreCheck`. **Verified** means the current layout, meshes, and appearance still match the saved verification. **Stale** lists changed modules and affected seams, including their measured gaps when available. An invalid or stale result must be resolved before the kit can be marked **Ready**. A kit without a saved restore result has no extra check, and copying a kit does not copy its result. Verification is independent of the visual review and avatar walk.

For an identified place, StudAsset3D saves this test in the same local traversal history used for walkways, under the wall kit's unique Workspace path. A place without a verified identifier keeps the evidence for the open Studio session.

## Record a visual review

1. In Studio Edit Mode, select the Slate wall kit Model and ask `$studasset3d review wall kit appearance`. Use `focus_wall_visual` with `upper`, `opposite`, or `underside`, or the matching CLI option `--focus-wall-visual VIEW`.
2. Inspect the color and beveled square studs on all six sides, including the underside, and check how the stud rows meet at each seam. Orbit or zoom for hidden surfaces. If the ground or another object prevents inspection, record **Pending** and describe what remains.
3. Use `record_wall_visual_review` with the latest view's `studioId` and `reviewId`. The CLI takes `--record-wall-visual-review REVIEW_ID VERDICT` and `--studio STUDIO_ID`. Use `pass` after a completed review, `fail` with the observed defect, or `pending`. Use `--visual-review-reason` to provide the reason in the CLI.

The release summary reads the saved result under `wallVisualReview`. An identified place can reuse it from local history after Studio reopens. An unidentified place keeps it for the current session. Texture, color, mesh, or module placement changes require a new visual review. Collision-only changes use the separate avatar retest. An unrecorded visual inspection can still be reported with the release summary's existing `visual_reviewed` option.

## Retest changed wall kits

1. Select the asset Folder in Studio Edit Mode and ask `$studasset3d retest changed wall kits`. Use `preview_wall_retests` or `--preview-wall-retests`. The preview lists stale tests that can run, skips kits with current results, and lists missing tests or wall findings that need attention. Studio focuses the first runnable kit.
2. Show the numbered jobs and their reasons for retesting. After approval, keep the same Folder selected and run the approved jobs in order with `retest_wall_kit` or `--retest-wall-kit PREVIEW_ID JOB_NUMBER`. Use the exact Studio session ID. The tool checks the approved revision and the current seams and doorway before entering Play Mode.
3. Report the avatar result and the refreshed release summary. A recorded visual result remains current while the wall kit's appearance and module placement match. For unrecorded reviews, pass `visual_reviewed` through MCP or repeat `--visual-reviewed MODEL_PATH` in the CLI only for current kits whose visual review is complete.

## Verify a wall kit

- Original L layout. Expect two joints at 0 studs, aligned stud rows, and clear doorway collision.
- On a temporary copy, move the straight module 0.25 studs away along the joint axis. Expect a 0.25-stud gap at the Straight–Corner joint with a viewport marker. Reset the module.
- On the same test copy, place an anchored collidable blocker across the doorway's center. Expect the blocker name and a viewport marker, with both joints still passing. Remove the obstacle and the copy, then recheck the original.
- For assembly, preview a four-module route that includes a reversed corner and a doorway. Place a temporary obstruction inside the intended footprint and confirm assembly is refused. Remove the obstruction, assemble, and verify all three joints and the doorway. Undo once and confirm the new Model is gone.
