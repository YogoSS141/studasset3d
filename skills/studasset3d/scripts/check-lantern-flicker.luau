-- Run in the client Command Bar during a Studio playtest.
local runService = game:GetService("RunService")
assert(runService:IsRunning() and runService:IsClient(), "Use the client during Play Mode")
local origin = assert(workspace:WaitForChild("Voxel Garden Lantern", 5))
local copy = assert(workspace:WaitForChild("Voxel Garden Lantern Flicker", 5))
local originalLight = assert(origin:FindFirstChildWhichIsA("PointLight", true))
local light = assert(copy:FindFirstChildWhichIsA("PointLight", true))
assert(originalLight.Enabled and light.Enabled, "Expected both lanterns to stay lit")

local middle = (.65 + 2.10) / 2
local lowest, highest, largestStep = math.huge, -math.huge, 0
local samples = 0
local crossings = {}
local clock = 0
local previous = light.Brightness
while clock < 8.25 do
    local dt = runService.Heartbeat:Wait()
    local level = light.Brightness
    if previous <= middle and level > middle then
        table.insert(crossings, clock + dt * (middle - previous) / (level - previous))
    end
    clock += dt
    samples += 1
    lowest = math.min(lowest, level)
    highest = math.max(highest, level)
    largestStep = math.max(largestStep, math.abs(level - previous))
    assert(math.abs(originalLight.Brightness - 1.5) < .001, "Original lantern flickered")
    assert(originalLight.Enabled and light.Enabled, "A light switched off")
    previous = level
end

assert(#crossings >= 4, string.format("Only %d upward crossings over %.2f seconds (brightness %.3f-%.3f)",
    #crossings, clock, lowest, highest))
assert(math.abs(lowest - .65) < .025 and math.abs(highest - 2.10) < .025,
    string.format("Unexpected brightness range %.3f-%.3f", lowest, highest))
assert(largestStep < .25, string.format("Abrupt brightness change %.3f", largestStep))
local periods = {}
for i = 2, #crossings do
    local duration = crossings[i] - crossings[i - 1]
    assert(math.abs(duration - 2) < .08, string.format("Unexpected cycle duration %.3f", duration))
    table.insert(periods, string.format("%.3f", duration))
end
print(string.format(
    "LANTERN_FLICKER_PLAY PASS | %d frames | Brightness %.3f-%.3f | largest step %.3f | periods %s s | original %.2f",
    samples, lowest, highest, largestStep, table.concat(periods, ", "), originalLight.Brightness
))
