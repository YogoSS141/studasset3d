local RunService = game:GetService("RunService")

local Passing = {}
local Coordinator = {}
Coordinator.__index = Coordinator

local MAX_FRAME = 0.25
local PAIR_CLEARANCE = "The other animal intersects the walking clearance"

local function finite(value)
    return type(value) == "number" and math.abs(value) < math.huge
end

local function numberOption(value, default, name, allowZero)
    if value == nil then return default end
    assert(finite(value) and (value > 0 or (allowZero and value == 0)), "Invalid " .. name)
    return value
end

local function copyRoute(points, name)
    assert(type(points) == "table" and #points > 0, "Supply " .. name .. " as a nonempty waypoint array")
    local route = {}
    for index, point in pairs(points) do
        assert(type(index) == "number" and index % 1 == 0 and index >= 1 and index <= #points,
            "Supply " .. name .. " as a waypoint array")
        assert(typeof(point) == "Vector3" and finite(point.X) and finite(point.Y) and finite(point.Z),
            name .. " needs finite world-space Vector3 values")
        route[index] = point
    end
    for index = 1, #points do
        assert(route[index], name .. " cannot contain gaps")
    end
    return route
end

local function readAnimal(entry, name)
    assert(type(entry) == "table" and type(entry.controllerOptions) == "table",
        "Supply " .. name .. ".controllerOptions")
    local options = table.clone(entry.controllerOptions)
    assert(options.canMove == nil, "The coordinator owns each terrain canMove callback")
    local model = options.model
    assert(typeof(model) == "Instance" and model:IsA("Model"), "Supply " .. name .. " as a Model")
    local root = options.root or model.PrimaryPart
    assert(typeof(root) == "Instance" and root:IsA("BasePart"), "Supply an assembly root for " .. name)
    return {
        name = name,
        options = options,
        root = root,
        radius = numberOption(options.agentRadius, 2, name .. ".agentRadius"),
        waypoints = copyRoute(entry.waypoints, name .. ".waypoints"),
        position = root.Position,
        neighbors = {},
    }
end

local function readSide(entries, name)
    assert(type(entries) == "table" and #entries == 2,
        "Supply " .. name .. " as an array of two animals, with the lead animal first")
    for index in pairs(entries) do
        assert(index == 1 or index == 2, "Supply " .. name .. " as an array of two animals")
    end
    return readAnimal(entries[1], name .. "[1]"), readAnimal(entries[2], name .. "[2]")
end

local function distanceToSegment(point, from, to)
    local dx, dz = to.X - from.X, to.Z - from.Z
    local px, pz = point.X - from.X, point.Z - from.Z
    local lengthSquared = dx * dx + dz * dz
    local time = lengthSquared > 0 and math.clamp((px * dx + pz * dz) / lengthSquared, 0, 1) or 0
    local x, z = px - time * dx, pz - time * dz
    return math.sqrt(x * x + z * z)
end

local function requiredSeparation(first, second, clearance)
    return math.sqrt(2) * (first.radius + second.radius) + clearance
end

function Coordinator:_stop(reason, animal)
    self._status = "Blocked"
    self._reason = reason
    self._blockedAnimal = animal.name
    for _, member in ipairs(self._animals) do
        if member.controller:GetState().routeStatus == "Following" then
            member.controller:ClearGoal(true)
        end
    end
end

function Coordinator:_handleObstruction(reason)
    if not self._retryInterval then
        self:_stop(reason, self._active)
        return
    end
    self._status = "Waiting"
    self._reason = reason
    self._waitRemaining = self._retryInterval
    self._retryPosition = nil
end

function Coordinator:_startAttempt()
    local waypoints = self._phases[self._phaseIndex].waypoints
    local remaining = table.move(waypoints, self._firstWaypoint, #waypoints, 1, {})
    local accepted, reason = self._active.controller:SetWaypoints(remaining)
    if not accepted then
        self:_handleObstruction(reason)
    elseif self._status == "Waiting" then
        self._retryPosition = self._active.position
    end
end

function Coordinator:_advancePhase()
    self._phaseIndex += 1
    local phase = self._phases[self._phaseIndex]
    if not phase then
        self._phase = "Complete"
        self._status = "Arrived"
        self._active = nil
        return
    end

    self._phase = phase.name
    self._active = phase.animal
    self._status = "Passing"
    self._reason = nil
    self._elapsed = 0
    self._firstWaypoint = 1
    self._retryPosition = nil
    self:_startAttempt()
end

function Coordinator:_step(dt)
    if self._status == "Destroyed" then return end
    for _, animal in ipairs(self._animals) do
        local ok, failure = pcall(animal.controller.Step, animal.controller, dt)
        local state = animal.controller:GetState()
        animal.position = state.groundPosition
        if not ok then
            self:_stop(tostring(failure), animal)
            if self._connection then self._connection:Disconnect() end
            return
        end
        if (self._status == "Passing" or self._status == "Waiting") and state.routeStatus == "Destroyed" then
            self:_stop("The animal controller was destroyed", animal)
        end
    end

    if self._status ~= "Passing" and self._status ~= "Waiting" then return end
    local animal = self._active
    local state = animal.controller:GetState()
    local elapsed = math.min(dt, MAX_FRAME)
    self._elapsed += elapsed
    if state.routeStatus == "Arrived" then
        self:_advancePhase()
    elseif state.routeStatus == "Blocked" and not self._retryInterval then
        self:_stop(state.routeReason, animal)
    elseif self._elapsed >= self._phaseTimeout then
        local reason = "The animal did not finish the passing phase within phaseTimeout"
        local obstruction = self._reason or state.routeReason
        self:_stop(obstruction and (reason .. ": " .. obstruction) or reason, animal)
    elseif state.routeStatus == "Blocked" and (self._status == "Passing" or self._retryPosition) then
        -- Resume at the first unfinished waypoint so a retry cannot backtrack through the queue.
        self._firstWaypoint += state.waypointIndex - 1
        self:_handleObstruction(state.routeReason)
    elseif self._status == "Waiting" then
        if self._retryPosition then
            if animal.position ~= self._retryPosition then
                self._status = "Passing"
                self._reason = nil
                self._retryPosition = nil
            end
        else
            self._waitRemaining -= elapsed
            if self._waitRemaining <= 0 then self:_startAttempt() end
        end
    end
end

function Coordinator:Step(dt)
    assert(self._manual, "Step is available when manual = true")
    assert(finite(dt) and dt >= 0, "Step expects a finite nonnegative delta")
    self:_step(dt)
end

local function pairState(pair)
    local first, second = pair.first, pair.second
    return {
        first = first.name,
        second = second.name,
        separation = distanceToSegment(first.position, second.position, second.position),
        minimumSeparation = pair.minimum,
        requiredSeparation = pair.required,
    }
end

function Coordinator:GetState()
    local state = {
        status = self._status,
        phase = self._phase,
        reason = self._reason,
        blockedAnimal = self._blockedAnimal,
    }
    local first, second, third, fourth = table.unpack(self._animals)
    if third then
        state.activeAnimal = self._active and self._active.name
        state.sameSide = { first.controller:GetState(), second.controller:GetState() }
        state.sameSideDestinations = { first.waypoints[#first.waypoints], second.waypoints[#second.waypoints] }
        if fourth then
            state.phaseIndex = self._phaseIndex
            state.opposing = { third.controller:GetState(), fourth.controller:GetState() }
            state.opposingDestinations = { third.waypoints[#third.waypoints], fourth.waypoints[#fourth.waypoints] }
        else
            state.opposing = third.controller:GetState()
            state.opposingDestination = third.waypoints[#third.waypoints]
        end
        state.pairs = {}
        for index, pair in ipairs(self._pairs) do
            state.pairs[index] = pairState(pair)
        end
    else
        local pair = pairState(self._pairs[1])
        state.priority = first.controller:GetState()
        state.yielding = second.controller:GetState()
        state.priorityDestination = first.waypoints[#first.waypoints]
        state.yieldingDestination = second.waypoints[#second.waypoints]
        state.separation = pair.separation
        state.minimumSeparation = pair.minimumSeparation
        state.requiredSeparation = pair.requiredSeparation
    end
    return state
end

function Coordinator:Destroy()
    if self._status == "Destroyed" then return end
    self._status = "Destroyed"
    if self._connection then self._connection:Disconnect() end
    local failure
    for _, animal in ipairs(self._animals) do
        local ok, reason = pcall(animal.controller.Destroy, animal.controller)
        if not ok then failure = failure or reason end
    end
    if failure then error(failure, 0) end
end

local function validateOptions(Terrain, options)
    assert(type(Terrain) == "table" and type(Terrain.new) == "function", "Supply the AnimalTerrainMotion module")
    assert(type(options) == "table", "Supply the passing options")
    assert(options.manual == nil or type(options.manual) == "boolean", "manual must be a boolean")
end

local function createCoordinator(Terrain, Motion, options, animals, phases, retryInterval)
    local clearance = numberOption(options.clearance, 0.1, "clearance", true)
    local pairs = {}
    for index, first in ipairs(animals) do
        for otherIndex = index + 1, #animals do
            local second = animals[otherIndex]
            assert(first.root ~= second.root and first.options.model ~= second.options.model,
                "Each passing animal needs its own model and root")
            local required = requiredSeparation(first, second, clearance)
            local initial = distanceToSegment(first.position, second.position, second.position)
            assert(finite(required) and initial >= required, "Start with enough separation between the animals")
            local pair = { first = first, second = second, required = required, minimum = initial }
            table.insert(pairs, pair)
            table.insert(first.neighbors, { animal = second, pair = pair })
            table.insert(second.neighbors, { animal = first, pair = pair })
        end
    end

    local self = setmetatable({
        _animals = animals,
        _pairs = pairs,
        _phases = phases,
        _phaseIndex = 0,
        _phaseTimeout = numberOption(options.phaseTimeout, 30, "phaseTimeout"),
        _retryInterval = retryInterval,
        _manual = options.manual or false,
        _status = "Passing",
    }, Coordinator)

    local function createController(animal)
        local controllerOptions = animal.options
        controllerOptions.manual = true
        if retryInterval then controllerOptions.checkOverlappingObstacles = true end
        local separations = {}
        controllerOptions.canMove = function(from, to)
            for index, neighbor in ipairs(animal.neighbors) do
                local separation = distanceToSegment(neighbor.animal.position, from, to)
                if separation < neighbor.pair.required then return false, PAIR_CLEARANCE end
                separations[index] = separation
            end
            for index, neighbor in ipairs(animal.neighbors) do
                neighbor.pair.minimum = math.min(neighbor.pair.minimum, separations[index])
            end
            return true
        end
        animal.controller = Terrain.new(Motion, controllerOptions)
    end

    local ok, failure = pcall(function()
        for _, animal in ipairs(animals) do createController(animal) end
        self:_advancePhase()
    end)
    if not ok then
        for _, animal in ipairs(animals) do
            if animal.controller then pcall(animal.controller.Destroy, animal.controller) end
        end
        error(failure, 0)
    end

    if not self._manual then
        self._connection = RunService.PreSimulation:Connect(function(dt)
            self:_step(dt)
        end)
    end
    return self
end

function Passing.new(Terrain, Motion, options)
    validateOptions(Terrain, options)
    local priority = readAnimal(options.priority, "priority")
    local yielding = readAnimal(options.yielding, "yielding")
    local bay = copyRoute(options.yielding.bayWaypoints, "yielding.bayWaypoints")
    return createCoordinator(Terrain, Motion, options, { priority, yielding }, {
        { name = "YieldToBay", animal = yielding, waypoints = bay },
        { name = "PriorityCrossing", animal = priority, waypoints = priority.waypoints },
        { name = "YieldingResumes", animal = yielding, waypoints = yielding.waypoints },
    })
end

function Passing.newQueue(Terrain, Motion, options)
    validateOptions(Terrain, options)
    local lead, follower = readSide(options.sameSide, "sameSide")
    local opposing = readAnimal(options.opposing, "opposing")
    local bay = copyRoute(options.opposing.bayWaypoints, "opposing.bayWaypoints")
    return createCoordinator(Terrain, Motion, options, { lead, follower, opposing }, {
        { name = "YieldToBay", animal = opposing, waypoints = bay },
        { name = "SameSideCrossing", animal = lead, waypoints = lead.waypoints },
        { name = "SameSideCrossing", animal = follower, waypoints = follower.waypoints },
        { name = "OpposingResumes", animal = opposing, waypoints = opposing.waypoints },
    })
end

function Passing.newTraffic(Terrain, Motion, options)
    validateOptions(Terrain, options)
    local lead, follower = readSide(options.sameSide, "sameSide")
    local opposingLead, opposingFollower = readSide(options.opposing, "opposing")
    local farBay = copyRoute(options.opposing[1].bayWaypoints, "opposing[1].bayWaypoints")
    local nearBay = copyRoute(options.opposing[2].bayWaypoints, "opposing[2].bayWaypoints")
    local clearance = numberOption(options.clearance, 0.1, "clearance", true)
    local baySeparation = distanceToSegment(farBay[#farBay], nearBay[#nearBay], nearBay[#nearBay])
    assert(baySeparation >= requiredSeparation(opposingLead, opposingFollower, clearance),
        "Supply two bay endpoints with enough separation for the opposing animals")
    local retryInterval = numberOption(options.retryInterval, 0.5, "retryInterval")

    return createCoordinator(Terrain, Motion, options, { lead, follower, opposingLead, opposingFollower }, {
        { name = "YieldToFarBay", animal = opposingLead, waypoints = farBay },
        { name = "YieldToNearBay", animal = opposingFollower, waypoints = nearBay },
        { name = "SameSideCrossing", animal = lead, waypoints = lead.waypoints },
        { name = "SameSideCrossing", animal = follower, waypoints = follower.waypoints },
        { name = "OpposingResumes", animal = opposingLead, waypoints = opposingLead.waypoints },
        { name = "OpposingResumes", animal = opposingFollower, waypoints = opposingFollower.waypoints },
    }, retryInterval)
end

return Passing
