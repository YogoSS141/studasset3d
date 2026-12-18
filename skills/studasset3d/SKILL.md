---
name: studasset3d
description: Create, edit, inspect, and animate voxel pets, creatures, characters, props, and environments in Blender or Roblox Studio. Use for references, studded surfaces, and motion.
license: MIT
---

# studasset3d

Use `$studasset3d [asset brief]` in Codex or select **studasset3d** in OpenBot's skill picker. Treat the brief as asset requirements. This workflow uses Voxel for every new asset.

## Ask before building

For every invocation that creates a new asset, including a new model built alongside an existing one, ask both questions below in order and together in one message. Ask them again even when the brief or past conversation mentions those choices. Wait for the user to answer before building. For a redesign of an existing asset, ask only the unanswered setup questions. For a read-only inspection or a narrow repair, preserve the existing asset decisions and ask only for information needed for that task. Ask the questions and show their options **in English**, regardless of the chat language. In OpenBot, use the structured question tool when available.

1. **Where should I create the asset?**
   - **Roblox Studio (directly in the open place)**
   - **Blender (editable .blend file)**
2. **How should I handle the asset reference?**
   - **Use my reference** — use the image, sketch, or Roblox Studio model the user identifies. If none is accessible, request it before building.
   - **Generate a reference first** — create and show a [multi-view reference sheet in the standard layout](references/reference-sheet.md) from the brief before starting the 3D build. Use that sheet to guide the model.
   - **Build without a reference** — design from the user's brief without generating or searching for a subject reference or borrowing another asset's design.

If there is no subject in the brief, attachment, or conversation, ask what to create. If a choice conflicts with a specific constraint, clarify the conflict before building. Use the selected tool and the reference choice to plan the voxel geometry.

## Default style

