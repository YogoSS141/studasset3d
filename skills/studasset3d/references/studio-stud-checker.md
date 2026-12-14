# Inspect stud coverage in Roblox Studio

1. In Studio Edit Mode, select one `Model` under `Workspace`. Open the [stud checker](../scripts/check-studio-studs.luau) and set `config.kind` to `"inanimate"`, `"plant"`, or `"animal"`. Alternatively, the script reads an existing string attribute named `StudAsset3DKind` from the model.
2. For animals, assign `config.animalFaces` entries with the exact `BasePart` instances as keys and local face names as values, such as `[workspace.Creature.Body] = "Top"`. The checker also reads existing `StudAsset3DUpperFace` string attributes on individual parts. Declare each broad exposed upper face, such as a back, crown, or ear surface. Small details and parts without an animal face declaration are outside the animal check. The script checks that each declared face points upward in world space.
3. Paste the script into the Command Bar and run it. Check the `STUDASSET3D_STUDS` lines in Output for the model path, faces checked, and individual findings. Orbit to see coverage on the underside and reverse sides. Markers are visible through geometry, so use the face names and world coordinates to place each finding.

For inanimate assets and plants, the checker examines Top, Bottom, Front, Back, Left, and Right on each visible block. It skips a face when a single opaque block in the model covers the entire face. For an animal, a declared face with this coverage produces a review finding. Partial overlap and occlusion by multiple blocks or meshes require a viewport check. The checker uses the selected model for its coverage rules, so the floor beneath a model does not hide a missing underside pattern.

## Authored part grids

Supply a measured grid in `config.grids` with an entry per host `BasePart`, such as `[workspace.Crate.Shell] = { Bottom = Vector3.new(1, 0.6, 0.15) }`. Alternatively, the checker reads an existing `StudAsset3DGrid<Face>` Vector3 attribute, such as `StudAsset3DGridBottom`. These numbers describe center-to-center pitch, square width, and height in studs. A declared grid expects a centered pattern across the whole rectangular face, with complete studs fitted along both axes. The declaration describes the intended geometry even when the face has no surviving stud parts.

An authored stud must be a direct child `BasePart` of its host. Specify the host's local face name in `config.studFaces` using the exact child part as the key, or use its existing `StudAsset3DStudFace` string attribute. The stud's local Y axis runs along its thickness. The checker compares the stud center and axes with the nearest declared slot, using a 0.02-stud position tolerance and a 2° angle tolerance. It compares all three dimensions and adjacent center spacing along each grid axis within 0.02 studs. The first column and row start on the negative ends of the face's U and V axes. Those axes are local X and Z for Top and Bottom, X and Y for Front and Back, and Z and Y for Left and Right. A displaced stud within half a pitch can occupy the nearest slot and still produce a misalignment finding.

Use expected sizes and pitch from an approved authored reference. Stud geometry and the host metadata need only be read during the check. For an existing asset, prefer the config table for declarations you do not want to persist on the model.

## Interpret findings

- `MISSING_STUD` gives the exact declared slot and world center. `MISSING_FACE` marks a smooth or otherwise unstudded face with no declared grid. Both use red markers.
- `MISALIGNED_STUD` marks the observed position in orange and reports the offset and whether its axes align. Orange also marks duplicate occupants and `WRONG_SPACING`, which gives the distance between adjacent studs along the affected grid axis.
- `WRONG_SIZE` marks the observed position in violet and reports actual and expected dimensions. When a stud has several defects, use Output for each finding.
- `NATIVE_STUDS` confirms the `SurfaceType.Studs` setting, which lets Roblox generate the visual pattern. Its exact widths, pitch, bevels, alignment, and individual slots require visual review. Inspect the material and visible finish against Place5's PetAnimals. [Roblox surface types](https://create.roblox.com/docs/reference/engine/enums/SurfaceType)
- Meshes, texture-based patterns, and undeclared authored grids produce review findings. Where a declared authored stud uses a mesh, the checker can measure its bounds and transform. Confirm the visible contour and bevel in the viewport.
- `ISSUE` means the measured checks found a defect. `REVIEW` means a declaration or visual confirmation is needed. `PASS` means the declared faces and grids passed the applicable automated checks. `INVALID` means Studio mode, selection, or asset kind needs correction.

