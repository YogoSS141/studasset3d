local PathfindingService = game:GetService("PathfindingService")

local Terrain = {}
local Controller = {}
Controller.__index = Controller

local FLOOR_SEAM = 0.08
local CAST_SKIN = 0.03
local NAVIGATION_MARGIN = 1

local function finite(value)
    return type(value) == "number" and math.abs(value) < math.huge
end

local function finiteVector(value)
    return typeof(value) == "Vector3" and finite(value.X) and finite(value.Y) and finite(value.Z)
end

local function positiveOption(options, name, default)
    local value = options[name]
    if value == nil then return default end
    assert(finite(value) and value > 0, "Invalid " .. name)
    return value
end

local function horizontalDistance(a, b)
    return Vector3.new(a.X - b.X, 0, a.Z - b.Z).Magnitude
end

local function buildPawProbes(model, root, probes)
    local chains, incoming = {}, {}
    if #probes == 0 then return chains end

    for _, instance in model:GetDescendants() do
        if instance:IsA("Motor6D") and instance.Part0 and instance.Part1 then
            assert(not incoming[instance.Part1], "Each paw's Motor6D tree needs unique parents")
            incoming[instance.Part1] = instance
        end
    end

    for _, probe in ipairs(probes) do
        local name = probe.name
        local part = probe.part
        local offset = probe.offset or Vector3.zero
        assert(type(name) == "string" and name ~= "" and not chains[name], "Use unique paw names")
        assert(typeof(part) == "Instance" and part:IsA("BasePart") and part:IsDescendantOf(model),
            "Each paw probe needs a part in the rig")
        assert(finiteVector(offset), "Paw offsets must be finite local Vector3 values")
        local chain, visited = {}, {}
        while part ~= root do
            local joint = incoming[part]
            assert(joint and not visited[part], "Paw probe needs a Motor6D chain to the root: " .. name)
            visited[part] = true
            table.insert(chain, 1, joint)
            part = joint.Part0
        end
        chains[name] = { offset = offset, joints = chain }
    end
    return chains
end

function Controller:_withRouteState(state)
    state.routeStatus = self._routeStatus
    state.routeReason = self._routeReason
    state.routeGoal = self._routeGoal
    state.waypointIndex = self._waypointIndex
    state.waypointCount = #self._waypoints
    state.arrived = self._routeStatus == "Arrived"
    state.groundPosition = self._ground.Position
    state.groundNormal = self._ground.Normal
    state.paws = table.clone(self._paws)
    state.pawLocks = table.clone(self._pawLocks)
    state.replans = self._replans
    return state
end

function Controller:_advanceWaypoint()
    self._waypointIndex += 1
    local waypoint = self._waypoints[self._waypointIndex]
    if not waypoint then
        self._waypointIndex = #self._waypoints
        local heightError = math.abs(self._ground.Position.Y - self._destinationY)
        if heightError <= self._arrivalHeightTolerance then
            self._routeStatus = "Arrived"
        else
            self._routeStatus = "Blocked"
            self._routeReason = "Reached the goal XZ at a different support height"
        end
        return
    end
    self._motion:SetGoal(waypoint)
end

function Controller:_applyPose(state)
    if self._routeStatus == "Following" then
        if state.blockedReason then
            self:_handleObstruction(state.blockedReason)
        elseif state.arrived then
            self:_advanceWaypoint()
            state = self._motion:GetState()
        end
    end

    self._pose(state)
    if self._lockPaws then
        self._pawLocks = self._lockPaws(state, self._groundAt)
    end
    local paws = {}
    for name, probe in pairs(self._pawProbes) do
        -- Transform writes do not update the parts until after PreSimulation.
        local frame = self._root.CFrame
        for _, joint in ipairs(probe.joints) do
            frame = frame * joint.C0 * joint.Transform * joint.C1:Inverse()
        end
        local position = frame:PointToWorldSpace(probe.offset)
        local ground = self._groundAt(position)
        local previous = self._paws[name]
        paws[name] = table.freeze({
            position = position,
            groundPosition = ground and ground.Position,
            height = ground and (position.Y - ground.Position.Y),
            horizontalDrift = previous and horizontalDistance(position, previous.position) or 0,
        })
    end
    self._paws = paws
    if self._onSample then self._onSample(self:_withRouteState(state)) end
end

function Controller:_beginRoute(stopImmediately)
    assert(self._routeStatus ~= "Destroyed", "Controller has been destroyed")
    self._version += 1
    self._motion:ClearGoal(stopImmediately)
    self._waypoints = {}
    self._waypointIndex = 0
    self._routeGoal = nil
    self._routeReason = nil
    self._replans = 0
    self._canReplan = false
    return self._version
end

function Controller:_acceptRoute(waypoints, goal, destination)
    self._waypoints = waypoints
    self._routeGoal = goal
    self._destinationY = destination.Y
    self._routeReason = nil
    self._routeStatus = "Following"
    self:_advanceWaypoint()
end

