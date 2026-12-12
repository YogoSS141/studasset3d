local GaitCases = {}
local RunService = game:GetService("RunService")

local function installPresentation(case)
    local rest = {}
    for _, item in case.rig:GetDescendants() do
        if item:IsA("Motor6D") then rest[item] = item.C0 end
    end
    function case.present(t)
        for joint, c0 in pairs(rest) do joint.C0 = c0 end
        case.show(t)
        if RunService:IsEdit() then
            for joint, c0 in pairs(rest) do
                joint.C0 = c0 * joint.Transform
                joint.Transform = CFrame.identity
            end
        end
    end
    return case
end

local function cloneRig(source, parent, name)
    local rig = source:Clone()
    rig.Name = name
    for _, item in rig:GetDescendants() do
        if item:IsA("BaseScript") or item:IsA("Animator") then
            item:Destroy()
        elseif item:IsA("BasePart") then
            item.CanCollide, item.CanTouch = false, false
        end
    end
    rig.Parent = parent
    return rig
end

local function captureSoles(rig, parts)
    local incoming, probes = {}, {}
    for _, item in rig:GetDescendants() do
        if item:IsA("Motor6D") and item.Part1 then incoming[item.Part1] = item end
    end
    for _, part in ipairs(parts) do
        local chain = {}
        local child = part
        while child ~= rig.PrimaryPart do
            local joint = assert(incoming[child], "No Motor6D chain for " .. part.Name)
            table.insert(chain, 1, joint)
            child = joint.Part0
        end
        probes[part.Name] = {chain = chain, part = part, offset = Vector3.new(0, -part.Size.Y / 2, 0)}
    end
    local function sole(name)
        local probe = probes[name]
        local frame = rig.PrimaryPart.CFrame
        for _, joint in ipairs(probe.chain) do frame = frame * joint.C0 * joint.Transform * joint.C1:Inverse() end
        return frame:PointToWorldSpace(probe.offset)
    end
    return probes, sole
end

local function attach(parent, child, point)
    local world = CFrame.new(point) * child.CFrame.Rotation
    local motor = Instance.new("Motor6D")
    motor.Name = child.Name .. " Joint"
    motor.Part0, motor.Part1 = parent, child
    motor.C0, motor.C1 = parent.CFrame:ToObjectSpace(world), child.CFrame:ToObjectSpace(world)
    motor.Parent = parent
    return motor
end

function GaitCases.bulldog(source, parent, origin, PawLock)
    local rig = cloneRig(source, parent, "Bulldog Turning QA")
    local root = assert(rig:FindFirstChild("Torso"), "Use the native bulldog with separate legs and paws")
    rig.PrimaryPart = root
    local parts, legParts, joints, feet, offsets = {}, {}, {}, {}, {}
    local phases = {RightFront = 0, LeftRear = 0.25, LeftFront = 0.5, RightRear = 0.75}
    for prefix, phase in pairs(phases) do
        local leg = assert(rig:FindFirstChild(prefix .. "Leg"), prefix)
        local sock = assert(rig:FindFirstChild(prefix .. "Sock"), prefix)
        local paw = assert(rig:FindFirstChild(prefix .. "Paw"), prefix)
        legParts[leg], legParts[sock], legParts[paw] = true, true, true
        local function edge(part, factor)
            return part.CFrame:PointToWorldSpace(Vector3.new(0, part.Size.Y * factor, 0))
        end
        table.insert(joints, attach(root, leg, edge(leg, 0.5)))
        table.insert(joints, attach(leg, sock, edge(sock, 0.5)))
        table.insert(joints, attach(sock, paw, edge(paw, 0.5)))
        local offset = Vector3.new(0, -paw.Size.Y / 2, 0)
        table.insert(parts, paw)
        table.insert(feet, {name = paw.Name, part = paw, offset = offset})
        offsets[paw.Name] = {point = root.CFrame:PointToObjectSpace(paw.CFrame:PointToWorldSpace(offset)),
            rotation = root.CFrame.Rotation:ToObjectSpace(paw.CFrame.Rotation), phase = phase}
    end
    for _, part in rig:GetDescendants() do
        if part:IsA("BasePart") and part ~= root then
            part.Anchored = false
            if not legParts[part] then
                local weld = Instance.new("WeldConstraint")
                weld.Part0, weld.Part1, weld.Parent = root, part, root
            end
        end
    end
    root.Anchored = true
    local _, sole = captureSoles(rig, parts)
    local apply = PawLock.new(rig, feet, function() return false end)
    local restRotation = root.CFrame.Rotation
    local speed, radius, duty, cycle = 2.25, 7, 0.54, 0.55
    local duration = math.pi * radius / (2 * speed)
    local function frame(t)
        local yaw = t * speed / radius
        local position = origin + Vector3.new(radius * (1 - math.cos(yaw)), 2.57, radius * math.sin(yaw))
        return CFrame.new(position) * CFrame.Angles(0, yaw, 0) * restRotation
    end
    local function show(t)
        root.CFrame = frame(t)
        for _, joint in ipairs(joints) do joint.Transform = CFrame.identity end
        local targets, planted = {}, {}
        for name, foot in pairs(offsets) do
            local phase = (t / cycle + foot.phase) % 1
            local start = t + (duty / 2 - phase) * cycle
            local from, to = frame(start), frame(start + cycle)
            planted[name] = phase < duty
            local swing = planted[name] and 0 or (phase - duty) / (1 - duty)
            local projected = from:Lerp(to, swing * swing * (3 - 2 * swing))
            local goal = projected:PointToWorldSpace(foot.point)
            targets[name] = {target = Vector3.new(goal.X, origin.Y + 0.34 * math.sin(math.pi * swing), goal.Z),
                orientation = projected.Rotation * foot.rotation}
        end
        apply({dt = 1 / 60, mode = "Moving", locomotionWeight = 1}, nil, targets)
        return planted
    end
    return installPresentation({rig = rig, show = show, sole = sole, feet = feet, duration = duration, groundY = origin.Y})
