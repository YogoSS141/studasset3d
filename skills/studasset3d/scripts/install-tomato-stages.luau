-- Studio Command Bar (Edit Mode). Import either tomato GLB locally with Set Pivot to Scene Origin on.
local RunService = game:GetService("RunService")
local Selection = game:GetService("Selection")
assert(not RunService:IsRunning(), "Install in Edit Mode")

local modelName = "Voxel Tomato Stages"
local colorSource = workspace:FindFirstChild("Tomato Color Meshes")
local source = assert(colorSource or workspace:FindFirstChild("Tomato Source Meshes"), "Import a tomato GLB first")
assert(source:IsA("Model"), "Import the four meshes as a model")
assert(not workspace:FindFirstChild(modelName), "A tomato demo already uses this name")

local sizes = {
    Planter = Vector3.new(3, 1.5, 3),
    Sprout = Vector3.new(2.125, 1.625, 1.125),
    Flowering = Vector3.new(2.875, 3.25, 2.875),
    Fruiting = Vector3.new(3, 3.5, 2.875),
}
local relief = if colorSource then .026 else 0
if colorSource then
    sizes.Planter += Vector3.one * (2 * relief)
    sizes.Sprout += Vector3.new(2 * relief, 2 * relief, 0)
    sizes.Flowering += Vector3.one * (2 * relief)
    sizes.Fruiting += Vector3.one * (2 * relief)
end
local centers = {
    Planter = Vector3.new(0, .75, 0),
    Sprout = Vector3.new(.0625, .8125, -.0625),
    Flowering = Vector3.new(-.0625, 1.625, .0625),
    Fruiting = Vector3.new(0, 1.75, .0625),
}
local sourceX = {Planter = 6.75, Sprout = 2.25, Flowering = -2.25, Fruiting = -6.75}
local parts = {}
for name, size in pairs(sizes) do
    local group = assert(source:FindFirstChild("SM_Tomato" .. name), "Missing imported group: " .. name)
    local mesh = group:IsA("MeshPart") and group or group:FindFirstChildWhichIsA("MeshPart", true)
    assert(mesh and (mesh.Size - size).Magnitude < .001, "Check import scale: " .. name)
    if not colorSource then
        local appearance = assert(mesh:FindFirstChildOfClass("SurfaceAppearance"), "Missing SurfaceAppearance: " .. name)
        assert(appearance.ColorMapContent ~= Content.none and appearance.NormalMapContent ~= Content.none,
            "Missing color or stud texture: " .. name)
    end
    assert((source:GetPivot():PointToObjectSpace(mesh.Position) - centers[name] - Vector3.new(sourceX[name], 0, 0)).Magnitude < .001,
        "Keep the default orientation and enable Set Pivot to Scene Origin")
    parts[name] = mesh
end

local floor = assert(workspace:FindFirstChild("Baseplate"), "A horizontal Baseplate is required")
assert(floor:IsA("BasePart") and floor.CFrame.UpVector.Y > .999, "Use a horizontal Baseplate")
local floorY = floor.Position.Y + floor.Size.Y / 2
local gate = workspace:FindFirstChild("Voxel Garden Gate")
local reference = gate and gate:GetPivot().Position or floor.Position
local overlap = OverlapParams.new()
overlap.FilterDescendantsInstances = {floor, source}
local plot
for _, offset in ipairs({Vector3.new(-5, 0, -5), Vector3.new(-9, 0, -5), Vector3.new(-12, 0, -5)}) do
    local candidate = Vector3.new(reference.X + offset.X, floorY, reference.Z + offset.Z)
    local floorLocal = floor.CFrame:PointToObjectSpace(candidate)
    local onFloor = math.abs(floorLocal.X) + 2 < floor.Size.X / 2 and math.abs(floorLocal.Z) + 2 < floor.Size.Z / 2
    if onFloor and #workspace:GetPartBoundsInBox(CFrame.new(candidate + Vector3.new(0, 2.5, 0)), Vector3.new(4, 5, 4), overlap) == 0 then
        plot = candidate
        break
    end
end
assert(plot, "Choose a free planting position beside the garden")

local potPivot = CFrame.new(plot)
local planterShapePivot = potPivot * CFrame.new(0, relief, 0)
local soilPivot = planterShapePivot * CFrame.new(0, 1.25, 0)
local plant = Instance.new("Model")
plant.Name = modelName
plant.WorldPivot = potPivot
plant:SetAttribute("Stage", "Sprout")
plant:SetAttribute("StudRelief", if colorSource then "Mesh" else "Texture")

local stages = Instance.new("Folder")
stages.Name = "Stages"
stages.Parent = plant
for name, prototype in pairs(parts) do
    local isPlanter = name == "Planter"
    local visible = isPlanter or name == "Sprout"
    local mesh = prototype:Clone()
    mesh.Name = name
    mesh.PivotOffset = CFrame.new(-centers[name])
    mesh:PivotTo(isPlanter and planterShapePivot or soilPivot)
    mesh.Anchored = true
    mesh.CanCollide = isPlanter
    mesh.CanTouch = false
    mesh.CanQuery = isPlanter
    mesh.CastShadow = visible
    mesh.Transparency = visible and 0 or 1
    mesh.Parent = isPlanter and plant or stages
end

local promptPoint = Instance.new("Attachment")
promptPoint.Name = "Stage Prompt"
promptPoint.Position = Vector3.new(0, .9, 0)
promptPoint.Parent = plant.Planter
local prompt = Instance.new("ProximityPrompt")
prompt.ActionText = "Tahap berikutnya"
prompt.ObjectText = "Tunas"
prompt.MaxActivationDistance = 9
prompt.RequiresLineOfSight = false
prompt.Parent = promptPoint

local controller = Instance.new("Script")
controller.Name = "Cycle Growth Stages"
controller.Source = [=[
local plant = script.Parent
local stages = plant:WaitForChild("Stages")
local prompt = plant.Planter["Stage Prompt"].ProximityPrompt
local order = {"Sprout", "Flowering", "Fruiting"}
local labels = {"Tunas", "Berbunga", "Berbuah"}
local index = 1

local function showStage(nextIndex)
    local chosen = order[nextIndex]
    for _, mesh in ipairs(stages:GetChildren()) do
        local visible = mesh.Name == chosen
        mesh.Transparency = visible and 0 or 1
        mesh.CastShadow = visible
    end
    prompt.ObjectText = labels[nextIndex]
    plant:SetAttribute("Stage", chosen)
    index = nextIndex
end

showStage(index)
prompt.Triggered:Connect(function()
    showStage(index % #order + 1)
end)
]=]
controller.Parent = plant
plant.Parent = workspace

local storage = game:GetService("ServerStorage")
if not storage:FindFirstChild(source.Name) then
    source.Parent = storage
end
Selection:Set({plant})
local target = plot + Vector3.new(0, 1.8, 0)
workspace.CurrentCamera.CFrame = CFrame.lookAt(target + Vector3.new(8, 5, 9), target)
workspace.CurrentCamera.Focus = CFrame.new(target)
print("TOMATO_INSTALLED", plant:GetFullName(), plot, soilPivot.Position)