Markers are Studio overlays under `CoreGui` and are excluded from saved model content. The checker does not change the selected asset or the selection. Each valid run replaces its previous markers and displays at most 200. Set `config.showMarkers = false` for an Output-only run. If Studio blocks overlays, Output still includes the findings and their coordinates. To clear the overlays without another check, run this in the Command Bar.

```luau
local markers = game:GetService("CoreGui"):FindFirstChild("StudAsset3DStudCheckerMarkers")
if markers and markers:GetAttribute("StudAsset3DChecker") == true then
    markers:Destroy()
end
```

## Preview and apply from Codex

Use the same local connection as the [MCP inspection](studio-asset-inspection.md#check-the-selection-from-codex). Select one Workspace model in Edit Mode and ask `$studasset3d Preview the stud repair on my selected model.` The model needs the authored grid declarations described above. Studio frames the first proposed change. Green boxes show added studs and orange boxes show adjusted studs.

Use `preview_stud_repair` and, after the user asks to apply the shown changes, `apply_stud_repair` from the [local MCP server](studio-mcp-server.md). Pass the returned `studioId` and `previewId` to Apply. For the [CLI fallback](../scripts/inspect-studio-mcp.py), run these commands from the skill directory. Use the preview ID returned by the first command. If several Studio windows are connected, pass the same exact `--studio` title or ID to both commands.

```powershell
python scripts/inspect-studio-mcp.py --preview-stud-repair
python scripts/inspect-studio-mcp.py --apply-stud-repair "<preview-id>"
```

A newer preview replaces the previous one in that Studio window. Apply checks that the same model and proposed changes are still present and that the target slots are clear. A changed selection, plan, or obstruction requires a fresh preview. Apply rechecks the repaired grids. Use one Studio **Undo** to revert the MCP Apply action. If the connection times out during Apply, inspect the selection to check what happened before repeating the command.

## Repair an authored grid in Asset QA

Use the [Studio panel setup](studio-qa-arena.md#run-the-arena-checks-from-a-studio-panel) with the stud checker dependency. Select one model under `Workspace` in Edit Mode, then click **Inspect Selected Studs**. Click a finding to frame the missing slot or the measured defect. The selection stays on the model so you can preview and apply from the same inspection.

**Preview Stud Repair** shows proposed positions and sizes with orange boxes for adjustments and green boxes for new studs. Click a preview row to frame its destination. The preview lives in Studio's editor UI. **Apply Stud Repair** rechecks the selected model, the planned changes, and clearance, then updates existing studs and adds missing ones. Every touched grid is checked before Studio commits a single **Repair Authored Studs** Undo entry. If Studio detects a stale or unsafe preview, inspect the model and generate a fresh preview.

Repair reads the persistent `StudAsset3DKind`, `StudAsset3DGrid<Face>`, `StudAsset3DStudFace`, and animal face attributes. It supports smooth faces on anchored block hosts and childless, anchored block studs. The parts and their containers must be archivable. Existing studs keep their rotations and finishes. A missing slot uses the finish, orientation, and physical settings of an intact stud on the same face. Mixed finishes, grids with no intact example, ambiguous assignments, overlaps, custom pivots, joints, and mesh or texture details require manual review. Native stud coatings and undeclared grids remain inspection findings.

For a local plugin, requiring the checker returns `inspect(model)`, `planRepair(model)`, and `applyRepair(plan)`. Use `report.findings` for measured world locations and `plan.operations` for proposed changes. A blocked plan returns a `reason` and no operations. Apply returns `true, report` after a commit or `false, reason` when the preview cannot be applied. The same source pasted in the Command Bar runs the read-only inspection.

## Verify with temporary Studio fixtures

Run this fixture in a test place in Edit Mode. Keep the checker's default config so it reads the fixture attributes.

```luau
assert(not workspace:FindFirstChild("StudCheckerTestBox") and not workspace:FindFirstChild("StudCheckerTestAnimal"))

local function makeHost(name, kind, position, size)
    local model = Instance.new("Model")
    model.Name = name
    model:SetAttribute("StudAsset3DKind", kind)
    local host = Instance.new("Part")
    host.Name = "Body"
    host.Anchored = true
    host.Material = Enum.Material.Plastic
    host.Size = size
    host.Position = position
    for _, face in {"Top", "Bottom", "Front", "Back", "Left", "Right"} do
        host[face .. "Surface"] = Enum.SurfaceType.Smooth
    end
    host.Parent = model
    model.Parent = workspace
    return model, host
end

local function addStud(host, face, offset, size)
    local stud = Instance.new("Part")
    stud.Name = "AuthoredStud"
    stud.Anchored = true
    stud.Size = size
    stud.CFrame = host.CFrame * CFrame.new(offset)
    for _, side in {"Top", "Bottom", "Front", "Back", "Left", "Right"} do
        stud[side .. "Surface"] = Enum.SurfaceType.Smooth
    end
    stud:SetAttribute("StudAsset3DStudFace", face)
    stud.Parent = host
    return stud
end

local box, shell = makeHost("StudCheckerTestBox", "inanimate", Vector3.new(0, 10, 0), Vector3.new(2, 2, 2))
for _, face in {"Top", "Front", "Back", "Left", "Right"} do
    shell[face .. "Surface"] = Enum.SurfaceType.Studs
end
shell.BottomSurface = Enum.SurfaceType.Smooth
shell:SetAttribute("StudAsset3DGridBottom", Vector3.new(1, 0.6, 0.15))
local studSize = Vector3.new(0.6, 0.15, 0.6)
for index, offset in {Vector3.new(-0.5, -1.075, -0.5), Vector3.new(0.5, -1.075, -0.5),
    Vector3.new(-0.5, -1.075, 0.5)} do
    addStud(shell, "Bottom", offset, studSize).Name = "BottomStud" .. index
end

local animal, body = makeHost("StudCheckerTestAnimal", "animal", Vector3.new(4, 10, 0), Vector3.new(1, 1, 1))
body:SetAttribute("StudAsset3DUpperFace", "Top")
body:SetAttribute("StudAsset3DGridTop", Vector3.new(1, 0.6, 0.15))
addStud(body, "Top", Vector3.new(0, 0.575, 0), studSize).Name = "TopStud"
game:GetService("Selection"):Set({box})
```

- **Box.** Run the checker and expect six checked faces, one `MISSING_STUD` on `Bottom` at column 2, row 2, world center `(0.5, 8.925, 0.5)`, five `NATIVE_STUDS` reviews, and one red marker. Verify that the selected model, attributes, pivot, and geometry stay unchanged.
- **Box size, alignment, and spacing.** Optionally run `local s = workspace.StudCheckerTestBox.Body.BottomStud1; s.Size = Vector3.new(0.8, 0.15, 0.6); s.Position += Vector3.new(0.1, 0, 0)` and rerun. Expect `WRONG_SIZE`, `MISALIGNED_STUD`, and `WRONG_SPACING` in addition to the original missing slot.
- **Panel repair and Undo.** With the box size and alignment changes applied, inspect the box in Asset QA. Click the wrong-size finding and verify the camera frames `(-0.4, 8.925, -0.5)`. Click the missing slot and verify the camera frames `(0.5, 8.925, 0.5)` from below. Preview one adjustment and one addition. Confirm the three existing studs stay unchanged during preview. Apply and expect four studs, a clean Bottom grid, and five native-surface reviews. Undo once and confirm the fourth stud disappears and the original moved and oversized stud is restored.
- **Ambiguous grids and stale preview.** Duplicate a Bottom stud in its original slot or place a small anchored block at the missing center. Confirm the preview is blocked and Apply stays disabled. Remove the test obstruction before the next check. Generate a valid preview, shift the damaged stud again, and confirm Apply asks for a fresh preview before modifying the model.
- **Animal.** Select `StudCheckerTestAnimal` and rerun. Expect one checked face, one grid, zero issues, zero reviews, and zero markers. The previous red marker should disappear. Change the fixture's upper face attribute to `"Bottom"` and check that the checker returns `INVALID_UPPER_FACE` instead of counting that face.
- **Cleanup.** Clear the checker overlays if any remain, delete the two temporary test models, and restore the previous selection.
