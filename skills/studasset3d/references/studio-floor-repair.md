# Seat a floating Studio asset on a flat support

Use this for an explicit request to lower an anchored model onto its intended support. The repair moves the whole model along world Y in Edit Mode.

## Preview and lower an imported mesh

1. Select the model containing one upright, anchored, rigid MeshPart in the intended Studio window. Run `$studasset3d lower the model to the floor` or call `preview_seat_import`.
2. Show the reported support, drop distance, and proposed pivot. The preview measures the center and four inset corners of a flat base, or samples the lowest flat faces of an asymmetric base. It checks that one level, anchored block covers the entire measured base. It also checks the full mesh bounds for obstacles throughout the move. If the support or path is ambiguous, report the reason. In Studio, the lavender outline shows the proposed destination, the green markers show the support and contact points, and the red outline identifies an obstacle. If Studio cannot draw the mesh outline, the preview can show its bounds.
3. After approval, call `apply_seat_import` with the preview's exact `studioId` and `previewId`, keeping the same model selected. The preview lasts ten minutes. Apply rechecks the mesh, full base support, and drop path before lowering the model. It verifies the final gaps and preserves the orientation. One Studio **Undo** restores the original position. The viewport markers are removed when the preview is replaced, applied, or expires.

```powershell
python scripts/inspect-studio-mcp.py --preview-seat-import
python scripts/inspect-studio-mcp.py --apply-seat-import PREVIEW_ID --studio STUDIO_ID
```

## Open a placement preview from a release finding

Run the [release readiness check](studio-asset-inspection.md#check-release-readiness) on the folder in Studio. A measured mesh floor gap can carry a floor placement preview marked by the `previewSeat` field. Use the selected finding's one-based asset and finding numbers, the returned scan ID, and the exact Studio ID. Call `focus_folder_finding` with `previewSeat` enabled to select the model and open the usual viewport preview. Read back the support and drop distance. Apply only the returned placement preview after the user approves it.

The preview remeasures the same model against the support recorded in the scan. If the asset or support moved, changed, or was replaced, run the folder check again. An obstacle found during the recheck is highlighted in Studio.

After a successful Apply from a numbered folder finding, the result includes a fresh release summary for the source folder. The placed model remains selected. The new scan checks all folder assets and reuses stored visual reviews that still match. A visual confirmation supplied only for the earlier scan may need to be repeated. If the refresh fails, the placement result still reports the verified contact and the release summary reports the scan failure separately.

```powershell
python scripts/inspect-studio-mcp.py --focus-folder-finding SCAN_ID ASSET_NUMBER FINDING_NUMBER --preview-seat-finding --studio STUDIO_ID
```

## Run the placement regression

In Studio Edit Mode, select one upright, anchored, rigid imported model with a flat base. For an asymmetric-base check, select the restored Voxel Watering Can. Run `$studasset3d test the floor placement workflow` or call `test_seat_import`. Choose the exact open test place if multiple Studio sessions are connected.

The test creates two temporary copies with gaps of 0.25 and 0.5 studs. It opens the first copy's preview from its numbered release finding, inserts an obstacle to verify that Apply is blocked, then removes it and applies the placement. The report checks a zero gap on the first copy, the remaining 0.5-stud gap on the second, and one isolated Undo of the test placement. It cleans up its copies and restores the source selection.

```powershell
python scripts/inspect-studio-mcp.py --test-seat-import --studio STUDIO_ID
```

## Command Bar placement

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

[Roblox PivotTo reference](https://create.roblox.com/docs/reference/engine/classes/PVInstance#PivotTo) · [Roblox spatial queries](https://create.roblox.com/docs/reference/engine/classes/WorldRoot)
