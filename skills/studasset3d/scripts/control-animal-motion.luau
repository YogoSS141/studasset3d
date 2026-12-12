local RunService = game:GetService("RunService")

local Motion = {}
local Controller = {}
Controller.__index = Controller

local activeRoots = setmetatable({}, { __mode = "k" })
local MAX_STEP = 1 / 120
local MAX_FRAME = 0.25
local MIN_BRAKING_DISTANCE = 0.00001
local TERRAIN_START_TURN_TOLERANCE = math.rad(8)

local function finite(value)
    return type(value) == "number" and math.abs(value) < math.huge
end

local function numberOption(options, name, default, allowZero)
    local value = options[name]
    if value == nil then
        return default
    end
    assert(finite(value) and (value > 0 or (allowZero and value == 0)),
        "Invalid " .. name)
    return value
end

local function approach(current, target, change)
    return current + math.clamp(target - current, -change, change)
end

local function horizontalDistance(a, b)
    return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function updateMotion(self, dt)
    local desiredSpeed = 0
    local travelLimit = math.huge
    local hasDestination = false

    if self._goal then
        if self._arrived then
            self._speed = 0
            self._startRemaining = 0
        else
            hasDestination = true
            if self._startRemaining > 0 then
                self._startRemaining = math.max(0, self._startRemaining - dt)
            else
                local dx, dz = self._goal.X - self._x, self._goal.Z - self._z
                local remaining = math.sqrt(dx * dx + dz * dz)
                local goalYaw = math.atan2(-dx, -dz)
                local angle = (goalYaw - self._yaw + math.pi) % (2 * math.pi) - math.pi
                local maxTurn = self._turnRate * dt
                local turn = math.clamp(angle * (1 - math.exp(-dt / self._turnResponse)), -maxTurn, maxTurn)
                self._yaw += turn

                local alignment = math.max(0, math.cos(angle - turn))
                local brakingDistance = math.clamp(remaining - self._arrivalRadius, 0, remaining)
                -- Keep approaching if Vector3 rounding still places the root outside the arrival radius.
                brakingDistance = math.max(brakingDistance, math.min(remaining, MIN_BRAKING_DISTANCE))
                local brakingSpeed = math.sqrt(2 * self._deceleration * brakingDistance)
                desiredSpeed = math.min(self._maxSpeed, brakingSpeed) * alignment
                if self._resolveSurface and self._speed == 0 and math.abs(angle - turn) > TERRAIN_START_TURN_TOLERANCE then
                    -- Turn toward the new waypoint before stepping away from a safe foothold.
                    desiredSpeed = 0
                end
                -- The closest point on this heading ends the step before it can move away from the goal.
                travelLimit = remaining * alignment
            end
        end
    end

    local change = desiredSpeed >= self._speed and self._acceleration or self._deceleration
    self._speed = approach(self._speed, desiredSpeed, change * dt)
    local distance = math.min(self._speed * dt, travelLimit)
    self._speed = distance / dt
    if distance > 0 then
        -- Accumulate small substeps at full precision before writing the engine's Vector3.
        local x = self._x - math.sin(self._yaw) * distance
        local z = self._z - math.cos(self._yaw) * distance
        local position = Vector3.new(x, self._position.Y, z)
        if self._resolveSurface then
            local supported, normal, reason, surfaceDistance = self._resolveSurface(position, self._position)
            if supported then
                distance = surfaceDistance or (supported - self._position).Magnitude
                position, self._surfaceNormal = supported, normal
            else
                distance, self._speed = 0, 0
                position, x, z = self._position, self._x, self._z
                self:ClearGoal()
                self._blockedReason = reason or "No support"
                hasDestination = false
            end
        end
        self._x, self._z, self._position = x, z, position
        if self._goal and horizontalDistance(self._goal, self._position) <= self._arrivalRadius then
            self._arrived = true
            self._speed = 0
            hasDestination = false
        end
    end
    self._distance += distance
    self._idlePhase = (self._idlePhase + dt / self._idleDuration) % 1
    local weightTarget = (hasDestination or self._speed > 0) and 1 or 0
    self._locomotionWeight = approach(self._locomotionWeight, weightTarget, dt / self._blendTime)
    return distance
end