function Controller:_planGoal(goal, version)
    local start, destination = self._ground.Position, self._groundAt(goal)
    if not destination or destination.Normal.Y < self._minNormalY then
        return false, "Goal has no walkable support"
    end
    if horizontalDistance(start, goal) <= self._arrivalRadius
        and math.abs(start.Y - destination.Position.Y) <= FLOOR_SEAM then
        self:_acceptRoute({}, goal, destination.Position)
        return true
    end

    local path
    local ok, failure = pcall(function()
        path = PathfindingService:CreatePath(self._agentParameters)
        local lift = Vector3.yAxis * CAST_SKIN
        path:ComputeAsync(start + lift, destination.Position + lift)
    end)
    local waypoints = ok and path.Status == Enum.PathStatus.Success and path:GetWaypoints() or nil
    if path then path:Destroy() end
    if version ~= self._version then return false, "Route request was superseded" end
    if not ok then return false, "Path computation failed: " .. tostring(failure) end
    if not waypoints or #waypoints == 0 then return false, "No walking path" end

    local route = {}
    local previous = self._motion:GetState().position
    for _, waypoint in ipairs(waypoints) do
        if waypoint.Action ~= Enum.PathWaypointAction.Walk then
            return false, "Path requires an unsupported action"
        end
        if horizontalDistance(waypoint.Position, previous) > self._arrivalRadius then
            table.insert(route, waypoint.Position)
            previous = waypoint.Position
        end
    end
    -- Runtime support checks govern the exact final approach to the requested point.
    table.insert(route, destination.Position)
    self:_acceptRoute(route, goal, destination.Position)
    return true
end

function Controller:_handleObstruction(reason)
    self._routeReason = reason
    if not self._canReplan or self._replans >= self._maxReplans then
        self._routeStatus = "Blocked"
        return
    end

    self._routeStatus = "Replanning"
    self._replans += 1
    local version, goal = self._version, self._routeGoal
    task.delay(self._replanDelay, function()
        if version ~= self._version then return end
        local found, failure = self:_planGoal(goal, version)
        if version == self._version and not found then
            self:_handleObstruction(failure)
        end
    end)
end

function Controller:SetGoal(goal)
    assert(finiteVector(goal), "Goal must be a finite world-space Vector3 on the support surface")
    local version = self:_beginRoute(true)
    self._routeGoal = goal
    self._canReplan = true
    self._routeStatus = "Planning"
    local found, reason = self:_planGoal(goal, version)
    if version == self._version and not found then
        self._routeStatus = "NoPath"
        self._routeReason = reason
    end
    return found, reason
end