end

function GaitCases.rabbit(source, parent, origin, Motion)
    local rig = cloneRig(source, parent, "Rabbit Landing QA")
    local pose = Motion.keyframePose(rig, {idle = assert(rig:FindFirstChild("AlertIdle", true)),
        locomotion = assert(rig:FindFirstChild("BoundHop", true))})
    local root = rig.PrimaryPart
    local rotation = root.CFrame.Rotation
    local parts = {}
    local names = {"LeftFrontFoot", "RightFrontFoot", "LeftHindFoot", "RightHindFoot"}
    for _, name in ipairs(names) do table.insert(parts, assert(rig:FindFirstChild(name, true))) end
    local _, sole = captureSoles(rig, parts)
    local function show(t)
        local cycle = math.floor(t)
        local phase = t % 1
        local travel = 0.36 * phase + 0.94 * math.clamp((phase - 0.21) / 0.44, 0, 1)
        root.CFrame = CFrame.new(origin + Vector3.zAxis * (cycle * 1.3 + travel)) * rotation
        pose({mode = "Moving", idlePhase = 0, locomotionPhase = phase, locomotionWeight = 1})
        return phase
    end
    return installPresentation({rig = rig, show = show, sole = sole, feet = names, duration = 3, groundY = origin.Y})
end

function GaitCases.checkTurn(case)
    local anchors = {}
    local drift, height, windows, worstAt, subject = 0, 0, 0, 0, nil
    for index = 0, math.floor(case.duration * 60) do
        local t = index / 60
        local planted = case.show(t)
        for _, foot in ipairs(case.feet) do
            if planted[foot.name] then
                local p = case.sole(foot.name)
                if not anchors[foot.name] then windows += 1; anchors[foot.name] = p end
                local delta = p - anchors[foot.name]
                local slide = Vector2.new(delta.X, delta.Z).Magnitude
                if slide > drift then drift, worstAt, subject = slide, t, foot.part end
                height = math.max(height, math.abs(p.Y - case.groundY))
            else
                anchors[foot.name] = nil
            end
        end
    end
    return {passed = drift <= 0.10 and height <= 0.10 and windows >= 8,
        detail = string.format("90° turn · %.3f studs drift · %.3f height", drift, height),
        focusTime = worstAt, target = subject or case.feet[1].part}
end

function GaitCases.checkLanding(case)
    local flightCount, landingCount, drift, height = 0, 0, 0, 0
    local worstTime, worstName = 0.72, case.feet[1]
    for cycle = 0, case.duration - 1 do
        local airborne, frontAt, rearAt = false, nil, nil
        local anchors = {}
        for index = 0, 119 do
            local phase = case.show(cycle + index / 120)
            local front, rear = true, true
            local lowest = math.huge
            for i, name in ipairs(case.feet) do
                local p = case.sole(name)
                local gap = p.Y - case.groundY
                lowest = math.min(lowest, gap)
                if i <= 2 then front = front and math.abs(gap) <= 0.035
                else rear = rear and math.abs(gap) <= 0.035 end
                if (i <= 2 and phase >= 0.73) or (i > 2 and phase >= 0.96) then
                    anchors[name] = anchors[name] or p
                    local delta = p - anchors[name]
                    local slide = Vector2.new(delta.X, delta.Z).Magnitude
                    if slide > drift then drift, worstTime, worstName = slide, cycle + phase, name end
                    height = math.max(height, math.abs(gap))
                end
            end
            if phase > 0.28 and phase < 0.65 and lowest > 0.20 then airborne = true end
            if airborne and phase > 0.65 then
                if front and not frontAt then frontAt = phase end
                if rear and not rearAt then rearAt = phase end
            end
        end
        if airborne then flightCount += 1 end
        if frontAt and rearAt and frontAt < rearAt then landingCount += 1 end
    end
    return {passed = flightCount == case.duration and landingCount == case.duration and drift <= 0.10 and height <= 0.10,
        detail = string.format("%d/%d front-first landings · %.3f studs drift", landingCount, case.duration, drift),
        focusTime = worstTime, target = case.rig:FindFirstChild(worstName, true)}
end

return GaitCases
