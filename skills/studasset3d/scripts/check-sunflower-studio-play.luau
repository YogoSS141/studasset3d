-- Run from the Client Command Bar after Play starts.
local run = game:GetService("RunService")
assert(run:IsStudio() and run:IsRunning() and run:IsClient(), "Use the Client Command Bar in Play Mode")
local model = assert(workspace:WaitForChild("Voxel Sunflower", 5))
local clip = assert(model:WaitForChild("Breeze", 5))
local controller = assert(model:WaitForChild("AnimationController", 5))
local animator = controller:FindFirstChildOfClass("Animator") or Instance.new("Animator", controller)
local planter = assert(model:WaitForChild("SunflowerPlanter", 5))
local floor = assert(workspace:FindFirstChild("Baseplate"))
local bones = {}
for _, item in model:GetDescendants() do
    if item:IsA("Bone") then
        bones[item.Name] = item
    end
end
local rootBone = assert(bones.StemBase)
local middle = assert(bones.StemMiddle)
local top = assert(bones.StemTop)
local left = assert(bones.LeafLeft)
local right = assert(bones.LeafRight)
local startRoot, startPot = rootBone.Transform, planter.CFrame
local pivot = model:GetPivot()
for _, pair in {{left, Vector3.new(.25, 2.875, .5)}, {right, Vector3.new(-.5, 3.875, .5)}} do
    assert((pivot:PointToObjectSpace(pair[1].WorldPosition) - pair[2]).Magnitude < .02,
        "Unexpected bind position for " .. pair[1].Name)
end
local camera = workspace.CurrentCamera
local focus = model:GetPivot().Position + Vector3.new(0, 4.1, 0)
camera.CameraType = Enum.CameraType.Scriptable
camera.FieldOfView = 38
camera.CFrame = CFrame.lookAt(focus + Vector3.new(7, 4.1, -13), focus)
camera.Focus = CFrame.new(focus)

local animation = Instance.new("Animation")
animation.AnimationId = game:GetService("AnimationClipProvider"):RegisterAnimationClip(clip)
local track = animator:LoadAnimation(animation)
track.Looped = true
local loops = {}
local timer = os.clock()
local connection = track.DidLoop:Connect(function()
    table.insert(loops, os.clock() - timer)
end)
track:Play(0)
while track.Length == 0 and os.clock() < timer + 5 do
    run.Heartbeat:Wait()
end
assert(math.abs(track.Length - 3) < .001, "Animator did not load the imported three-second clip")

local moving = {middle, top, left, right}
local initial = {middle.Transform, top.Transform, left.Transform, right.Transform}
local motion = {0, 0, 0, 0}
local maxStep, maxLocalOffset, maxAngle = 0, 0, 0
local previous
local samples = 0
local deadline = os.clock() + 9
while #loops < 2 and os.clock() < deadline do
    run.Heartbeat:Wait()
    local current = {}
    for i, bone in ipairs(moving) do
        local transform = bone.Transform
        current[i] = transform
        local _, absoluteAngle = transform:ToAxisAngle()
        maxAngle = math.max(maxAngle, math.abs(absoluteAngle))
        maxLocalOffset = math.max(maxLocalOffset, transform.Position.Magnitude)
        local _, angle = initial[i]:ToObjectSpace(transform):ToAxisAngle()
        motion[i] = math.max(motion[i], math.abs(angle))
        if previous then
            local _, step = previous[i]:ToObjectSpace(transform):ToAxisAngle()
            maxStep = math.max(maxStep, math.abs(step))
        end
    end
    local rootDelta = startRoot:ToObjectSpace(rootBone.Transform)
    local _, rootAngle = rootDelta:ToAxisAngle()
    assert(rootDelta.Position.Magnitude < .001 and math.abs(rootAngle) < .001, "Stem base moved")
    assert(planter.CFrame == startPot, "Planter moved")
    assert(math.abs(planter.Position.Y - planter.Size.Y / 2 - (floor.Position.Y + floor.Size.Y / 2)) < .001)
    previous = current
    samples += 1
end
connection:Disconnect()
assert(#loops == 2 and math.abs(loops[2] - loops[1] - 3) < .12, "DidLoop timing is off")
assert(math.min(table.unpack(motion)) > .025, "Expected motion on the stalk and both leaves")
assert(maxStep < .045, "Abrupt change between frames")
assert(maxLocalOffset < .004 and maxAngle < .145, "Joint offset or rotation exceeds the source clip")
assert(track.IsPlaying and track.Looped)
print(string.format("SUNFLOWER_PLAY PASS %.3f seconds, %.3f s between loops, %d samples, max step %.4f rad, local offset %.6f, pot planted",
    track.Length, loops[2] - loops[1], samples, maxStep, maxLocalOffset))
