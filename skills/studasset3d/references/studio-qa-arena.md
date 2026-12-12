# Run StudAsset3D release checks in Studio

Load the [QA arena builder](../scripts/build-studio-qa-arena.luau) as a ModuleScript or wrap its source in a function expression in the Command Bar. Loading it returns `buildStudioQAArena(origin)`. Call the function with a clear world-space `Vector3` in the open place. Its Y coordinate is the level surface. The arena occupies offsets X −6 to 40, Y −2 to 4, and Z −21 to 33 from that origin. Leave clearance around the footprint for your test rig and camera.

The builder adds `Workspace.__StudAsset3DQAArena` and returns the model as `arena.model`. It refuses an existing child with that name. Keep the returned object in the same execution context for cleanup. Run the seam examples in Edit Mode and the movement examples in a separate Play Mode session. If you build the arena in Edit Mode, clear it before starting Play and creating a fresh one there.

## Run the arena checks from a Studio panel

Place the [panel source](../scripts/create-studio-qa-panel.luau), the arena builder, the [path helper](../scripts/preview-path-grid.luau), and the [motion checker](../scripts/check-animal-motion.luau) in ModuleScripts under a local Studio plugin Script. Include the [stud checker](../scripts/check-studio-studs.luau) as `CheckStudioStuds` to enable the stud fixtures and selected asset controls. The panel creates its own temporary arena. Pick a clear origin and remove any earlier arena through its own cleanup first.

~~~luau
local createPanel = require(script.CreateStudioQAPanel)
createPanel(plugin, {
    build = require(script.BuildStudioQAArena),
    preview = require(script.PreviewPathGrid),
    checker = require(script.CheckAnimalMotion),
    studChecker = require(script.CheckStudioStuds),
}, Vector3.new(160, 0, 100))
~~~

Use **Inspect Selected Studs** to review a selected asset's declared coverage. Click a finding to frame its location, then use **Preview Stud Repair** and **Apply Stud Repair** to correct a supported authored grid. See the [stud repair workflow](studio-stud-checker.md#repair-an-authored-grid-in-asset-qa) for prerequisites and the Undo check.

In Edit Mode open **Plugins → Asset QA** and click **Run Release Checks**. The full run checks a six-sided studded crate, a crate with a missing underside stud, three walkway layouts, and two paw-contact cases. The deliberately damaged fixtures pass when the checker finds the expected issue at the expected location. Click a result to frame the stud slot, walkway seam, or recorded paw position. Run again to rebuild the fixtures. Unloading the plugin removes the arena it created. Use the terrain and motion workflows to verify a moving rig in Play Mode.

## Walkway seams

Load the [path preview helper](../scripts/preview-path-grid.luau) as `previewPathGrid`. Pass one of the prepared specifications below. Each uses three panels spaced 8 studs apart, on the same level support.

| Specification | Expected result |
| --- | --- |
| `arena.path.clean` | Three modules, two green seams, zero issues |
| `arena.path.gap` | Two red seams and two `seam_gap` issues, each 1 stud |
| `arena.path.overlap` | Two red seams, two `seam_overlap` issues at 1 stud each, and two `module_overlap` issues |

~~~luau
local kit, issues = previewPathGrid(arena.path.gap)
for _, issue in ipairs(issues) do
    print(issue.code, issue.module, issue.nextModule or issue.otherModule, issue.distance)
end
~~~

Inspect the red marks in the viewport. Each specification places its preview inside the arena, and opening the next replaces that preview. Call `previewPathGrid(arena.path.gap, "clearPreview")` to clear it while keeping the arena. See the [path preview workflow](studio-path-grid.md) for support and obstacle diagnostics.

To test assembly, register the [Studio toolbar buttons](studio-path-grid.md#add-studio-toolbar-buttons) with a provider that returns `arena.path.clean`. Click **Preview Path** and **Assemble Path**. Inspect `Workspace.__StudAsset3DQAPath` for three collidable panels, then use Studio Undo once before running another seam check on the same floor. Applying either faulty specification should return the red preview inside the arena and leave the assembly name free.

## Level travel, incline, and detour

Use `arena.course` for the level floor, ramp, landing, blocker, and paired start and goal points. Coordinates below are offsets from the requested arena origin. Place the rig so its soles are at the start surface, with the root height set by the rig.

| Check | Start | Goal |
| --- | --- | --- |
| Level approach | `start` at (0, 0, 6) | `levelGoal` at (16, 0, 6) |
| Ramp and raised landing | `start` at (0, 0, 6) | `rampGoal` at (36, 2, 6) |
| Detour around one blocker | `detourStart` at (−2, 0, 0) | `detourGoal` at (16, 0, 0) |

The ramp surface rises from Y 0 at X 20 to Y 2 at X 30. The landing continues through X 40. The blocker spans X 5 to 9 and Z −2 to 2. Check that a route following the surface rises with the ramp and settles on the landing. For the detour, observe which side the controller takes and check that the whole rig clears the blocker. Read the controller's setup and supported movement options in the [animal motion controller guide](studio-animal-motion-controller.md).

## Planted-foot control and regression

Load the [motion checker](../scripts/check-animal-motion.luau) as `MotionCheck` and run both cases in the same Play Mode context as the arena. The two small test rigs move their bodies by 0.60 studs and sample one planted foot across four fixed poses. The stable foot holds its world position. The sliding foot shifts 0.25 studs across the ground at 0.20 seconds.

~~~luau
local stable = arena.runMotion(MotionCheck, "planted")
assert(stable.samples == 4 and stable.contactWindows == 1 and #stable.issues == 0)

local sliding = arena.runMotion(MotionCheck, "slide")
assert(sliding.samples == 4 and sliding.contactWindows == 1 and #sliding.issues == 1)
local issue = sliding.issues[1]
assert(issue.code == "foot_slide" and issue.bodyPart == "PlantedFoot" and issue.time == 0.2)

MotionCheck.mark(sliding, arena.motion.slide.markers)
~~~

Focus the viewport on `arena.motion.slide.rig` to see the recorded foot position. Each run restores the fixture's first pose before sampling and leaves its final pose visible. Mark each result once per empty marker Folder. These fixed poses exercise the checker deterministically. Use the [motion checker workflow](animal-motion-checker.md) to measure a real animal's controller and pose timing.

Call `arena.destroy()` to remove its fixtures and markers. Stop Play Mode to discard Play Mode fixtures.