function Controller:SetWaypoints(points)
    assert(type(points) == "table" and #points > 0, "Supply a nonempty waypoint array")
    for _, point in ipairs(points) do
        assert(finiteVector(point), "Waypoints must be finite world-space Vector3 values")
    end
    local route = table.clone(points)
    local goal = route[#route]
    local support = self._groundAt(goal)
    self:_beginRoute(true)
    if not support or support.Normal.Y < self._minNormalY then
        self._routeStatus = "NoPath"
        self._routeReason = "Goal has no walkable support"
        self._routeGoal = goal
        return false, self._routeReason
    end
    self:_acceptRoute(route, goal, support.Position)
    return true
end

function Controller:ClearGoal(stopImmediately)
    self:_beginRoute(stopImmediately)
    self._routeStatus = "Idle"
end

function Controller:GetState()
    return self:_withRouteState(self._motion:GetState())
end

function Controller:Step(dt)
    self._motion:Step(dt)
end

function Controller:Destroy()
    self._motion:Destroy()
end

function Terrain.new(Motion, options)
    assert(type(Motion) == "table" and type(Motion.new) == "function", "Supply the AnimalMotion module")
    assert(type(options) == "table" and type(options.pose) == "function", "Supply options with a procedural pose")
    assert(options.onSample == nil or type(options.onSample) == "function", "onSample must be a function")
    assert(options.onDestroy == nil or type(options.onDestroy) == "function", "onDestroy must be a function")
    assert(options.pawProbes == nil or type(options.pawProbes) == "table", "pawProbes must be an array")
    assert(options.lockPaws == nil or type(options.lockPaws) == "function", "lockPaws must be a function")
    assert(options.canMove == nil or type(options.canMove) == "function", "canMove must be a function")
    assert(options.checkOverlappingObstacles == nil or type(options.checkOverlappingObstacles) == "boolean",
        "checkOverlappingObstacles must be a boolean")
    local model = options.model
    assert(typeof(model) == "Instance" and model:IsA("Model"), "Supply a Model")
    local root = options.root or model.PrimaryPart
    assert(typeof(root) == "Instance" and root:IsA("BasePart"), "Supply an assembly root")

    local radius = positiveOption(options, "agentRadius", 2)
    local height = positiveOption(options, "agentHeight", 5)
    local slope = positiveOption(options, "maxSlope", 35)
    assert(slope < 90, "maxSlope must be below 90 degrees")
    local slopeRatio = math.tan(math.rad(slope))
    local minNormalY = math.cos(math.rad(slope))
    local castBottom = math.sqrt(2) * radius * slopeRatio + FLOOR_SEAM + CAST_SKIN
    assert(height > castBottom, "agentHeight must cover the sweep above the configured slope")
    local castSize = Vector3.new(radius * 2, height - castBottom, radius * 2)
    local searchDepth = positiveOption(options, "groundSearchDepth", 4)
    local arrivalRadius = positiveOption(options, "arrivalRadius", 0.025)
    local maxReplans = options.maxReplans
    if maxReplans == nil then maxReplans = 0 end
    assert(finite(maxReplans) and maxReplans >= 0 and maxReplans % 1 == 0, "maxReplans must be a nonnegative integer")
    local params = RaycastParams.new()
    params.FilterType = Enum.RaycastFilterType.Exclude
    params.FilterDescendantsInstances = { model }
    params.IgnoreWater = true
    params.RespectCanCollide = true
    params.CollisionGroup = options.collisionGroup or root.CollisionGroup

    local clearanceOverlap
    if options.checkOverlappingObstacles then
        clearanceOverlap = OverlapParams.new()
        clearanceOverlap.FilterType = params.FilterType
        clearanceOverlap.FilterDescendantsInstances = params.FilterDescendantsInstances
        clearanceOverlap.RespectCanCollide = params.RespectCanCollide
        clearanceOverlap.CollisionGroup = params.CollisionGroup
        clearanceOverlap.MaxParts = 1
    end

    local function groundAt(point)
        return workspace:Raycast(point + Vector3.yAxis, -2 * Vector3.yAxis, params)
    end

    local initialGround = workspace:Raycast(root.Position, -Vector3.yAxis * searchDepth, params)
    assert(initialGround and initialGround.Normal.Y >= minNormalY, "Place the root over a walkable support")
    local groundOffset = positiveOption(options, "groundOffset",
        (root.Position - initialGround.Position):Dot(initialGround.Normal))
    local self = setmetatable({
        _root = root,
        _pose = options.pose,
        _lockPaws = options.lockPaws,
        _onSample = options.onSample,
        _pawProbes = buildPawProbes(model, root, options.pawProbes or {}),
        _paws = {},
        _pawLocks = {},
        _ground = initialGround,
        _groundAt = groundAt,
        _minNormalY = minNormalY,
        _arrivalRadius = arrivalRadius,
        _arrivalHeightTolerance = FLOOR_SEAM + arrivalRadius * slopeRatio,
        _agentParameters = {
            -- Keep the round navigation agent outside the corners of the square runtime sweep.
            AgentRadius = math.ceil(math.sqrt(2) * radius + NAVIGATION_MARGIN),
            AgentHeight = math.ceil(height),
            AgentCanJump = false,
            AgentCanClimb = false,
        },
        _routeStatus = "Idle",
        _replans = 0,
        _maxReplans = maxReplans,
        _replanDelay = positiveOption(options, "replanDelay", 0.5),
        _version = 0,
        _waypoints = {},
        _waypointIndex = 0,
    }, Controller)

    local motionOptions = table.clone(options)
    motionOptions.pose = function(state) self:_applyPose(state) end
    motionOptions.onDestroy = function()
        self._version += 1
        self._routeStatus = "Destroyed"
        if options.onDestroy then options.onDestroy() end
    end
    motionOptions.resolveSurface = function(candidate, previous)
        local ground = self._ground.Position
        local allowance = horizontalDistance(candidate, previous) * slopeRatio + FLOOR_SEAM
        local probe = Vector3.new(candidate.X, ground.Y + allowance + CAST_SKIN, candidate.Z)
        local hit = workspace:Raycast(probe, -Vector3.yAxis * (2 * allowance + CAST_SKIN), params)
        if not hit or math.abs(hit.Position.Y - ground.Y) > allowance + CAST_SKIN then
            return nil, nil, "Support has a gap or a height discontinuity"
        end
        if hit.Normal.Y < minNormalY then return nil, nil, "Support is too steep" end

        local center = ground + Vector3.yAxis * ((castBottom + height) / 2)
        local sweep = hit.Position - ground
        if sweep.Magnitude > 0 then
            -- A shape cast can miss an obstacle already touching the sweep at its start.
            local obstruction = workspace:Blockcast(CFrame.new(center), castSize, sweep, params)
            if obstruction or (clearanceOverlap
                and #workspace:GetPartBoundsInBox(CFrame.new(center + sweep), castSize, clearanceOverlap) > 0) then
                return nil, nil, "Obstacle intersects the walking clearance"
            end
        end
        if options.canMove then
            local allowed, reason = options.canMove(ground, hit.Position)
            if not allowed then return nil, nil, reason or "The motion constraint blocked the next step" end
        end
        self._ground = hit
        return hit.Position + Vector3.yAxis * (groundOffset / hit.Normal.Y), hit.Normal, nil, sweep.Magnitude
    end
    self._motion = Motion.new(motionOptions)
    return self
end

return Terrain
