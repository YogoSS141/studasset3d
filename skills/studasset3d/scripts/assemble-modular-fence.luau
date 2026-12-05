-- Run in the Studio Command Bar after importing Voxel Modular Fence.glb into Workspace.
local originXZ = Vector2.new(-36, -106)
local modelName = "Voxel Modular Fence"

local ServerStorage = game:GetService("ServerStorage")
local RunService = game:GetService("RunService")
assert(not RunService:IsRunning(), "Assemble the fence in Edit Mode")

local source = assert(workspace:FindFirstChild("Fence Modules"), "Import the three fence meshes first")
assert(not workspace:FindFirstChild(modelName), "A fence already uses this name")
assert(not ServerStorage:FindFirstChild(source.Name), "A source kit already uses this name")

local base = assert(workspace:FindFirstChild("Baseplate"), "Set the floor from your place before running")
assert(base:IsA("BasePart") and base.CFrame.UpVector.Y > 0.999, "Use a horizontal floor")
local floorY = base.Position.Y + base.Size.Y / 2
local origin = Vector3.new(originXZ.X, floorY, originXZ.Y)

local specs = {
    FenceRail = {size = Vector3.new(4.5, 2.5, 1), pivotY = 2.25, barrier = Vector3.new(4.5, 3.5, 1)},
    StraightPost = {size = Vector3.new(2, 4.5, 2), pivotY = 2.25, barrier = Vector3.new(1.5, 4.5, 1.5)},
    CornerPost = {size = Vector3.new(2, 4.5, 2), pivotY = 2.25, barrier = Vector3.new(1.5, 4.5, 1.5)},
}

local prototypes = {}
for kind, spec in pairs(specs) do
    local holder = assert(source:FindFirstChild("SM_" .. kind), "Missing module: " .. kind)
    local mesh = assert(holder:FindFirstChildWhichIsA("MeshPart", true), "Missing mesh: " .. kind)
    assert((mesh.Size - spec.size).Magnitude < 0.01, "Check import scale: " .. kind)
    local surface = assert(mesh:FindFirstChildOfClass("SurfaceAppearance"), "Missing texture maps: " .. kind)
    assert(surface.ColorMapContent ~= Content.none and surface.NormalMapContent ~= Content.none,
        "Missing color or stud texture: " .. kind)
    prototypes[kind] = mesh
end

local overlap = OverlapParams.new()
overlap.FilterDescendantsInstances = {base, source}
local bayCenter = origin + Vector3.new(6, 2.75, 3)
assert(#workspace:GetPartBoundsInBox(CFrame.new(bayCenter), Vector3.new(20, 5.25, 14), overlap) == 0,
    "Choose an open area by editing originXZ")

local result = Instance.new("Model")
result.Name = modelName
result.WorldPivot = CFrame.new(origin)
result:SetAttribute("Grid", 0.25)
result:SetAttribute("PostSpacing", 6)

local function add(name, kind, x, z, yaw)
    local spec = specs[kind]
    local pivot = CFrame.new(origin + Vector3.new(x, 0, z)) * CFrame.Angles(0, math.rad(yaw), 0)
    local module = Instance.new("Model")
    module.Name = name
    module.WorldPivot = pivot
    module:SetAttribute("ModuleType", kind)

    local mesh = prototypes[kind]:Clone()
    mesh.Name = "Visual"
    mesh.PivotOffset = CFrame.new(0, -spec.pivotY, 0)
    mesh:PivotTo(pivot)
    mesh.Anchored = true
    mesh.CanCollide = false
    mesh.CanTouch = false
    mesh.CanQuery = false
    mesh.Parent = module

    local barrier = Instance.new("Part")
    barrier.Name = "Walk Barrier"
    barrier.Size = spec.barrier
    barrier.CFrame = pivot * CFrame.new(0, spec.barrier.Y / 2, 0)
    barrier.Anchored = true
    barrier.CanCollide = true
    barrier.CanTouch = false
    barrier.Transparency = 1
    barrier.CastShadow = false
    barrier.Parent = module

    module.Parent = result
end

add("Start Post", "StraightPost", 0, 0, 0)
add("Rail A", "FenceRail", 3, 0, 0)
add("Straight Joint", "StraightPost", 6, 0, 0)
add("Rail B", "FenceRail", 9, 0, 0)
add("Corner Joint", "CornerPost", 12, 0, 0)
add("Rail C", "FenceRail", 12, 3, -90)
add("End Post", "StraightPost", 12, 6, -90)

result.Parent = workspace
source.Parent = ServerStorage
print("FENCE_ASSEMBLED", result:GetFullName(), "7 modules and 7 walk barriers")
return result:GetFullName()