Use **Voxel** for new builds in Roblox Studio and Blender. Shape the asset with grid-aligned blocks, stepped silhouettes, square edges, and solid color regions. Apply the [English voxel prompt](references/style-prompts.md#voxel) to the asset brief. A subject reference can guide the silhouette, pose, palette, and details. Build those features in voxel form.

## Use the selected tool

- **Roblox Studio** — Work in the intended open place in Edit mode. Reuse the intended place for routine asset checks. For an authorized portability test, open a separate unpublished place. If the target is missing, ask before launching Studio or opening a different place. Use native Parts or supported Studio modeling tools that can produce the selected silhouette. Read [the Studio builder](references/studio-builder.md) for stepped and block-based builds, and use its script if the asset fits an integer grid. For a custom mesh created in Studio, verify that the chosen method produces the intended editable asset and check whether the mesh persists in the place. If the available Studio tools cannot achieve the requested result, explain the limitation and ask before simplifying the design or switching to Blender. Confirm the target hierarchy, check name collisions, then verify the asset in Explorer and the viewport. If Studio is inaccessible and the user asks for a script, give the script and identify which checks still need to be run.
- **Blender** — Build in Blender and save an editable `.blend`. Read [the Blender route](references/blender-route.md) for geometry, materials, and verification. Export or import into Studio only when the user requests it. Verify each requested deliverable.

## Use the stud reference

Apply visible square studs to every new 3D asset in Blender and Roblox Studio, unless the user requests a smooth finish. Match the beveled square studs on the native Plastic Parts in Place5's PetAnimals collection when that reference is available. Use the [square stud atlas](assets/stud-normal-atlas.png) for a portable mesh finish. For inanimate assets and plants, apply evenly spaced square studs on every side: front, back, left, right, top, and underside. Fit complete studs wherever the face can support them. For living creatures and characters, apply studs to broad exposed upward surfaces such as crowns, ears, and backs. Keep eyes, mouths, and fine facial details smooth. On native Studio Parts, follow the [Studio surface pass](references/studio-builder.md#apply-and-check-studs). For Blender and imported meshes, follow the [Blender texture pass](references/blender-route.md#apply-and-check-stud-textures). Inspect the finish from a three-quarter angle in the destination app before delivery. For inanimate assets and plants, also inspect the opposite sides and underside.

For a VoxelPlesiosaurus-style comparison, read [the Studio example](references/voxel-plesiosaurus.md) when the user asks for that example or house style.

## Build and verify

For multi-asset briefs, use the [matched asset set workflow](references/asset-sets.md) to finish one representative prop first and check the set together.

When asked to inspect selected Blender meshes, such as `$studasset3d check the selected Blender meshes`, use the [Blender MCP inspection](references/blender-inspection.md) in Object Mode. Report measured size, origin, orientation, UVs, and normal-map packing. Use the smooth option only for an intentional smooth finish. Verify the authored front and visible stud coverage directly when the report calls for visual review.

Before exporting a requested GLB, or when asked for `$studasset3d check before GLB export`, run the [GLB preflight](references/blender-inspection.md#check-before-glb-export) on the intended export meshes. Compare evaluated triangles, used materials, and source image dimensions with the project's supplied limits. Check unique base-color artwork on `PaintUV` or the project's named paint UV map, and report the evaluated face indices for overlap or tight padding. Report measurements for any unspecified limits and resolve or report incomplete checks before continuing with the approved export.

When asked to check a Blender asset after importing it into Roblox Studio, such as `$studasset3d check the Blender import in Studio`, use the [paired import check](references/studio-import-check.md#compare-a-selected-rigid-mesh-over-mcp) for one rigid mesh. Confirm both selections and the intended studs per Blender unit. Report size, direction, pivot offset, and identifiable texture channels. For repeatable testing, use the [painted crate cases](references/studio-import-check.md#verify-a-painted-voxel-crate-round-trip).

For `$studasset3d record the GLB import source`, use the [GLB source capture](references/studio-import-check.md#track-the-source-file-during-import). Capture the exact file before opening the Importer. After the local import, select the new rigid Model containing all imported MeshParts and record the confirmed file and import settings. For an identified place, keep the saved place reference so later sessions can read local import history.

For `$studasset3d restore from GLB`, follow the [GLB recovery preview](references/studio-import-check.md#preview-restoring-a-local-glb). Select the original single-mesh Model and check the exact local file against its import history. Use the scale, pivot, and intended world front from the preview. If it reports **Settings not recorded**, confirm those three settings manually before proceeding. After approval, recheck the file and import it locally as a separate Model only while the preview passes.

For `$studasset3d verify the GLB restore`, use the [Studio restore check](references/studio-import-check.md#verify-the-restored-model-in-studio). Select both Models and compare the size, pivot offset, and world front. Use the original Model path and the intended world front from the preview. Review the paint and visible studs in the Studio viewport.

For `$studasset3d save the GLB restore baseline`, use the [saved restore measurements](references/studio-import-check.md#recheck-one-restored-model) with the original and restored Models selected. For `$studasset3d recheck the GLB restore`, select only the restored Model to compare it with the saved size, pivot offset, and intended world front. Report the current visual verdict separately.

For `$studasset3d record the GLB restore visual review`, use the [restore viewport review](references/studio-import-check.md#record-the-restored-models-appearance). Record the observed verdict for the restored Model after reviewing its paint and studs.

For `$studasset3d review the GLB textures in Studio`, use the [Studio viewport review](references/studio-import-check.md#review-textures-in-the-studio-viewport) after the paired check. Look at the painted details from the front and check stud coverage on the required faces. Report observations independently of the measured texture assignments.

For `$studasset3d record the GLB import visual review`, record the observed pass, fail, or pending result for the current single-mesh Model and include the reason when it failed. Use the latest viewport review for that Model. The [release summary](references/studio-asset-inspection.md#check-release-readiness) uses the recorded result while the reviewed revision and its Blender pairing remain current.

For `$studasset3d preview a GLB import orientation correction`, use the [orientation correction](references/studio-import-check.md#preview-an-import-orientation-correction) after verifying the observed local front in the paired check. Confirm the intended world direction and show the proposed turn. Apply the same preview only on request, then report the new comparison and any remaining material findings.

For an original Slate Wall Kit or another layout made from its imported modules, follow the [Slate wall kit workflow](references/studio-wall-kit.md). For `$studasset3d check wall kit`, check the selected Model with `check_wall_kit` or the Studio CLI's `--check-wall-kit`. Report named seams, stud-row alignment, and doorway clearance. Preview a new layout before placing it with the assembler.

For `$studasset3d verify wall kit restore`, follow the [multi-module GLB restore check](references/studio-wall-kit.md#verify-a-restore-from-glb). Compare the selected restored Model against a saved original layout and its recorded source GLB. Use an independently confirmed fingerprint in the baseline for an older restore without an import record. Report affected modules and seams. Review the visual finish and avatar traversal with their own checks when requested.

For `$studasset3d test wall traversal`, [walk the selected Slate wall kit in Play Mode](references/studio-wall-kit.md#test-avatar-traversal-in-play-mode). Report the avatar rig, the results in both directions at each straight wall and doorway, and any unexpected stop with its module and position. Confirm that Studio returned to Edit Mode.

For `$studasset3d review wall kit appearance`, follow the [Slate wall visual review](references/studio-wall-kit.md#record-a-visual-review). Inspect the current colors, stud coverage on all six sides, and seams in the Studio viewport. Record the observed result only for the focused revision. The release summary reuses it while the appearance and module placement match.

For `$studasset3d retest changed wall kits`, use the [wall retest preview](references/studio-wall-kit.md#retest-changed-wall-kits) on the selected asset Folder. Show the runnable jobs and any seam or doorway findings before asking for approval. Run the approved jobs from the same preview and report the refreshed release status. Confirm visual review only for the current revision you inspected.

For a Roblox Studio fence with connected sections, use the [modular kit and seam checks](references/studio-fence-kit.md).

For a fence described by an XZ path, preview the layout, check blocked bays or gate swings, and assemble it with the [grid fence workflow](references/studio-fence-grid.md). For outdoor walkway modules, use the [footpath workflow](references/studio-path-grid.md) to preview seams and level support, then recheck and install the layout as one undoable Studio action.

To check a selected assembled path, use the [flat grid check](references/studio-path-grid.md#check-a-placed-path-from-codex) or the [graded walkway check](references/studio-graded-walkway.md#check-an-assembled-graded-walkway-from-codex) over Studio MCP. Report affected seams, overhead obstructions, and exposed edges where applicable. Verify avatar travel in Play Mode when requested.

To replace one module of an assembled flat grid path, use the [module replacement preview](references/studio-path-grid.md#preview-a-single-module-replacement). Show the measured seam, headroom, overlap, and attachment results in the open Studio window. When asked whether an avatar can cross the replacement, run the [Play Mode traversal test](references/studio-path-grid.md#test-avatar-traversal-before-apply) from the passing preview. Apply the same passing preview as one Undo action after the user explicitly asks to apply.

For ramps, stair treads, and landings that join graded runs, use the [graded walkway workflow](references/studio-graded-walkway.md) to mark overhead clearance problems and preview optional guardrails along exposed elevated edges. Use the [graded Play Mode walk](references/studio-graded-walkway.md#test-avatar-traversal-in-play-mode) for a selected assembled route, one T-junction, or two T-junctions linked by a corridor. For `$studasset3d test T-junction traversal`, report the six directed trips by port name. For `$studasset3d test traversal between junctions`, report all twelve trips by landing and port. Group trips stopped by the same object and focus the Studio camera on the obstruction's Play Mode location.

For `$studasset3d test the alternate route between junctions`, use the same MCP tool with an authored [two-corridor walkway](references/studio-graded-walkway.md#test-an-alternate-corridor). Report which trips took the shortest corridor, succeeded via the alternate, or were blocked on both, along with the local trips and any incomplete attempts.

For `$studasset3d test the automatic gates`, use [the three gate scenarios](references/studio-graded-walkway.md#test-three-gate-scenarios) via `test_gate_scenarios` with the selected dual-corridor model and two prepared gate parts. Report the observed counts and any unexpected trips for each scenario, and confirm that Studio returned to Edit Mode and the gates retained their original positions.

1. Set scale, front, pivot, palette, and static or animated intent from the brief and project conventions. Check available reference views for silhouette and proportions. Preserve an existing rig, pivot, and scale when editing unless the user requests a change.
2. Block out the primary voxel forms in the selected tool. Run the [blockout review](references/voxel-blockout.md) before adding fine geometry, painted details, or studs. Correct the silhouette and proportions at this stage. Give editable components meaningful names. If motion is requested, set pivots and moving groups before detailing, then test the requested motion. For a Blender mesh with a brief that calls for a custom painted motif or surface artwork, follow the [optional UV color workflow](references/blender-route.md#apply-custom-color-with-uvs) after settling the geometry.
3. Before delivery, check the result against the voxel style and the chosen reference, when available. Measure dimensions and inspect visual seams, unintended intersections, orientation, floor contact, materials, and collision where relevant. For native Parts, distinguish shared faces from overlapping volumes. For studded assets, verify that the pattern is visible on the intended surfaces before delivery. Report the exact Studio path or editable file and any verification still pending. Keep uploads, publishing, and saves to the scope the user authorized.

For a general request to check the current Roblox Studio selection, such as `$studasset3d check my Studio selection`, use the [automatic selection check over Studio MCP](references/studio-asset-inspection.md#choose-the-check-from-the-studio-selection). An explicitly selected editable clip runs the paw-contact check in Play Mode and returns to Edit Mode. An assembled flat or graded walkway runs its placed path check. Other selected models run the structure and stud checks.

For a folder of Roblox Studio assets, such as `$studasset3d check this asset folder`, use the [folder check over Studio MCP](references/studio-asset-inspection.md#check-an-asset-folder). Report passed assets, measured issues, and any visual review or invalid results. When the user chooses a finding, use the latest scan to focus it in the open Studio window.

For a release readiness request, such as `$studasset3d check release readiness`, use the [release readiness summary](references/studio-asset-inspection.md#check-release-readiness). Report measured defects, incomplete checks, and the visible checks still pending. Include comparisons against Blender sources already paired in the open Studio session and the geometry and appearance results from saved GLB restore baselines. Use visual confirmations only for the current asset revision when the checks were completed.

For Slate wall kits, include the [current wall check and latest avatar test](references/studio-wall-kit.md#check-release-readiness). Report named seams and any doorway clearance concerns. For a restored kit, save a passing verification only when requested and include its `wallRestoreCheck` in the release summary. Report changed modules and affected seams when the saved result is stale. If avatar evidence is missing or stale, request a fresh walk before reporting the wall kit as ready. Confirm the current visual review as usual.

For graded walkways, include the latest current traversal or gate test and its date in the release summary. Saved places can reuse results from local history after reopening. If a test is missing or incomplete, or the tested walkway or gate configuration has changed, report that the walkway needs retesting.

For `$studasset3d retest changed walkways`, use the [changed-walkway retest preview](references/studio-asset-inspection.md#retest-changed-walkways). Show the grounds for each retest and any manual setup in the selected folder before asking for approval. After approval, run the approved jobs in order using the same preview and report their updated release summary.

To save a version baseline or compare a revision, such as `$studasset3d compare asset versions`, use the [Studio asset version workflow](references/studio-asset-inspection.md#compare-asset-versions). Save a new baseline JSON when requested. Compare dimensions, pivot, and attachment transforms against the same named reference part, and show changed attachment locations in Studio.

When the [optional StudAsset3D MCP server](references/studio-mcp-server.md) is connected, prefer its tools for selection checks and previews. Show the preview first. When the user explicitly requests the follow-up action, call `apply_stud_repair` or `export_asset_package` with the returned `studioId` and `previewId`. For export, include the intended absolute path to a new local `.rbxm` file. Otherwise use the matching CLI commands. Ask which place to use when several are connected and the intended place is unclear.

When the user asks specifically to inspect an asset's structure or studs, run the [selected asset check over Studio MCP](references/studio-asset-inspection.md#check-the-selection-from-codex). Use it before proposing any repair. Choose only the intended open place and report the returned model path, measured findings, and any manual review. For a requested repair over MCP, [preview the authored stud changes in the selected model](references/studio-stud-checker.md#preview-and-apply-from-codex). Show the proposed additions and adjustments. When the user asks to apply, use the active preview ID and recheck the stud grid after the repair.

For Roblox Studio build verification or an existing model inspection, use the [read-only asset inspector](references/studio-asset-inspection.md). Check the visible stud finish with the [Studio stud checker](references/studio-stud-checker.md) and test any required Play Mode behavior separately. For a requested repair to a declared authored grid, inspect the selected model in Asset QA, preview the proposed corrections, then apply and verify them as one Undo action. For repeatable walkway and paw-contact tests, run the [Studio QA panel](references/studio-qa-arena.md#run-the-arena-checks-from-a-studio-panel) or use the arena directly.

For a model the user wants to reuse in another place, prepare a [portable Studio asset package](references/studio-asset-package.md). For a selected model, use the [MCP package preview](references/studio-asset-package.md#preview-and-export-from-codex) to show the suggested filename, parts, joints, attachments, editable clips, and any hosted asset links. When the user requests export, write the verified package to the intended local `.rbxm` path. Reimport the local model file and check its studs, connections, and editable clips as applicable.

For `$studasset3d check package portability`, show where each mesh and texture component is stored. If the package depends on links, follow the [local GLB backup check](references/studio-asset-package.md#check-package-portability) for the matching Blender export.

For `$studasset3d export release-ready assets`, use the [folder release export](references/studio-asset-package.md#export-a-release-folder). Confirm visual checks for the current asset revisions, then show the proposed filenames and skipped assets from the selected folder. After the user approves, export the preview to its exact local directory and report the verified files.

For `$studasset3d import release packages`, use the [release import preview](references/studio-asset-package.md#import-release-packages-from-codex) with the local `.rbxm` paths and the destination Folder selected in Studio. Show the verified models, name conflicts, and hosted dependencies. After the user approves, import the verified copies, then review studs and connection points directly in the destination place.

For `$studasset3d lower the model to the floor` on one imported mesh, use the [floor placement preview](references/studio-floor-repair.md#preview-and-lower-an-imported-mesh). For a numbered mesh floor-gap finding, [open its linked placement preview](references/studio-floor-repair.md#open-a-placement-preview-from-a-release-finding) from the current folder scan. Show the support and drop distance. Apply that preview after approval and verify contact. For a placement from a numbered folder finding, report the refreshed release summary and any remaining findings. The same guide covers manual placement for native models.

For `$studasset3d test the floor placement workflow`, run the [placement regression](references/studio-floor-repair.md#run-the-placement-regression) on temporary copies of the selected imported model. Report the preview, obstruction, gaps, Undo, and cleanup results.

When changing the Studio inspector, follow the [inspector verification procedure](references/studio-asset-inspection.md#verify-changes-to-the-inspector).

For maintenance, use the [skill checks](references/skill-checks.md) to verify the setup questions, repair scope, and fallback for agents without Studio access. In Studio, use [Run Release Checks](references/studio-qa-arena.md#run-the-arena-checks-from-a-studio-panel) to run the stud, walkway, and paw-contact fixtures together.

## Animation

For requested animation, follow the [animation workflow and examples](references/animation.md) and skip the opt-in. For animal animation, including revisions, read the [animal motion gallery](references/animal-motion-gallery.md) before choosing the idle, locomotion, transitions, and turns. Clarify the intended motion only when the brief leaves it open. For a compatible Studio rig, use the [reusable animal motion templates](references/animal-motion-templates.md) to start a walk, hop, sideways gait, or segmented motion. Use the [Play Mode motion checker](references/animal-motion-checker.md) for planted contacts and head-to-tail turn timing. For an unrigged grouped rabbit or crab, use the [Studio animal rig builder](references/studio-animal-rig.md) to preview and adjust joints before creating an editable Motor6D rig. For a moving destination on level ground, use the [animal motion controller](references/studio-animal-motion-controller.md). For a ground-following animal that climbs a supported slope or needs to detour around an obstacle, use the [terrain motion workflow](references/studio-animal-terrain.md).

For slipping paws on turns, use [planted paw locking](references/studio-paw-lock.md) and compare each planted window against the uncorrected gait.

When asked to check the selected animal animation, use the [selected clip check over Studio MCP](references/animal-motion-checker.md#check-the-selected-clip-from-codex). Report which planted foot moved, when it crossed the tolerance, and how far it moved. Use the runtime motion checker for controller-driven animation.

For a shared NPC, use the [multiplayer motion workflow](references/studio-multiplayer-npc.md). For two animals passing, three animals queueing at one bay, or four animals using two bays on an authored narrow route, use the [passing bay workflow](references/studio-animal-passing.md). For other gaits, use the [bulldog turn and rabbit landing checks](references/studio-gait-cases.md) inside the Studio QA panel or with the supplied procedural fixtures.

After finishing and verifying a new asset, show or summarize the result.

Deliver new inanimate assets, such as props and environment pieces, static by default. Skip the optional animation question for them. For newly built living assets, including plants, ask the question below if the user has left the animation choice open. A plant remains a living asset when standing still. Report the stud coverage separately from the choice to animate it.

Ask **in English** as a separate follow-up. In OpenBot, use the structured question tool when available.

**Would you like me to add animations to the asset I just created?**

- **Yes, add animations**
- **No, keep the asset static**

Wait for the answer before adding optional motion. If the user says yes, follow the animation workflow above. Skip this follow-up for inspections, repairs, and edits that do not create a new asset.

See [Roblox artist onboarding](https://create.roblox.com/docs/onboarding/artists) for platform guidance.
