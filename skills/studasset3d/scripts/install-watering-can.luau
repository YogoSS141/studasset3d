-- Run in the Studio Command Bar in Edit Mode after importing Voxel Watering Can.glb.
-- Keep Set Pivot to Scene Origin enabled in the importer.
local RunService = game:GetService("RunService")
local StarterPack = game:GetService("StarterPack")
assert(not RunService:IsRunning(), "Install the watering can in Edit Mode")

local name = "Voxel Watering Can"
local source = assert(workspace:FindFirstChild(name), "Import Voxel Watering Can.glb first")
assert(not source:GetAttribute("WateringCanDisplay"), "The watering can is already installed")
assert(not StarterPack:FindFirstChild(name), "A tool with this name already exists")
local imported = assert(source:FindFirstChildWhichIsA("MeshPart", true), "Missing watering can mesh")
assert((imported.Size - Vector3.new(4.375, 2.625, 1.5)).Magnitude < .001, "Keep the import at its original scale")
local surface = assert(imported:FindFirstChildOfClass("SurfaceAppearance"), "Missing watering can textures")
assert(surface.ColorMapContent ~= Content.none and surface.NormalMapContent ~= Content.none,
    "Import both the color texture and the stud normal map")

local importedOffset = source:GetPivot():ToObjectSpace(imported.CFrame)
assert((importedOffset.Position - Vector3.new(-1.375, -1.125, 0)).Magnitude < .001,
    "Enable Set Pivot to Scene Origin so the tool grips the brass bar")
local gripToVisual = CFrame.Angles(0, math.pi, 0) * importedOffset

local floor = assert(workspace:FindFirstChild("Baseplate"), "Set a horizontal display floor first")
assert(floor:IsA("BasePart") and floor.CFrame.UpVector.Y > .999, "Use a horizontal display floor")
local floorY = floor.Position.Y + floor.Size.Y / 2
local gardenGate = workspace:FindFirstChild("Voxel Garden Gate")
local anchor = gardenGate and gardenGate:GetPivot().Position or floor.Position
local overlap = OverlapParams.new()
overlap.FilterType = Enum.RaycastFilterType.Exclude
overlap.FilterDescendantsInstances = {source, floor}
local displayGrip
for _, offset in {Vector3.new(-5, 0, 5), Vector3.new(-9, 0, 5), Vector3.new(-12, 0, 5)} do
    local candidate = CFrame.new(anchor.X + offset.X, floorY + 2.4375, anchor.Z + offset.Z)
    if #workspace:GetPartBoundsInBox(candidate * gripToVisual, imported.Size, overlap) == 0 then
        displayGrip = candidate
        break
    end
end
assert(displayGrip, "Clear a display spot next to the garden before installing")

local tool = Instance.new("Tool")
tool.Name = name
tool.ToolTip = "Voxel watering can"
tool.CanBeDropped = false
tool.ManualActivationOnly = true
-- Shift outboard within the avatar's palm to clear the leg during a walk.
tool.Grip = CFrame.new(0, 0, -.27) * CFrame.Angles(0, -math.pi / 2, 0)

local handle = Instance.new("Part")
handle.Name = "Handle"
handle.Size = Vector3.new(.25, .25, .25)
handle.Transparency = 1
handle.CastShadow = false
handle.CanCollide = false
handle.CanTouch = false
handle.CanQuery = false
handle.Massless = true
handle.Parent = tool

local visual = imported:Clone()
visual.Name = "Watering Can Mesh"
visual.Anchored = false
visual.CanCollide = false
visual.CanTouch = false
visual.CanQuery = false
visual.Massless = true
visual.CFrame = handle.CFrame * gripToVisual
visual.Parent = tool

local weld = Instance.new("WeldConstraint")
weld.Name = "Carry Grip"
weld.Part0 = handle
weld.Part1 = visual
weld.Parent = handle

local nozzle = Instance.new("Attachment")
nozzle.Name = "Nozzle"
nozzle.CFrame = CFrame.fromMatrix(
    Vector3.new(3.5625, -.9375, 0), Vector3.zAxis, Vector3.yAxis, -Vector3.xAxis)
nozzle.Parent = handle

source:PivotTo(displayGrip * CFrame.Angles(0, math.pi, 0))
imported.Anchored = true
imported.CanCollide = false
imported.CanTouch = false
imported.CanQuery = false
source:SetAttribute("WateringCanDisplay", true)
tool.Parent = StarterPack
game:GetService("Selection"):Set({ source })
return tool:GetFullName()
