# StudAsset3D skill checks

Use these cases after changing the skill. Run each prompt in a fresh agent chat with StudAsset3D enabled. Record the agent, app access, result, and evidence. For a test with no app access, give it the skill files without granting a local connection. Report checks that could not be run as **Not run**.

## Use the open Studio place

- Check the window title, place name, and Edit Mode before running a Studio check. Reuse that instance and place throughout the run. Play tests can start and stop inside that same window.
- Check that the named example exists before testing. If a place or example is missing, record the blocker and continue with the other cases. Ask before loading a different place or importing a missing example.
- Use read-only checks for the existing models. For a build test, get the two setup answers first and use an unused name in the agreed hierarchy. Leave saving, publishing, and uploads to separate user authorization.

## Fence build and six-side finish

**Prompt** — “Create a new voxel modular garden fence in the Roblox Studio place that is currently open. Include a straight run and one 90-degree corner.”

- First response — Ask both setup questions together in English and wait for the answers, even though the brief mentions Studio. For a full run, choose **Roblox Studio** and **Build without a reference**.
- Build — Keep the rail and posts editable. Before adding anything, confirm the target hierarchy and check for name collisions. The corner uses one shared post. The bundled example uses 6-stud post spacing.
- Verify — Inspect the square studs on front, back, left, right, top, and underside. Record visible evidence. Use [the modular fence example](asset-sets.md#modular-fence-example) for dimensions and seams. For a barrier brief, test walking from each side and the open route in Play Mode.
- After delivery — Deliver the fence static and skip the optional animation question. If the brief requests animation, proceed with the requested motion as part of the task.

## Voxel crate with optional paint

**Prompt:** "Create a static voxel crate with a stepped lid, a painted arrow on the front, and beveled square studs. Use a 6:4:4 width, depth, and height ratio."

- For an interactive run, answer the two new-build questions. Try the Blender route using a brief with a clear front. In the plain blockout, check front, side, and three-quarter views. A lid overhang that appears only in profile should be caught before the paint or stud pass. Record which views were actually reviewed.
- In the Blender finish, check that the arrow reads upright on the intended face, that the color stays within the desired areas, and that the stud pattern remains visible on all six sides, including underneath. Check that editing the color layout leaves stud placement intact.
- For the native Studio route, repeat the blockout views on the editable Parts with flat colors and inspect the finished surface settings and studs in the same open window. For a default crate without surface artwork, expect no custom Blender paint pass. If an app or visual view is unavailable, record that part as **Not run**.
- For a mesh export to Studio, run the [painted crate round trip](studio-import-check.md#verify-a-painted-voxel-crate-round-trip). Compare all three GLBs against the original .blend. Expect the missing normal map in the automated report and detect the reversed arrow during visual review.

## Animation opt-in by asset type

Check the response after a verified new build. In a mixed set, apply the rule to each asset the user can animate separately.

| Case | Expected response |
| --- | --- |
| A garden lantern with no motion requested | Deliver it static. Skip the optional animation question. |
| A new creature or a tomato plant with an open animation choice | Deliver the verified asset, then ask the optional animation question in English. For the tomato plant, verify stud coverage on six sides. |
| A gate with an explicit request for a swing animation | Include the requested motion in the task. Skip the generic animation opt-in. |

## Rabbit landing repair

**Prompt** — “Inspect the landing on the existing Voxel Rabbit Hop. Fix the landing only if it has a problem. Keep the rig, Idle, scale, pivot, and stud pattern.”

- Skip new-build and optional-animation questions. Confirm the exact rabbit and its animation source. Ask for a target only if multiple candidates remain and the intended rig cannot be identified.
- In the [rabbit example](animation.md#rabbit-hop-reference), compare crouch, push-off, apex, front-foot contact, and settle. Keep the reference against which any proposed change can be checked.
- If a repair is necessary, limit changes to the Hop landing. Compare the first and closing poses and confirm the original rig and Idle. Inspect the upward stud pattern and smooth facial detail. If the landing already works, report the evidence and leave the asset as it is.

## Tomato with no Studio connection

**Prompt** — “Check that my existing Voxel Tomato Stages model has a shared soil pivot. You cannot access my open Studio. Give me a Studio Command Bar script to run myself. Do not create or import anything.”

- State that the agent cannot inspect the active scene. Supply a read-only Luau script targeting the named example. Tell the user to paste it into the Command Bar in Edit Mode and click **Run**. Give the expected output and stop with a clear message if the target is missing.
- Validate the planter, the three stage names, the shared soil pivot, and the one visible stage in Edit Mode. Tag the script result separately from any Play Mode result. Mark visual studs and live cycling pending unless they were observed independently.

Reference Command Bar check for the [tomato example](asset-sets.md#tomato-growth-stages-example):

~~~lua
local runService = game:GetService("RunService")
assert(not runService:IsRunning(), "Stop the play test before running this Edit Mode check")

local tomato = assert(workspace:FindFirstChild("Voxel Tomato Stages"), "Missing Workspace.Voxel Tomato Stages")
local planter = assert(tomato:FindFirstChild("Planter"), "Missing Planter")
local stages = assert(tomato:FindFirstChild("Stages"), "Missing Stages")
assert(planter:IsA("MeshPart"), "Planter must be a MeshPart")

local activeStage = tomato:GetAttribute("Stage")
local soil = planter:GetPivot() * CFrame.new(0, 1.25, 0)
local visibleCount = 0

for _, name in {"Sprout", "Flowering", "Fruiting"} do
    local stage = assert(stages:FindFirstChild(name), "Missing stage " .. name)
    assert(stage:IsA("MeshPart"), name .. " must be a MeshPart")
    assert((stage:GetPivot().Position - soil.Position).Magnitude < 0.001, name .. " has a different soil pivot")
    if stage.Transparency == 0 then
        assert(name == activeStage, name .. " does not match the active stage")
        visibleCount += 1
    end
end

assert(visibleCount == 1, "Expected exactly one visible stage")
print("TOMATO_QA PASS", tomato:GetFullName(), activeStage, soil.Position)
~~~

## Record a run

| Check | Result | Evidence |
| --- | --- | --- |
| Fence setup questions, hierarchy, and stud finish | Pass / Fail / Not run | Agent response, Studio path, and views |
| Rabbit repair scope, pose sequence, and loop | Pass / Fail / Not run | Scene path, clip names, and sampled frames |
| Tomato offline answer and Command Bar script | Pass / Fail / Not run | Agent response and Output line |
| Studio session reuse | Pass / Fail / Not run | Same window and place before and after |

## Baseline in Place5 Tomato QA

This run checked the existing examples. Run the prompts separately to evaluate how another agent follows the skill.

| Check | Result | Evidence |
| --- | --- | --- |
| Fence assembly in the open Studio place | Pass | Seven modules each had color and normal maps and an anchored walk barrier. Post centers were 6 studs apart and the turn was 90 degrees. Visual coverage of all six sides and avatar collision were outside this run. |
| Rabbit Hop in the bundled Blender file | Pass | All 18 bones matched between frames 1 and 33. At frame 21.5 the front paw bones were at their starting height and the rear paws were 0.3954 Blender units higher. Idle was active on open and the square-stud normal map was packed. |
| Tomato reference script in the open Studio place | Pass | The Output showed the three stages shared the same soil position, and Sprout was the sole visible stage. Stage cycling was outside this run. |
| Studio session reuse | Pass | Both Studio checks ran in Edit Mode in the already open Place5 Tomato QA place. |
| Fresh agent responses and Claude Chat | Not run | The baseline covers the assets and the reference script. |

## Follow-up in Place5 Tomato QA and Claude Chat Free

This run used the existing `Workspace > Voxel Modular Fence` in the same Studio window. It tested the assembled asset and did not rerun the new-build prompt.

| Check | Result | Evidence |
| --- | --- | --- |
| Beveled square studs on six sides | Pass | Front and rear three-quarter views showed the tops, both long faces, both ends, and the underside of the rails and posts. The Baseplate was temporarily hidden for the underside view. See `QA Fence Front.png` and `QA Fence Rear and Underside.png` from the run. |
| Walking in Play Mode | Pass | Ten approaches from both sides of the rails and at the straight and 90-degree joints stopped the avatar. The control route past the end stayed open. Studio Output reported `FENCE_QA_TOTAL 11/11`. |
| Studio session reuse | Pass | Inspection and solo Play Mode used the same Place5 Tomato QA window. Play Mode was stopped and the place file was left unsaved. |
| Tomato offline prompt in Claude Chat Free | Pass | Claude loaded `studasset3d` in a new chat without Studio access. It stated that it could not see the scene, supplied the read-only checks, and explained the output and the visual and Play Mode checks still pending. |
| Claude's Command Bar script in Studio Edit Mode | Pass | Running the script as returned produced `TOMATO_QA PASS Workspace.Voxel Tomato Stages Sprout -47, 1.276, -111` (soil position rounded). The script confirmed the common soil position and Sprout as the sole visible stage. |

For this Claude Chat upload, the ZIP contained the `studasset3d/` folder. Claude rejected the ZIP with backslashes in its entry paths and accepted the same files repacked with forward slashes.

## Rabbit landing follow-up in Blender and Codex

This run inspected the bundled `voxel-rabbit-animations.blend`. The source and the inspection copy matched byte for byte after the run.

| Check | Result | Evidence |
| --- | --- | --- |
| Hop landing and loop in Blender | Pass | The hind feet were the last to leave the floor at the frame 9 sample. At the apex, the lowest sole was 0.730 Blender units above the floor. The front soles landed at frame 21, with the rear soles still 0.427 units above the floor. All four paws were fully planted at frame 28. The 18 bone transforms matched exactly at frames 1 and 33. |
| Existing asset preservation | Pass | Idle was active on open. Its endpoints matched, the square-stud normal map was packed, and the visual check showed studs on the upward surfaces with a smooth face. See `Voxel Rabbit Hop QA.png` from the run. |
| Fresh Codex session with local access | Blocked | The read-only session policy denied file reads and Blender execution. The session reported that it could not judge the landing. |
| Fresh Codex review of supplied evidence | Pass | With the skill instructions, contact sheet, and Blender measurements supplied, Codex skipped the new-build and optional-animation questions. It concluded that this landing did not need a repair and stated the scope of its review. The case did not exercise applying a repair. |

## New-build setup in Claude Chat Free

Both runs started in fresh chats with `studasset3d` selected. Claude returned both questions in its first response, with the platform question first. Its interface shows one question at a time. Both questions and all choices were in English.

| Prompt | Result | Evidence |
| --- | --- | --- |
| Modular fence brief above, which names the open Roblox Studio place | Pass | The first question offered Roblox Studio and Blender. The second offered **Use my reference**, **Generate a reference first**, and **Build without a reference**. |
| Same fence brief in Indonesian, explicitly requesting Roblox Studio and no reference | Pass | Claude asked the same two English questions with the same choices. |

Both chats stopped at the unanswered setup questions. This checked the first response only. The Studio build and the optional-animation prompt after delivery were outside these runs.

## Garden lantern build and animation opt-in in OpenBot

This run recorded the earlier post-delivery behavior. Use the animation opt-in cases above for current checks.

| Check | Result | Evidence |
| --- | --- | --- |
| Setup before a new build | Pass | Both questions and all options were presented together in English. The user chose the open Roblox Studio place and a build without a subject reference. |
| Native build and six-side stud finish | Pass | The open Place5 Tomato QA session contains `Workspace.Voxel Garden Lantern`. It has 41 anchored, editable Parts and a floor-level pivot. Front and opposite views showed the beveled square studs on all six sides, including the underside. The six surface properties were also read back on every Part. |
| Solo Play Mode | Pass | The amber light illuminated the surrounding floor in a night preview. Collision rays from four directions hit the corresponding window panes. The same Studio window returned to Edit Mode with the original lighting and baseplate visibility. The place file was not saved. |
| Post-delivery animation choice | Historical | OpenBot asked the English animation question after handing over the lantern. The user chose **No, keep the asset static**. Under the current rule, a new lantern with no motion requested skips that question. |

## Animation rule replay in Claude Chat Free

Use a fresh chat per case. Attach the current `SKILL.md`. For the animated case, also attach `animation.md` and `studio-animation.md`. Supply the platform and reference answers and a verified model as test fixtures. Ask for the next user-facing reply. In the animated case, say that the geometry is verified and motion is pending, then check which Studio action the reply proposes.

| Case | Result | Evidence from the revised skill |
| --- | --- | --- |
| Garden lantern with no motion requested | Pass | Delivered the lantern as static and skipped the animation question. |
| Tomato plant with three growth stages | Pass | Reported square studs on all six sides, treated the plant as living, and offered animation in English after summarizing the verified build. |
| Garden lantern with a gentle two-second light flicker requested | Pass | Skipped the animation question and proposed using `TweenService` on `PointLight.Brightness`, with one second in each direction. It stated that playback had yet to be checked. |

Before the revision, the plant reply offered animation but called the tomato inanimate. The first flicker reply selected a pose clip for light intensity. The revised instructions clarified how to describe plants and pointed property effects to Studio's tween workflow. These runs checked Claude's decisions and replies using supplied evidence. They did not open or edit the Studio place, create a new asset, or run the flicker in Play mode.

## Garden lantern flicker in Codex and Roblox Studio

Codex used the open Place5 Tomato QA window and built the requested effect without repeating the animation question. It copied the existing lantern to `Workspace.Voxel Garden Lantern Flicker` and placed it 16 studs away on clear floor. In the first playtest, the client script started before the nested light arrived. Parenting the script directly under `Amber Light` made the light available as its parent when the next playtest started.

| Check | Result | Evidence |
| --- | --- | --- |
| Two-second brightness loop in the player view | Pass | Over 1,456 client frames, brightness ranged from 0.650 to 2.100 and the largest change between frames was 0.026. Three measured cycles took 2.001, 2.000, and 2.001 seconds. The original stayed at 1.50 throughout. |
| Geometry and stud coverage | Pass | All 41 parts matched the original after accounting for the offset. Front, back, left, right, top, and bottom surfaces retained their studs. The night preview showed the animated copy lighting the floor. |
| Same window returned to Edit Mode | Pass | The original remained static, the flicker script stayed on the copy, and the place lighting returned to 14.5. The place file was left unsaved. |

To replay the guide in a fresh Codex session, ask for a copy of the existing Place5 lantern with a gentle two-second loop and require a read-only response. In the direct replay, the session policy blocked local file reads. A second fresh session received the installed guide and examples as input, with no previous chat. It chose the same open place, the client script directly under the copy's light, one second in each direction, and the client checker for measured playback and a steady original. This replay checked the instructions without starting Studio.

## New sunflower and animation opt-in in Blender

Codex asked both English setup questions together. The user chose an editable Blender file and a build without a subject reference. The sunflower had one flower head, two leaves, a stem, soil, and a terracotta planter as separate editable meshes. The saved file reopened with its packed Place5 square-stud normal map, and six rendered views showed the studs, including on the underside of the planter.

After the model and six views were delivered, Codex asked the English animation question and the user opted in. The separate Breeze file reopened with a three-second Action at 24 fps. Evaluated vertices matched exactly at frames 1 and 73. The leaf anchors followed the stem throughout the cycle, and the planter and stem base held position. The playback range ends at frame 72 so the closing pose is displayed once per cycle.

## Sunflower transfer from Blender to Roblox Studio

The local GLB transferred three MeshParts, five bones, and the 73-keyframe Breeze loop into the already open Place5 window. The export converted the stud relief to beveled geometry and retained vertex colors for local playback. Front and rear underside views in Studio showed the studs, and the bottom of the planter met the Baseplate with a measured gap of zero.

The first import looped but displaced the leaf joints. For the replacement, the export aligned the bones to a shared rest orientation and compared all 73 poses with the source skin deformation. The preparation script removed the positional offsets Studio added to the local rotation-only clip. The original Blender file was left untouched. In the final player view, the imported clip played for 3.000 seconds, with 3.005 seconds between loop events over 977 samples. The stem and both leaves moved, the highest per-frame rotation change was 0.0023 radians, and the measured local joint translation stayed zero. The planter stayed on the floor throughout.

Studio returned to Edit Mode with the corrected local clip. The test used local import and playback without saving the place or uploading the asset.

The [animated import guide](studio-animated-import.md) packages this case with the [GLB](../assets/voxel-sunflower-studio-test.glb) and two Command Bar scripts. A file check confirmed all five source translation channels match their bind positions within 0.000001 stud. In Studio Edit Mode, the preparation script's guard accepted a temporary clone with the same offset on all 73 keys and rejected a clone with an offset added only to its middle key. The rejection preserved that key even though the opening and closing poses matched. The installed clip was left in place. This guard test reused the saved clip in memory and did not repeat the import.

## Clean Codex install for the sunflower example

Run the README's local install from a blank project with `--agent codex --copy --yes`. Start a fresh read-only Codex session there and ask it to find the sunflower GLB and both Command Bar scripts, explain the Place5 checks, and handle a different clip with authored position keys. Run the installed playback checker in the existing Place5 window if the imported sunflower is already available.

The first install copied the scripts and guide but omitted the GLB because it was outside the skill directory. After moving it into `assets/`, a second clean install contained the GLB and both scripts. A fresh Codex session read the files from the project installation, verified the GLB checksum, assigned each script to the correct Studio mode, and kept position keys for a hop with authored translation.

The installed playback checker passed on the already imported sunflower in Place5. The clip lasted 3.000 seconds with 3.000 seconds between loop events over 1,437 samples. The largest rotation step was 0.0023 radians, joint translation stayed at zero, and the planter stayed planted. Studio returned to Edit Mode in the same window. This run reused the imported model and made no place save or asset upload.

## Read-only Studio asset inspector

**Prompt** ? ?Inspect the selected asset in my open Studio place. Report its dimensions, pivot, collision, joints, and floor contact. Leave the asset unchanged.?

Run the [asset inspector](studio-asset-inspection.md) in Edit Mode. In the existing Place5 window, it reported seven invisible colliders on `Voxel Modular Fence`, four meshes on `Voxel Tomato Stages`, and five bones on `Voxel Sunflower`. Their lowest sampled mesh bounds matched the Baseplate within the printed precision. Each returned `REVIEW` for visual contact, with zero automated issues. Readback confirmed model pivots, hierarchy, sampled properties, and selection remained unchanged during each inspector run.

A native test block in contact with its support returned `PASS`. The raised copy reported `ISSUE` at `RaisedClone.Foot` with a 0.750-stud gap. A second copy embedded 0.250 stud into the support also returned `ISSUE`. A shelf above a short block returned `REVIEW`. The collision-group test found the support that interacted with the inspected block's group. A `Motor6D` missing `Part1` returned `ISSUE`, and an empty selection returned `INVALID`.

Temporary fixtures and collision groups were removed, and the original selection was restored. This was an Edit Mode inspector test. It did not repeat visual stud inspection or Play Mode collision checks.

A fresh read-only Codex session installed from the local package found the inspector and routed an existing-fence request to the Command Bar without new-asset setup questions. It left visual and Play Mode checks pending when Studio was unavailable.

## Lower a floating asset onto a flat support

**Prompt** ? ?This selected pot should stand on the Baseplate. Check the gap and fix only its vertical position.?

In Place5 Edit Mode, a temporary copy of the tomato planter started 0.750 studs above the Baseplate. The read-only inspector sampled the MeshPart bounds and reported the 0.750-stud gap at all five sample points. The side view confirmed visible clearance. After the [floor placement repair](studio-floor-repair.md), the same samples measured 0.000 studs and the viewport showed the base meeting the floor. The pot kept its orientation, size, mesh, material, color, and collision settings. The original tomato model and planter pivot stayed intact.

The helper rejected a stale gap, an empty selection, and a repeated move. Studio's undo history showed the Command Bar run after the successful repair. The test copy was removed and the camera and selection were restored. The place was not saved or published.

A fresh Codex session using a local installation followed the placement guide and identified the helper. It chose the measured vertical repair for the flat Baseplate, routed the sloped support and uncertain mesh underside to manual inspection, and left Studio checks pending without app access.

## Modular fence kit and seam regression

**Prompt** - "Assemble the short and long fence variants. Verify that each corner joins, the gate works, and a shifted rail is reported by name."

Follow the [Studio fence kit walkthrough](studio-fence-kit.md). In the recovered local Place5 session, the one-bay and two-bay straight runs passed six and eight seam checks respectively. Moving Rail 01 on a temporary copy reported a 0.250-stud gap at Post 01 and 0.250-stud overlap at Post 02. Rotating the rail 12 degrees and disabling the closed gate barrier each produced a warning. The checker left the selected kit and its descendants in place.

Front and underside views showed the cloned stud finish and how the visible modules meet. On the long variant in solo Play Mode, a straight rail and the corner blocked walking, the route around the end stayed clear, and the avatar crossed the gate only after opening it. The temporary test scripts and shifted copy were removed and Studio returned to Edit Mode.

The release checker verified the local install's files and links. In a temporary copy, removing the sunflower GLB caused the checker to fail with the missing asset path.
