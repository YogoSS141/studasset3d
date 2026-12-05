-- Run in the Studio Command Bar after assembling the existing fence and garden gate examples.
local kitName = "Voxel Fence Kit"
local originXZ = Vector2.new(32, -25)
local straightBays = 2 -- Use 1 for the short run or 2 for the long run.

local RunService = game:GetService("RunService")
assert(not RunService:IsRunning(), "Build the kit in Edit Mode")
assert(straightBays == 1 or straightBays == 2, "Choose one or two straight bays")
assert(not workspace:FindFirstChild(kitName), "Choose a different kit name")

local fence = assert(workspace:FindFirstChild("Voxel Modular Fence"), "Assemble the modular fence first")
local gateSource = assert(workspace:FindFirstChild("Voxel Garden Gate"), "Install the garden gate first")
assert(gateSource:GetAttribute("GardenGateInstalled") and gateSource:GetAttribute("GateState") == "Closed",
    "Use the installed gate in its closed Edit Mode pose")
local base = assert(workspace:FindFirstChild("Baseplate"), "Use the intended flat Baseplate")
assert(base:IsA("Part") and base.Shape == Enum.PartType.Block and base.Anchored and base.CanCollide
    and base.CFrame.UpVector.Y > 0.9999, "Use a level, anchored block as the floor")

local function sourceModule(name, kind)
    local template = assert(fence:FindFirstChild(name), "Missing fence module " .. name)
    assert(template:IsA("Model") and template:GetAttribute("ModuleType") == kind, "Wrong source module " .. name)
    return template
end

local straightPost = sourceModule("Start Post", "StraightPost")
local cornerPost = sourceModule("Corner Joint", "CornerPost")
local rail = sourceModule("Rail A", "FenceRail")

local bayLength = 6
local floorY = base.Position.Y + base.Size.Y / 2
local origin = CFrame.new(originXZ.X, floorY, originXZ.Y)
local turnX = straightBays * bayLength
local kit = Instance.new("Model")
kit.Name = kitName
kit.WorldPivot = origin
kit:SetAttribute("StudAsset3DFenceKit", 1)
kit:SetAttribute("StraightBays", straightBays)
kit:SetAttribute("Grid", 0.25)
kit:SetAttribute("PostSpacing", bayLength)

local function addModule(template, name, frame)
    local module = assert(template:Clone(), "Source module must be Archivable: " .. name)
    module.Name = name
    module:PivotTo(frame)
    module.Parent = kit
    return module
end

local function postName(index)
    return string.format("Post %02d", index)
end

local function post(template, index, x, z, yaw)
    return addModule(template, postName(index), origin * CFrame.new(x, 0, z) * CFrame.Angles(0, yaw, 0))
end

local function link(module, firstPost, secondPost)
    module:SetAttribute("FenceFrom", postName(firstPost))
    module:SetAttribute("FenceTo", postName(secondPost))
end

local function addRail(index, x, z, yaw)
    local module = addModule(rail, string.format("Rail %02d", index),
        origin * CFrame.new(x, 0, z) * CFrame.Angles(0, yaw, 0))
    link(module, index, index + 1)
end

for index = 1, straightBays do
    post(straightPost, index, (index - 1) * bayLength, 0, 0)
    addRail(index, (index - 0.5) * bayLength, 0, 0)
end
post(cornerPost, straightBays + 1, turnX, 0, 0)
addRail(straightBays + 1, turnX, bayLength / 2, -math.pi / 2)
post(straightPost, straightBays + 2, turnX, bayLength, math.pi / 2)

-- The template's origin is at its hinge post and its closed gate extends along local +X.
local gate = addModule(gateSource, "Garden Gate", origin * CFrame.new(turnX, 0, 2 * bayLength)
    * CFrame.Angles(0, math.pi / 2, 0))
local hingePost = assert(gate:FindFirstChild("Hinge Post"), "Missing hinge post in the installed gate")
hingePost.Name = postName(straightBays + 3)
hingePost.Parent = kit
link(gate, straightBays + 3, straightBays + 2)

-- Reserve the assembled footprint and the open leaf before inserting anything into Workspace.
local zone = origin * CFrame.new(turnX / 2, 2.5, 6)
local zoneSize = Vector3.new(turnX + 12, 4.98, 16)
for _, x in ipairs({-1, 1}) do
    for _, z in ipairs({-1, 1}) do
        local corner = zone:PointToWorldSpace(Vector3.new(x * zoneSize.X / 2, 0, z * zoneSize.Z / 2))
        local localCorner = base.CFrame:PointToObjectSpace(corner)
        assert(math.abs(localCorner.X) <= base.Size.X / 2 and math.abs(localCorner.Z) <= base.Size.Z / 2,
            "Move originXZ so the footprint rests on the Baseplate")
    end
end
local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Exclude
overlap.FilterDescendantsInstances = { base }
overlap.MaxParts = 1
assert(#workspace:GetPartBoundsInBox(zone, zoneSize, overlap) == 0,
    "Choose an empty area for the kit and gate swing by changing originXZ")

kit.Parent = workspace
print(string.format("STUDASSET3D_FENCE BUILT %s, %d straight bay(s)", kit:GetFullName(), straightBays))
return kit