function Controller:SetGoal(position)
    assert(not self._destroyed, "Controller has been destroyed")
    assert(typeof(position) == "Vector3" and finite(position.X) and finite(position.Z),
        "Goal must have finite X and Z coordinates")
    local goal = Vector3.new(position.X, self._position.Y, position.Z)
    local remaining = (goal - self._position).Magnitude
    if (not self._goal or self._arrived) and self._speed == 0 and remaining > self._arrivalRadius then
        self._startRemaining = self._startDelay * (1 - self._locomotionWeight)
    end
    self._goal = goal
    self._arrived = remaining <= self._arrivalRadius
    self._blockedReason = nil
end

function Controller:ClearGoal(stopImmediately)
    assert(not self._destroyed, "Controller has been destroyed")
    self._goal = nil
    self._arrived = false
    self._startRemaining = 0
    self._blockedReason = nil
    if self._resolveSurface and stopImmediately == true then self._speed = 0 end
end

function Controller:GetState()
    local mode = "Idle"
    if self._goal and not self._arrived then
        mode = self._startRemaining > 0 and "Starting" or "Moving"
    elseif self._speed > 0 then
        mode = "Braking"
    elseif self._locomotionWeight > 0 then
        mode = "Settling"
    end

    return {
        mode = mode,
        goal = self._goal,
        position = self._position,
        yaw = self._yaw,
        yawRate = self._yawRate,
        speed = self._speed,
        remainingDistance = self._goal and horizontalDistance(self._goal, self._position) or nil,
        distance = self._distance,
        arrived = self._arrived,
        idleWeight = 1 - self._locomotionWeight,
        locomotionWeight = self._locomotionWeight,
        idlePhase = self._idlePhase,
        locomotionPhase = (self._gaitDistance / self._stride) % 1,
        locomotionRate = self._locomotionRate,
        dt = self._dt,
        blockedReason = self._blockedReason,
    }
end

function Controller:Destroy()
    if self._destroyed then
        return
    end
    self._destroyed = true
    if self._connection then
        self._connection:Disconnect()
        self._connection = nil
    end
    activeRoots[self._root] = nil
    if self._idleTrack then
        self._idleTrack:Stop(0.1)
        self._moveTrack:Stop(0.1)
        self._idleTrack.Looped = self._idleWasLooped
        self._moveTrack.Looped = self._moveWasLooped
    end
    if self._onDestroy then
        self._onDestroy()
    end
end

function Controller:_step(elapsed)
    if self._destroyed then
        return
    end
    if not self._root.Anchored or not self._root:IsDescendantOf(self._model)
        or not self._model:IsDescendantOf(workspace) then
        self:Destroy()
        return
    end

    local dt = math.min(elapsed, MAX_FRAME)
    if dt == 0 then
        return
    end
    local startYaw, startPosition = self._yaw, self._position
    local steps = math.ceil(dt / MAX_STEP)
    local distance = 0
    for _ = 1, steps do
        distance += updateMotion(self, dt / steps)
    end
    self._dt = dt
    self._yawRate = (self._yaw - startYaw) / dt
    local gaitDistance = math.max(distance, math.abs(self._yaw - startYaw) * self._turnStepRadius)
    self._gaitDistance += gaitDistance
    self._locomotionRate = gaitDistance / dt * self._locomotionDuration / self._stride

    if self._position ~= startPosition or self._yaw ~= startYaw then
        if self._surfaceNormal then
            local normal = self._surfaceNormal
            local horizontal = CFrame.Angles(0, self._yaw, 0).LookVector
            local tangent = horizontal - Vector3.yAxis * horizontal:Dot(normal) / normal.Y
            self._root.CFrame = CFrame.lookAlong(self._position, tangent, normal) * self._surfaceLocalRotation
        else
            self._root.CFrame = CFrame.new(self._position)
                * CFrame.Angles(0, self._yaw - self._startYaw, 0) * self._startRotation
        end
    end
    if self._pose then
        local ok, reason = pcall(self._pose, self:GetState())
        if not ok then
            self:Destroy()
            error(reason, 0)
        end
    else
        self._idleTrack:AdjustWeight(1 - self._locomotionWeight, 0)
        self._moveTrack:AdjustWeight(self._locomotionWeight, 0)
        self._moveTrack:AdjustSpeed(self._locomotionRate)
    end
end

function Controller:Step(dt)
    assert(self._manual, "Step is available when manual = true")
    assert(finite(dt) and dt >= 0, "Step expects a finite nonnegative delta")
    self:_step(dt)
end

