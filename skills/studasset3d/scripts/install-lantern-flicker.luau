-- Run in Roblox Studio's Command Bar in Edit Mode.
local sourceName = "Voxel Garden Lantern"
local copyName = "Voxel Garden Lantern Flicker"
local runService = game:GetService("RunService")
assert(not runService:IsRunning(), "Run this in Studio Edit Mode")
local source = assert(workspace:FindFirstChild(sourceName), "The original lantern is missing")
assert(source:IsA("Model"), "Expected a lantern Model")
assert(not workspace:FindFirstChild(copyName), "A flicker lantern already exists")
local sourceLight = assert(source:FindFirstChildWhichIsA("PointLight", true))
assert(sourceLight.Enabled and not source:FindFirstChildWhichIsA("BaseScript", true),
    "Expected an enabled, static source light")

local floor = assert(workspace:FindFirstChild("Baseplate"))
assert(floor:IsA("BasePart") and floor.CFrame.UpVector.Y > .999, "Expected a horizontal Baseplate")
local overlap = OverlapParams.new()
overlap.FilterDescendantsInstances = {floor}
local bounds, size = source:GetBoundingBox()
local offset
for _, candidate in {
    Vector3.new(16, 0, 0), Vector3.new(0, 0, -16),
    Vector3.new(-16, 0, 0), Vector3.new(0, 0, 16),
} do
    local centered = bounds + candidate
    local position = floor.CFrame:PointToObjectSpace(centered.Position)
    if math.abs(position.X) + size.X < floor.Size.X / 2
        and math.abs(position.Z) + size.Z < floor.Size.Z / 2
        and #workspace:GetPartBoundsInBox(centered, size + Vector3.new(2, 0, 2), overlap) == 0 then
        offset = candidate
        break
    end
end
assert(offset, "No clear floor area beside the original")

local copy = source:Clone()
copy.Name = copyName
copy:PivotTo(source:GetPivot() + offset)
local light = assert(copy:FindFirstChildWhichIsA("PointLight", true))
local flicker = Instance.new("Script")
flicker.Name = "Amber Flicker"
flicker.RunContext = Enum.RunContext.Client
flicker:SetAttribute("CycleSeconds", 2)
flicker:SetAttribute("DimBrightness", .65)
flicker:SetAttribute("PeakBrightness", 2.10)
flicker.Source = [=[
local TweenService = game:GetService("TweenService")
local light = script.Parent
local cycleSeconds = script:GetAttribute("CycleSeconds")
local dim = script:GetAttribute("DimBrightness")
local peak = script:GetAttribute("PeakBrightness")

light.Brightness = dim
local pulse = TweenService:Create(
    light,
    TweenInfo.new(cycleSeconds / 2, Enum.EasingStyle.Sine, Enum.EasingDirection.InOut, -1, true),
    {Brightness = peak}
)
pulse:Play()
]=]
flicker.Parent = light
assert(copy:GetExtentsSize() == source:GetExtentsSize(), "Lantern dimensions changed")
assert(light.Brightness == sourceLight.Brightness, "Edit Mode light differs from the source")

local history = game:GetService("ChangeHistoryService")
history:SetWaypoint("Before Lantern Flicker")
copy.Parent = workspace
history:SetWaypoint("Add Lantern Flicker")
game:GetService("Selection"):Set({copy})
local camera = workspace.CurrentCamera
local focus = copy:GetPivot().Position + Vector3.new(0, 3.8, 0)
camera.CFrame = CFrame.lookAt(focus + Vector3.new(10, 7, -13), focus)
camera.Focus = CFrame.new(focus)
print("LANTERN_FLICKER_BUILT", copy:GetFullName(), copy:GetPivot().Position, copy:GetExtentsSize(), sourceLight.Brightness)
