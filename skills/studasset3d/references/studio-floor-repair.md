# Seat a floating Studio asset on a flat support

Use this for an explicit request to lower an anchored model onto its intended support. The repair moves the whole model along world Y in Edit Mode.

1. In the intended Studio window, select one `Model` in Explorer and run the [read-only inspector](studio-asset-inspection.md). Record the full paths to the model, its visible base, and the support, plus the measured positive gap. Check from the side that the base should rest on that surface and that the path down is clear. For a MeshPart, verify that its visible underside matches its measured bounds before using the gap.
2. Use the [placement helper](../scripts/seat-studio-model.luau) only for a level model with a single lowest visible base and a level, anchored block support. For a slope, intended offset, rigged model, several feet at the same height, an uncertain mesh base, or obstacles along the move, inspect the fit manually and report what makes the measured move unsuitable.
3. Wrap the helper in a Command Bar function expression as shown below. Resolve the exact instances from the inspected place and pass the measured gap. The helper checks the selection, current gap, and five points over the intended support before moving. Use Studio's **Undo** to reverse the Command Bar edit if the result does not fit.
4. Run the inspector again. Compare the gap and pivot with the original report. Check the side view for contact without clipping, then confirm the model still has its original orientation, dimensions, and relevant collision settings. For a mesh, distinguish a zero gap between bounds from visible contact in the viewport.

## Command Bar example

In this example the selected `Pot Placement Test` model has a `Planter` base, and inspection measured a gap of 0.75 studs over `Baseplate`. Replace those inputs with the exact instances and measurement from the real request.

```luau
local seatModel = (function()
    -- Paste seat-studio-model.luau here, including its final return.
end)()

local pot = assert(workspace:FindFirstChild("Pot Placement Test"))
local base = assert(pot:FindFirstChild("Planter"))
local support = assert(workspace:FindFirstChild("Baseplate"))
seatModel(pot, base, support, 0.75)
```

If the helper stops before moving, inspect the changed or ambiguous condition before adjusting the inputs. If you cannot access Studio, provide the inspection and repair steps and mark both placement and visual checks as pending.

[Roblox PivotTo reference](https://create.roblox.com/docs/reference/engine/classes/PVInstance#PivotTo)
