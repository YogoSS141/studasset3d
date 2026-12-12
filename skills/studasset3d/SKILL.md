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

For a Roblox Studio fence with connected sections, use the [modular kit and seam checks](references/studio-fence-kit.md).

For a fence described by an XZ path, preview the layout, check blocked bays or gate swings, and assemble it with the [grid fence workflow](references/studio-fence-grid.md). For outdoor walkway modules, use the [footpath workflow](references/studio-path-grid.md) to preview seams and level support, then recheck and install the layout as one undoable Studio action.

To check a selected assembled grid path, run the [placed path check over Studio MCP](references/studio-path-grid.md#check-a-placed-path-from-codex). Report the affected seams and overhead obstructions, then verify avatar travel in Play Mode when requested.

For ramps, stair treads, and landings that join graded runs, use the [graded walkway workflow](references/studio-graded-walkway.md) to mark overhead clearance problems. Preview optional guardrails along exposed elevated edges, then test each connected route with the intended avatar.

1. Set scale, front, pivot, palette, and static or animated intent from the brief and project conventions. Check available reference views for silhouette and proportions. Preserve an existing rig, pivot, and scale when editing unless the user requests a change.
2. Block the silhouette first. Check front, side, and three-quarter views before detailing. Give editable components meaningful names. If motion is requested, set pivots and moving groups before detailing, then test the requested motion.
3. Before delivery, check the result against the voxel style and the chosen reference, when available. Measure dimensions and inspect visual seams, unintended intersections, orientation, floor contact, materials, and collision where relevant. For native Parts, distinguish shared faces from overlapping volumes. For studded assets, verify that the pattern is visible on the intended surfaces before delivery. Report the exact Studio path or editable file and any verification still pending. Keep uploads, publishing, and saves to the scope the user authorized.

When the user asks Codex to check the currently selected Roblox Studio asset, run the [selected asset check over Studio MCP](references/studio-asset-inspection.md#check-the-selection-from-codex). Use it before proposing any repair. Choose only the intended open place and report the returned model path, measured findings, and any manual review. For a requested repair over MCP, [preview the authored stud changes in the selected model](references/studio-stud-checker.md#preview-and-apply-from-codex). Show the proposed additions and adjustments. When the user asks to apply, use the active preview ID and recheck the stud grid after the repair.

For Roblox Studio build verification or an existing model inspection, use the [read-only asset inspector](references/studio-asset-inspection.md). Check the visible stud finish with the [Studio stud checker](references/studio-stud-checker.md) and test any required Play Mode behavior separately. For a requested repair to a declared authored grid, inspect the selected model in Asset QA, preview the proposed corrections, then apply and verify them as one Undo action. For repeatable walkway and paw-contact tests, run the [Studio QA panel](references/studio-qa-arena.md#run-the-arena-checks-from-a-studio-panel) or use the arena directly.

For a model the user wants to reuse in another place, prepare a [portable Studio asset package](references/studio-asset-package.md). For a selected model, use the [MCP package preview](references/studio-asset-package.md#preview-and-export-from-codex) to show the suggested filename, parts, joints, attachments, editable clips, and any hosted asset links. When the user requests export, write the verified package to the intended local `.rbxm` path. Reimport the local model file and check its studs, connections, and editable clips as applicable.

For a requested vertical placement repair on a flat Studio support, follow the [floor placement workflow](references/studio-floor-repair.md).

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
