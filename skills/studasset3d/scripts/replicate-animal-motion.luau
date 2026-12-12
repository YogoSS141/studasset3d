local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")

local Replication = {}
local ATTRIBUTE = "StudAsset3DMotionFrame"
local SCHEMA = 1

local function timing(rig, options)
    assert(typeof(rig) == "Instance" and rig:IsA("Model") and rig.PrimaryPart, "Use a Model with a root")
    local idleDuration = options.idleDuration or 3
    local walkDuration = options.locomotionDuration or 1
    local rate = options.rate or 12
    assert(idleDuration > 0 and walkDuration > 0 and rate >= 4 and rate <= 30, "Use positive clip durations and a rate of 4–30 Hz")
    return idleDuration, walkDuration, 1 / rate
end

function Replication.publisher(rig, options)
    assert(RunService:IsServer() and RunService:IsRunning(), "Publish from the running server")
    local idleDuration, walkDuration, interval = timing(rig, options)
    assert(rig.PrimaryPart.Anchored, "The server needs an anchored root")
    assert(rig:GetAttribute(ATTRIBUTE) == nil, "This rig already has a motion publisher")
    local sentAt = -math.huge
    local prevAt, prevWeight, signature, active = nil, 0, nil, true
    local count = 0

    local function publish(state)
        if not active then return end
        if not rig:IsDescendantOf(workspace) then return end
        local now = workspace:GetServerTimeNow()
        local weightRate = prevAt and now > prevAt and (state.locomotionWeight - prevWeight) / (now - prevAt) or 0
        prevAt, prevWeight = now, state.locomotionWeight
        local names = {}
        for name in pairs(state.pawLocks or {}) do table.insert(names, name) end
        table.sort(names)
        local stamp = table.concat({state.mode, state.routeStatus or "", table.concat(names, ",")}, "|")
        -- Keep event-driven snapshots useful without allowing a changing contact set to flood replication.
        if now - sentAt < (stamp == signature and interval or interval / 2) then return end
        sentAt, signature = now, stamp
        count += 1
        local paws = {}
        for _, name in ipairs(names) do
            local lock = state.pawLocks[name]
            local frame = CFrame.new(lock.target) * lock.orientation
            paws[name] = {frame:GetComponents()}
        end
        rig:SetAttribute(ATTRIBUTE, HttpService:JSONEncode({SCHEMA, now, count, state.mode,
            state.locomotionWeight, weightRate, state.idlePhase, state.locomotionPhase,
            state.locomotionRate / walkDuration, state.speed, state.yawRate, state.routeStatus or "",
            state.replans or 0, idleDuration, interval, paws, {rig.PrimaryPart.CFrame:GetComponents()}}))
    end

    return publish, function()
        if not active then return end
        active = false
        if rig.Parent then rig:SetAttribute(ATTRIBUTE, nil) end
    end
end

local function decode(raw)
    if type(raw) ~= "string" then return nil end
    local ok, data = pcall(HttpService.JSONDecode, HttpService, raw)
    if not ok or type(data) ~= "table" or data[1] ~= SCHEMA or type(data[16]) ~= "table" or type(data[17]) ~= "table" then return nil end
    local locks = {}
    for name, values in pairs(data[16]) do
        local frame = CFrame.new(table.unpack(values))
        locks[name] = {target = frame.Position, orientation = frame.Rotation}
    end
    return {time = data[2], count = data[3], mode = data[4], weight = data[5], weightRate = data[6],
        idlePhase = data[7], locomotionPhase = data[8], cyclesPerSecond = data[9], speed = data[10],
        yawRate = data[11], routeStatus = data[12], replans = data[13], idleDuration = data[14], interval = data[15],
        locks = locks, root = CFrame.new(table.unpack(data[17]))}
end

