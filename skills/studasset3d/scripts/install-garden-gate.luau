-- Run in the Studio Command Bar in Edit Mode after importing Voxel Garden Gate.glb.
-- The assembly extends the existing fence from Start Post toward its local -X.
local RunService = game:GetService("RunService")
assert(not RunService:IsRunning(), "Install the gate in Edit Mode")

local source = assert(workspace:FindFirstChild("Voxel Garden Gate"), "Import Voxel Garden Gate.glb first")
assert(not source:GetAttribute("GardenGateInstalled"), "The garden gate is already installed")
local imported = assert(source:FindFirstChildWhichIsA("MeshPart", true), "The gate mesh is missing")
assert((imported.Size - Vector3.new(4, 3, 1)).Magnitude < 0.01, "Keep the GLB import scale at 1")
local maps = assert(imported:FindFirstChildOfClass("SurfaceAppearance"), "Missing stud finish")
assert(maps.ColorMapContent ~= Content.none and maps.NormalMapContent ~= Content.none,
    "Import both the color texture and the stud normal map")

local fence = assert(workspace:FindFirstChild("Voxel Modular Fence"), "Assemble the modular fence first")
local latchPost = assert(fence:FindFirstChild("Start Post"), "The fence needs a Start Post")
local baseplate = assert(workspace:FindFirstChild("Baseplate"), "The test layout needs a Baseplate")
local latch = latchPost:GetPivot()
assert(latch.UpVector.Y > 0.999, "Place the latch post upright")
local bay = latch * CFrame.new(-6, 0, 0)
local space = OverlapParams.new()
space.FilterType = Enum.RaycastFilterType.Exclude
space.FilterDescendantsInstances = {baseplate, source, latchPost}
assert(#workspace:GetPartBoundsInBox(bay * CFrame.new(2.5, 2.4, -0.9), Vector3.new(7.3, 4.75, 9.6), space) == 0,
    "Clear the gate bay and its swing path before installation")

local gate = Instance.new("Model")
gate.Name = source.Name
gate.WorldPivot = bay
gate:SetAttribute("GardenGateInstalled", true)
gate:SetAttribute("Grid", 0.25)
gate:SetAttribute("PostSpacing", 6)
gate:SetAttribute("GateState", "Closed")
gate:SetAttribute("OpenDegrees", 90)

local hingePost = latchPost:Clone()
hingePost.Name = "Hinge Post"
hingePost:PivotTo(bay)
hingePost.Parent = gate

local closed = bay * CFrame.new(1.25, 0, 0)
local leaf = Instance.new("Model")
leaf.Name = "Gate Leaf"
leaf.WorldPivot = closed
leaf.Parent = gate

local visual = imported:Clone()
visual.Name = "Visual"
visual.Anchored = true
visual.CanCollide = false
visual.CanTouch = false
visual.CanQuery = false
-- Studio imports Blender's horizontal axes reversed. The brass hinge stays by the left post.
visual.CFrame = closed * CFrame.new(1.75, 2.25, 0) * CFrame.Angles(0, math.pi, 0)
visual.Parent = leaf

local function invisiblePart(name, size, frame, solid)
    local part = Instance.new("Part")
    part.Name = name
    part.Size = size
    part.CFrame = frame
    part.Anchored = true
    part.CanCollide = solid
    part.CanTouch = false
    part.CanQuery = solid
    part.Transparency = 1
    part.CastShadow = false
    part.Parent = gate
    return part
end

invisiblePart("Closed Barrier", Vector3.new(4.5, 3.75, 1), bay * CFrame.new(3, 1.875, 0), true)
invisiblePart("Open Barrier", Vector3.new(4, 3, 1),
    closed * CFrame.Angles(0, math.pi / 2, 0) * CFrame.new(1.75, 2.25, 0), false)
local mount = invisiblePart("Prompt Mount", Vector3.new(.25, .25, .25), bay * CFrame.new(3, 2.1, 0), false)
local prompt = Instance.new("ProximityPrompt")
prompt.Name = "Toggle Gate"
prompt.ObjectText = "Garden Gate"
prompt.ActionText = "Open"
prompt.MaxActivationDistance = 7
prompt.RequiresLineOfSight = false
prompt.Parent = mount

local controller = Instance.new("Script")
controller.Name = "Gate Controller"
controller.Source = [=[
local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local TweenService = game:GetService("TweenService")

local gate = script.Parent
local leaf = gate["Gate Leaf"]
local closedBarrier = gate["Closed Barrier"]
local openBarrier = gate["Open Barrier"]
local mount = gate["Prompt Mount"]
local prompt = mount["Toggle Gate"]
local hinge = leaf:GetPivot()
local swingCenter = hinge * CFrame.new(1.7, 2, -1.6)
local swingSize = Vector3.new(5.2, 4.2, 5.4)
local swingTime = 0.45
local open = false
local busy = false

local function occupied(frame, size)
    local characters = {}
    for _, player in Players:GetPlayers() do
        if player.Character then
            table.insert(characters, player.Character)
        end
    end
    if #characters == 0 then
        return false
    end
    local filter = OverlapParams.new()
    filter.FilterType = Enum.RaycastFilterType.Include
    filter.FilterDescendantsInstances = characters
    filter.MaxParts = 1
    return #workspace:GetPartBoundsInBox(frame, size, filter) > 0
end

local function swing(from, to, seconds, watchSwing)
    local elapsed = 0
    local angle = from
    repeat
        elapsed += RunService.Heartbeat:Wait()
        if watchSwing and occupied(swingCenter, swingSize) then
            return angle, false
        end
        local alpha = TweenService:GetValue(math.min(elapsed / seconds, 1),
            Enum.EasingStyle.Sine, Enum.EasingDirection.InOut)
        angle = from + (to - from) * alpha
        leaf:PivotTo(hinge * CFrame.Angles(0, angle, 0))
    until elapsed >= seconds
    return to, true
end

local function collidable(barrier, active)
    if not active then
        barrier.CanCollide = false
    end
    barrier.CanQuery = active
    barrier.CanCollide = active
end

prompt.Triggered:Connect(function(player)
    local character = player.Character
    local root = character and character:FindFirstChild("HumanoidRootPart")
    local humanoid = character and character:FindFirstChildOfClass("Humanoid")
    if busy or not root or not humanoid or humanoid.Health <= 0 then
        return
    end
    if (root.Position - mount.Position).Magnitude > prompt.MaxActivationDistance + .5
        or occupied(swingCenter, swingSize) then
        return
    end

    busy = true
    prompt.Enabled = false
    gate:SetAttribute("GateState", open and "Closing" or "Opening")
    collidable(closedBarrier, false)
    collidable(openBarrier, false)
    local from = open and math.pi / 2 or 0
    local to = open and 0 or math.pi / 2
    local angle, arrived = swing(from, to, swingTime, true)
    if arrived then
        open = not open
    else
        local distance = math.abs(angle - from) / (math.pi / 2)
        swing(angle, from, math.max(.08, distance * swingTime), false)
    end

    local barrier = open and openBarrier or closedBarrier
    while occupied(barrier.CFrame, barrier.Size) do
        task.wait(.1)
    end
    collidable(barrier, true)
    gate:SetAttribute("GateState", open and "Open" or "Closed")
    prompt.ActionText = open and "Close" or "Open"
    busy = false
    prompt.Enabled = true
end)
]=]
controller.Parent = gate

source:Destroy()
gate.Parent = workspace
game:GetService("Selection"):Set({ gate })
return gate:GetFullName()