function Motion.new(options)
    assert(type(options) == "table", "Controller options are required")
    local model = options.model
    assert(typeof(model) == "Instance" and model:IsA("Model") and model:IsDescendantOf(workspace),
        "model must be a Model in Workspace")
    local root = options.root or model.PrimaryPart
    assert(typeof(root) == "Instance" and root:IsA("BasePart") and root.Anchored
        and root:IsDescendantOf(model), "root must be an anchored BasePart in the model")
    assert(not activeRoots[root], "Root already has an animal motion controller")
    for _, instance in model:GetDescendants() do
        assert(not instance:IsA("BasePart") or instance.AssemblyRootPart == root,
            "Every part must belong to the anchored root assembly: " .. instance.Name)
    end

    for _, instance in root:GetConnectedParts(true) do
        assert(instance:IsDescendantOf(model), "Disconnect external assembly member: " .. instance:GetFullName())
    end

    local context = options.context or "Server"
    assert((context == "Server" and RunService:IsServer())
        or (context == "ClientPreview" and RunService:IsClient()),
        "Create the controller on the server or specify ClientPreview for a client-created rig")
    assert(options.manual == nil or type(options.manual) == "boolean", "manual must be a boolean")
    assert(options.onDestroy == nil or type(options.onDestroy) == "function", "onDestroy must be a function")
    assert(options.resolveSurface == nil or type(options.resolveSurface) == "function", "resolveSurface must be a function")

    local pose = options.pose
    local idleTrack, moveTrack = options.idleTrack, options.locomotionTrack
    if pose then
        assert(type(pose) == "function" and idleTrack == nil and moveTrack == nil,
            "Use a pose callback or two dedicated animation tracks")
    else
        assert(not options.manual, "Manual mode requires a pose callback for deterministic animation")
        assert(typeof(idleTrack) == "Instance" and idleTrack:IsA("AnimationTrack")
            and typeof(moveTrack) == "Instance" and moveTrack:IsA("AnimationTrack") and idleTrack ~= moveTrack,
            "Supply a pose callback or two distinct AnimationTracks")
        assert(not idleTrack.IsPlaying and not moveTrack.IsPlaying, "AnimationTracks must start stopped")
        assert(idleTrack.Priority == moveTrack.Priority, "AnimationTracks must share a priority")
    end

    local forwardYaw = options.forwardYaw or 0
    assert(finite(forwardYaw), "forwardYaw must be in radians")
    local forward = (root.CFrame * CFrame.Angles(0, forwardYaw, 0)).LookVector
    assert(Vector3.new(forward.X, 0, forward.Z).Magnitude > 0.001, "The root's forward axis must have a horizontal component")
    local yaw = math.atan2(-forward.X, -forward.Z)
    local self = setmetatable({
        _model = model,
        _root = root,
        _manual = options.manual or false,
        _pose = pose,
        _onDestroy = options.onDestroy,
        _idleTrack = idleTrack,
        _moveTrack = moveTrack,
        _maxSpeed = numberOption(options, "maxSpeed", 5),
        _acceleration = numberOption(options, "acceleration", 8),
        _deceleration = numberOption(options, "deceleration", 12),
        _turnRate = numberOption(options, "turnRate", math.rad(240)),
        _turnResponse = numberOption(options, "turnResponse", 0.10),
        _turnStepRadius = numberOption(options, "turnStepRadius", 0, true),
        _arrivalRadius = numberOption(options, "arrivalRadius", 0.025),
        _blendTime = numberOption(options, "blendTime", 0.22),
        _startDelay = numberOption(options, "startDelay", 0, true),
        _stride = numberOption(options, "stride", 1),
        _locomotionDuration = numberOption(options, "locomotionDuration", 1),
        _idleDuration = numberOption(options, "idleDuration", 3),
        _position = root.Position,
        _x = root.Position.X,
        _z = root.Position.Z,
        _startRotation = root.CFrame.Rotation,
        _resolveSurface = options.resolveSurface,
        _surfaceLocalRotation = CFrame.Angles(0, -yaw, 0) * root.CFrame.Rotation,
        _startYaw = yaw,
        _yaw = yaw,
        _yawRate = 0,
        _startRemaining = 0,
        _arrived = false,
        _speed = 0,
        _distance = 0,
        _gaitDistance = 0,
        _locomotionWeight = 0,
        _locomotionRate = 0,
        _idlePhase = 0,
        _dt = 0,
    }, Controller)

    if idleTrack then
        self._idleWasLooped, self._moveWasLooped = idleTrack.Looped, moveTrack.Looped
        idleTrack.Looped, moveTrack.Looped = true, true
        idleTrack:Play(0, 1, 1)
        moveTrack:Play(0, 0, 0)
    end
    activeRoots[root] = self
    if not self._manual then
        self._connection = RunService.PreSimulation:Connect(function(dt)
            self:_step(dt)
        end)
    end
    return self