local function gaitPhase(first, second, time)
    local elapsed = math.max(0, time - first.time)
    local moving = first.mode == "Moving" or first.mode == "Braking"
    if not moving then return first.locomotionPhase end
    if not second or first.mode ~= second.mode then
        return (first.locomotionPhase + math.min(elapsed, first.interval) * first.cyclesPerSecond) % 1
    end
    local duration = second.time - first.time
    local advance = second.locomotionPhase - first.locomotionPhase
    local predicted = duration * (first.cyclesPerSecond + second.cyclesPerSecond) / 2
    advance += math.round(predicted - advance)
    return (first.locomotionPhase + advance * math.clamp(elapsed / duration, 0, 1)) % 1
end

function Replication.renderer(rig, options)
    assert(RunService:IsClient() and RunService:IsRunning(), "Render poses on a running client")
    assert(type(options.bind) == "function", "Bind the shared pose to the visual rig on each client")
    local visual = assert(rig:Clone(), "The server rig must be Archivable")
    visual.Name = rig.Name .. " Visual"
    for _, item in visual:GetDescendants() do
        if item:IsA("BaseScript") or item:IsA("Animator") then
            item:Destroy()
        elseif item:IsA("BasePart") then
            item.CanCollide, item.CanTouch, item.CanQuery = false, false, false
        end
    end
    local ok, pose, restore, lockPaws = pcall(options.bind, visual)
    if not ok or type(pose) ~= "function" then
        visual:Destroy()
        error(ok and "Binding must return a pose callback" or pose, 2)
    end
    local hidden = {}
    local function showOriginal()
        visual.Parent = nil
        for part, transparency in pairs(hidden) do
            if part.Parent then part.LocalTransparencyModifier = transparency end
        end
        table.clear(hidden)
    end
    local function showVisual()
        if visual.Parent then return end
        for _, part in rig:GetDescendants() do
            if part:IsA("BasePart") then
                hidden[part] = part.LocalTransparencyModifier
                part.LocalTransparencyModifier = 1
            end
        end
        visual.Parent = workspace
    end
    local history, active = {}, true
    local function capture()
        local received = decode(rig:GetAttribute(ATTRIBUTE))
        if not received then
            table.clear(history)
            showOriginal()
            if restore then restore() end
            return
        end
        local latest = history[#history]
        if not latest or received.time > latest.time then
            table.insert(history, received)
            if #history > 12 then table.remove(history, 1) end
        end
    end
    local changed = rig:GetAttributeChangedSignal(ATTRIBUTE):Connect(capture)
    capture()
    local update
    local function stop()
        if not active then return end
        active = false
        changed:Disconnect()
        if update then update:Disconnect() end
        showOriginal()
        visual:Destroy()
    end
    update = RunService.PreSimulation:Connect(function(dt)
        if not rig:IsDescendantOf(workspace) then stop(); return end
        if #history == 0 then return end
        local time = workspace:GetServerTimeNow() - history[1].interval * 3
        if not visual.Parent then
            -- Wait for a usable span before handing off from the original rig.
            if #history < 2 or time < history[1].time - history[1].interval
                or history[#history].time < time - history[1].interval then return end
        end
        while #history > 1 and history[2].time <= time do table.remove(history, 1) end
        local frame, following = history[1], history[2]
        local age = math.clamp(time - frame.time, 0, frame.interval)
        local weight = math.clamp(frame.weight + frame.weightRate * age, 0, 1)
        local root = frame.root
        if following then
            local alpha = math.clamp((time - frame.time) / (following.time - frame.time), 0, 1)
            root = frame.root:Lerp(following.root, alpha)
            if following.mode == frame.mode then weight = frame.weight + (following.weight - frame.weight) * alpha end
        end
        visual.PrimaryPart.CFrame = root
        showVisual()
        local state = {mode = frame.mode, routeStatus = frame.routeStatus, replans = frame.replans,
            idlePhase = (frame.idlePhase + age / frame.idleDuration) % 1,
            locomotionPhase = gaitPhase(frame, following, time),
            locomotionWeight = weight, idleWeight = 1 - weight, speed = frame.speed, yawRate = frame.yawRate,
            position = root.Position, dt = dt, serverTime = frame.time, frame = frame.count, pawLocks = frame.locks}
        pose(state)
        if lockPaws then lockPaws(state, nil, frame.locks) end
        if options.onPose then options.onPose(state) end
    end)
    return stop, visual
end

return Replication
