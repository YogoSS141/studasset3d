# Check animal motion in Studio Play Mode

Use [the motion checker module](../scripts/check-animal-motion.luau) to measure planted-foot drift and the timing of head-to-tail turns. Wire the checker into the same Play Mode context that drives the rig. It samples the visible pose and identifies the body part, elapsed time, and world position of each issue.

## Check the selected clip from Codex

Open the intended place in Edit Mode with Studio MCP enabled. Select an editable `KeyframeSequence` under the animal's Model in Workspace, or select the Model and use the exact clip name. The rig needs a `PrimaryPart` and internal Motor6Ds connecting the contact parts to that root. Run this from the installed skill folder with Python 3.10 or later.

~~~powershell
python scripts/inspect-studio-mcp.py --studio "<Studio title>" --check-motion
python scripts/inspect-studio-mcp.py --studio "<Studio title>" --check-motion --clip "Turn Left" --max-slide 0.10
~~~

- Give each contact part a unique name. In the clip, add a `StudAsset3DPlant` keyframe marker when that foot lands and a `StudAsset3DLift` marker when it leaves. Set each marker's value to the exact foot part name. The foot is checked from the plant frame until just before the lift frame. Add both markers for every interval. Set a Vector3 attribute named `StudAsset3DSoleOffset` on the foot if the center of its bottom face is the wrong contact point.
- Use a clip of at most 8 seconds with a zero-time keyframe. For a baked turn or translation, set the clip's Boolean attribute `StudAsset3DRootMotion` to true and author the root poses as offsets relative to the animal's starting frame in Studio. The checker keeps the root stationary when the attribute is absent.
- The command starts a local Studio playtest, uses a temporary copy of the rig, and returns to Edit Mode. It uses the skill's linear editable-clip sampler. For clips driven by a live controller or animation blending, use the runtime workflow below.
- Report the named foot, clip time of the first threshold crossing, distance at that time, and peak slide across the measured windows. Horizontal slide defaults to a tolerance of 0.10 studs. Vertical movement is measured against the first planted sample with a tolerance of 0.10 studs. The result reports the number of samples and checked windows. Missing contact data gets an invalid result. Studio marks up to 12 findings, labels the first one, and frames it in the viewport.

For a regression check, run a turn with steady contact, then repeat it on a copy of the clip with one foot shifted horizontally beyond the tolerance while planted. Keep the contact markers identical. Verify the normal clip passes and the changed clip reports that foot. Choose a clean clip again to clear the marks.

## Measure a clip or route

1. Add the source as a temporary ModuleScript called `MotionCheck` in ReplicatedStorage. Start Play Mode and call it from the client for a locally animated rig, or from the relevant simulation context for a rig driven there.
2. Pick the sole point on each foot to inspect. Set `offset` in the part's local coordinates and optionally set `groundY` for contact on a flat floor. If `groundY` is omitted, the checker measures height changes relative to the first planted sample. Set `maxSlide` and `maxLift` in studs for the scale of the asset. They default to 0.10 each.
3. Sample after pose application. For Motor6Ds driven in PreSimulation, sample in PostSimulation. Pass elapsed seconds, a dictionary of feet planted at that instant, and the current turn flag. Use the movement controller's own contact and turn timings. Start the turn window just before the head begins to bend and keep it open until the rear segments have followed. The checker includes the first applied pose after the flag goes false to capture a crossing at the edge.
4. Call `finish()` after a full example of each movement phase. Check `contactWindows` and `turns` against the phases you ran. For a failed check, pass the report and a dedicated empty Folder under Workspace to `MotionCheck.mark(report, folder)`. The marker shows the sampled position and time and has no physics collision or queries. Print the full report in Output if the viewport marker limit is reached. Stop Play when finished.

This example checks squirrel hind paws during the rise, upright idle, and return to the walking pose. Use the feet, scale, phase names, and floor from the target rig. Run this from the preview controller after replacing `rig`, `floorY`, `elapsed`, and `phase` with the controller's values.

~~~luau
local MotionCheck = require(game.ReplicatedStorage.MotionCheck)
local function sole(name)
    local foot = rig:FindFirstChild(name)
    return {name = name, part = foot, offset = Vector3.new(0, -foot.Size.Y / 2, 0), groundY = floorY}
end
local check = MotionCheck.new(rig, {contacts = {sole("LeftHindFoot"), sole("RightHindFoot")}})
-- In PostSimulation after the controller has applied this frame's pose
local resting = phase == "StandUp" or phase == "IdleUpright" or phase == "ReturnToWalk"
check:sample(elapsed, resting and {LeftHindFoot = true, RightHindFoot = true} or {})
-- After the full preview interval, disconnect the sampling callback and call check:finish().
~~~

## Choose probes for the gait

- **Grounded animals.** For a stand-up transition, sample the hind feet from just before the rise until the first walking step. For a crab, provide the planted flags per foot during leftward and rightward travel. Missing intervals produce no contact measurements, so check the counts and watch an entire cycle from the side.
- **Segmented animals.** Set `turnChain` to the actual driven BaseParts, in head-to-tail order. A sample mapping is `{{part = head}, {part = middle}, {part = tail}}`. Provide each part's local `forward` vector if the default local −Z axis does not represent its heading. Set `turnDegrees` (default 12°) above the ordinary slither amplitude and `minTurnDelay` (default 0.04 s) to match the intended lag and sampling rate. The checker estimates threshold crossing times from adjacent samples. Inspect the body shape from above to verify that the sections follow the curve and stay connected. For the gallery turn, 18 degrees works for the viper (Head, Body10, Body19). Use 45 degrees for the sandworm (Maw, CoilRear, TailPoint) to separate the large turn from the crawl wave.
- **Regression check.** Use a copy to introduce a sideways foot shift above `maxSlide` during a planted phase and a turn where the head and tail rotate together. Expect `foot_slide` and `turn_order` with their part and time. Remove the change and run the same phases again. Use the [animal motion gallery](animal-motion-gallery.md) to choose reference clips.

This helper checks the points and windows you provide. Use the viewport for clipping, surface contact on uneven terrain, and visual quality. The report includes total `samples`, `contactWindows`, completed `turns`, estimated `turnTimings` for the selected body segments, and all `issues`.