end

-- Local preview for the editable clips bundled with the animal motion gallery.
local function clipSampler(clip, root, children, rest)
    assert(typeof(clip) == "Instance" and clip:IsA("KeyframeSequence"), "Use an editable KeyframeSequence")
    local channels = {}
    local frames = clip:GetKeyframes()
    table.sort(frames, function(a, b)
        return a.Time < b.Time
    end)
    assert(#frames >= 2 and frames[1].Time == 0 and frames[#frames].Time > 0,
        clip.Name .. " needs a zero-time keyframe and a positive duration")
    local duration = frames[#frames].Time
    local function record(parentPose, parentPart, time)
        for _, pose in ipairs(parentPose:GetChildren()) do
            if not pose:IsA("Pose") then continue end
            local joint = children[parentPart] and children[parentPart][pose.Name]
            assert(joint, "No Motor6D for " .. pose.Name .. " under " .. parentPart.Name)
            channels[joint] = channels[joint] or {}
            local channel = channels[joint]
            local transform = rest[joint]:Lerp(pose.CFrame, math.clamp(pose.Weight, 0, 1))
            if #channel > 0 and channel[#channel].time == time then
                channel[#channel].frame = transform
            else
                channel[#channel + 1] = {time = time, frame = transform}
            end
            record(pose, joint.Part1, time)
        end
    end
    for _, key in ipairs(frames) do
        local rootPose = key:FindFirstChild(root.Name)
        assert(rootPose and rootPose:IsA("Pose"), clip.Name .. " needs root pose " .. root.Name)
        record(rootPose, root, key.Time)
    end
    assert(next(channels), clip.Name .. " has no poses linked to the rig")
    return function(joint, phase)
        local channel = channels[joint]
        if not channel then return rest[joint] end
        local time = math.clamp(phase, 0, 1) * duration
        if time <= channel[1].time then return channel[1].frame end
        if time >= channel[#channel].time then return channel[#channel].frame end
        local first, last = 1, #channel
        while last - first > 1 do
            local middle = math.floor((first + last) / 2)
            if time < channel[middle].time then last = middle else first = middle end
        end
        local a, b = channel[first], channel[last]
        return a.frame:Lerp(b.frame, (time - a.time) / (b.time - a.time))
    end
end

function Motion.keyframePose(model, clips)
    assert(typeof(model) == "Instance" and model:IsA("Model") and model.PrimaryPart,
        "Choose a Motor6D Model with a PrimaryPart")
    assert(type(clips) == "table", "Supply idle and locomotion sequences")
    local root = model.PrimaryPart
    local rest, children = {}, {}
    for _, joint in ipairs(model:GetDescendants()) do
        if not joint:IsA("Motor6D") then continue end
        assert(joint.Part0 and joint.Part0:IsDescendantOf(model)
            and joint.Part1 and joint.Part1:IsDescendantOf(model), "Each motor must belong to the rig")
        children[joint.Part0] = children[joint.Part0] or {}
        local siblings = children[joint.Part0]
        assert(not siblings[joint.Part1.Name], "Use unique pose names under " .. joint.Part0.Name)
        siblings[joint.Part1.Name] = joint
        rest[joint] = joint.Transform
    end
    local idle = clipSampler(clips.idle, root, children, rest)
    local locomotion = clipSampler(clips.locomotion, root, children, rest)
    local lower = clips.lower and clipSampler(clips.lower, root, children, rest)
    local rise = clips.rise and clipSampler(clips.rise, root, children, rest)
    local function apply(state)
        for joint in pairs(rest) do
            if lower and state.mode == "Starting" then
                joint.Transform = lower(joint, state.locomotionWeight)
            elseif rise and state.mode == "Settling" then
                joint.Transform = rise(joint, state.idleWeight)
            else
                joint.Transform = idle(joint, state.idlePhase):Lerp(locomotion(joint, state.locomotionPhase),
                    state.locomotionWeight)
            end
        end
    end
    local function restore()
        for joint, transform in pairs(rest) do
            if joint.Parent then joint.Transform = transform end
        end
    end
    return apply, restore
end

return Motion
