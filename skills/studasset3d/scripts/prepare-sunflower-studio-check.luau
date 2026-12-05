-- Use only with the bundled voxel-sunflower-studio-test.glb. Verify its checksum before opting in.
local verifiedRotationOnlyFixture = false
assert(verifiedRotationOnlyFixture, "Verify the bundled rotation-only GLB before setting verifiedRotationOnlyFixture to true")

local run = game:GetService("RunService")
assert(run:IsStudio() and run:IsEdit(), "Use Studio Edit Mode")
local model = assert(workspace:FindFirstChild("Voxel Sunflower"), "Import the sunflower GLB first")
local planter = assert(model:FindFirstChild("SunflowerPlanter"))
local soil = assert(model:FindFirstChild("SunflowerSoil"))
local plant = assert(model:FindFirstChild("SunflowerPlant"))
local root = assert(model.PrimaryPart, "Missing imported rig root")
local floor = assert(workspace:FindFirstChild("Baseplate"))
assert(floor.CFrame.UpVector:Dot(Vector3.yAxis) > .999, "Expected a horizontal floor")
local floorY = floor.Position.Y + floor.Size.Y / 2
local expectedSize = Vector3.new(4.288, 8.538, 3.038)
local bottom = planter.Position.Y - planter.Size.Y / 2
local top = plant.Position.Y + plant.Size.Y / 2
local measured = Vector3.new(plant.Size.X, top - bottom, planter.Size.Z)
assert((measured - expectedSize).Magnitude < .02, "Imported mesh dimensions differ from the GLB")
assert(root.Transparency == 1, "Imported rig root should be invisible")
for _, mesh in {planter, soil, plant} do
    assert(mesh:IsA("MeshPart") and mesh.Anchored, mesh.Name .. " must be an anchored MeshPart")
end
local names = {}
for _, item in model:GetDescendants() do
    if item:IsA("Bone") then
        names[item.Name] = true
    end
end
for _, name in {"StemBase", "StemMiddle", "StemTop", "LeafLeft", "LeafRight"} do
    assert(names[name], "Missing imported bone " .. name)
end
local recordedClip = assert(game:GetService("ServerStorage").RBX_ANIMSAVES[model.Name]:FindFirstChild("Breeze"))
assert(recordedClip:IsA("KeyframeSequence"), "Expected the imported Breeze KeyframeSequence")
local frames = recordedClip:GetKeyframes()
table.sort(frames, function(a, b) return a.Time < b.Time end)
assert(recordedClip.Loop and #frames == 73 and math.abs(frames[73].Time - frames[1].Time - 3) < .001)
local poses = {}
for _, item in frames[1]:GetDescendants() do
    if item:IsA("Pose") then
        poses[item.Name] = item.CFrame
    end
end
for _, item in frames[73]:GetDescendants() do
    if item:IsA("Pose") then
        local difference = assert(poses[item.Name], item.Name):ToObjectSpace(item.CFrame)
        local _, angle = difference:ToAxisAngle()
        assert(difference.Position.Magnitude < .001 and math.abs(angle) < .001, item.Name)
        poses[item.Name] = nil
    end
end
assert(next(poses) == nil, "Matching closing poses required")

-- Check every imported pose before editing the model or either clip.
local function collectConstantPosePositions(sequence)
    assert(sequence:IsA("KeyframeSequence") and sequence.Loop, "Expected a looping Breeze KeyframeSequence")
    local keyframes = sequence:GetKeyframes()
    assert(#keyframes == 73, "Expected 73 keys from the bundled Breeze clip")
    local positions, result = {}, {}
    for _, keyframe in keyframes do
        local namesInFrame = {}
        for _, pose in keyframe:GetDescendants() do
            if pose:IsA("Pose") then
                local name = pose.Name
                assert(not namesInFrame[name], "Duplicate pose name in Breeze: " .. name)
                namesInFrame[name] = true
                local position = pose.CFrame.Position
                if positions[name] then
                    assert((position - positions[name]).Magnitude < .001, "Animated position on " .. name .. ". Preserve this clip.")
                else
                    positions[name] = position
                end
                table.insert(result, pose)
            end
        end
    end
    assert(#result > 0, "Breeze has no poses")
    return result
end

local recordedPoses = collectConstantPosePositions(recordedClip)
local previewClip = model:FindFirstChild("Breeze")
local previewPoses = previewClip and collectConstantPosePositions(previewClip) or {}

local query = OverlapParams.new()
query.FilterDescendantsInstances = {floor, model}
local chosen
for _, site in {Vector3.new(-39, floorY, -118), Vector3.new(-39, floorY, -106), Vector3.new(-37, floorY, -123)} do
    if #workspace:GetPartBoundsInBox(CFrame.new(site + Vector3.yAxis * 4.4), Vector3.new(6, 8.7, 6), query) == 0 then
        chosen = site
        break
    end
end
assert(chosen, "No clear spot at the Place5 test coordinates")
local pivot = model:GetPivot()
local translation = Vector3.new(chosen.X - planter.Position.X, floorY - bottom, chosen.Z - planter.Position.Z)
model:PivotTo(pivot + translation)
root.CanCollide = false
root.CanTouch = false
root.CanQuery = false
local gap = planter.Position.Y - planter.Size.Y / 2 - floorY
assert(math.abs(gap) < .001, "Planter must rest on the floor")
local removed = 0
for _, poseList in {recordedPoses, previewPoses} do
    for _, pose in poseList do
        removed = math.max(removed, pose.CFrame.Position.Magnitude)
        pose.CFrame = pose.CFrame.Rotation
    end
end
if not previewClip then
    recordedClip:Clone().Parent = model
end
game:GetService("Selection"):Set({model})
local focus = model:GetPivot().Position + Vector3.new(0, 4.1, 0)
local camera = workspace.CurrentCamera
camera.FieldOfView = 38
camera.CFrame = CFrame.lookAt(focus + Vector3.new(8, 6, -13), focus)
camera.Focus = CFrame.new(focus)
print("SUNFLOWER_EDIT PASS", model:GetFullName(), measured, "gap", gap, "frames", #frames,
    "loop", frames[73].Time, "maximum position offset removed", removed)
