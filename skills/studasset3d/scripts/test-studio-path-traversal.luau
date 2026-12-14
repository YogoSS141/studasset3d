local players = game:GetService("Players")
local run = game:GetService("RunService")
local http = game:GetService("HttpService")
local core = game:GetService("CoreGui")
local options = traversalOptions

local function invalid(reason)
    return {status = "INVALID", reason = reason}
end

local function locate(path)
    local parent = workspace
    for _, name in path do
        local match
        for _, child in parent:GetChildren() do
            if child.Name ~= name then continue end
            if match then return nil end
            match = child
        end
        if not match then return nil end
        parent = match
    end
    return parent
end

local function moduleAt(path, index)
    local match
    for _, child in path:GetChildren() do
        if child:GetAttribute("PathModule") ~= index then continue end
        if match then return nil end
        match = child
    end
    return match
end

local function surface(module)
    if not module then return nil end
    if module:IsA("BasePart") then return module end
    local part = module:FindFirstChild("WalkSurface")
    return if part and part:IsA("BasePart") then part else nil
end

local function deckCenter(part)
    return part.Position + Vector3.yAxis * part.Size.Y / 2
end

local function horizontal(vector)
    return Vector3.new(vector.X, 0, vector.Z)
end

local function vectorArray(vector)
    return {vector.X, vector.Y, vector.Z}
end

local function makeRig(testDeadline)
    local deadline = math.min(os.clock() + 10, testDeadline)
    repeat
        local player = players:GetPlayers()[1]
        local character = player and player.Character
        local humanoid = character and character:FindFirstChildOfClass("Humanoid")
        if character and humanoid and humanoid.RootPart and humanoid.Health > 0 then
            local archivable = character.Archivable
            character.Archivable = true
            local ok, clone = pcall(character.Clone, character)
            character.Archivable = archivable
            if not ok or not clone then return nil end
            for _, item in clone:GetDescendants() do
                if item:IsA("BaseScript") then item:Destroy() end
            end
            return clone
        end
        task.wait(0.1)
    until os.clock() >= deadline
end

local function traverse(rig, humanoid, root, route, direction, testDeadline, gateIssue)
    local start, nextPoint = route[1].point, route[2].point
    local hipHeight = humanoid.HipHeight + root.Size.Y / 2
    local leg = rig:FindFirstChild("Left Leg")
    if humanoid.RigType == Enum.HumanoidRigType.R6 and leg and leg:IsA("BasePart") then
        hipHeight += leg.Size.Y
    end
    local targetRoot = CFrame.lookAt(start, start + horizontal(nextPoint - start))
        + Vector3.yAxis * (hipHeight + 0.15)
    rig:PivotTo(targetRoot * root.CFrame:ToObjectSpace(rig:GetPivot()))
    root.AssemblyLinearVelocity = Vector3.zero
    root.AssemblyAngularVelocity = Vector3.zero
    humanoid:MoveTo(targetRoot.Position)
    humanoid.Jump = false

    local ray = RaycastParams.new()
    ray.FilterType = Enum.RaycastFilterType.Exclude
    ray.FilterDescendantsInstances = {rig}
    ray.RespectCanCollide = true
    ray.CollisionGroup = root.CollisionGroup
    local function onDeck(checkpoint)
        if humanoid.FloorMaterial == Enum.Material.Air then return false end
        local hit = workspace:Raycast(root.Position, -Vector3.yAxis * (hipHeight + 0.65), ray)
        if not hit or hit.Instance ~= checkpoint.deck then return false end
        return not checkpoint.normal or math.abs((hit.Position - checkpoint.point):Dot(checkpoint.normal)) <= 0.35
    end
    local result = {direction = direction, status = "PASS", seamsCrossed = 0, jumps = 0,
        fromModule = route[1].index, toModule = route[#route].index}
    if options.graded then
        result.fromDeck, result.toDeck = route[1].deck.Name, route[#route].deck.Name
    end
    local function finish(status, checkpoint)
        humanoid:Move(Vector3.zero)
        result.status = status
        result.position = vectorArray(root.Position)
        result.targetModule = checkpoint.index
        if options.graded then
            result.targetDeck = checkpoint.deck.Name
            result.targetSection = checkpoint.section
            result.targetLanding = checkpoint.landing
            result.targetTread = checkpoint.tread
        end
        if status == "STALLED" then
            local toward = horizontal(checkpoint.point - root.Position)
            if toward.Magnitude > 0.01 then
                local hit = workspace:Raycast(root.Position, toward.Unit * math.min(toward.Magnitude, 4), ray)
                if hit then
                    result.blocker = hit.Instance:GetFullName()
                    result.status = "BLOCKED"
                    return result, hit.Instance, hit.Position
                end
            end
        end
        return result
    end

    local settleUntil = math.min(os.clock() + 1.25, testDeadline)
    repeat
        run.Heartbeat:Wait()
        if gateIssue then
            result.reason = gateIssue()
            if result.reason then return finish("GATE_CHANGED", route[1]) end
        end
    until onDeck(route[1]) or os.clock() >= settleUntil
    if os.clock() >= testDeadline then
        result.reason = "The junction test reached its overall time limit."
        return finish("TIMED_OUT", route[1])
    end
    if not onDeck(route[1]) then
        return finish("NO_START_SUPPORT", route[1])
    end

    local directionDeadline = os.clock() + 20
    for waypoint = 2, #route do
        local checkpoint = route[waypoint]
        local point = checkpoint.point
        local floor = if options.graded then math.min(route[waypoint - 1].point.Y, point.Y) else point.Y
        local reach = if options.graded then 0.55 else 1
        local fixedTarget = point + Vector3.yAxis * hipHeight
        local initialDistance = horizontal(point - root.Position).Magnitude
        local deadline = if options.graded then math.min(directionDeadline, testDeadline)
            else os.clock() + math.clamp(initialDistance / humanoid.WalkSpeed + 2, 3, 7)
        local bestDistance, lastProgress = initialDistance, os.clock()
        if not options.graded then humanoid:MoveTo(fixedTarget) end
        while true do
            if options.graded then
                local toward = horizontal(point - root.Position)
                humanoid:Move(if toward.Magnitude > 0.05 then toward.Unit else Vector3.zero)
            end
            run.Heartbeat:Wait()
            if gateIssue then
                result.reason = gateIssue()
                if result.reason then return finish("GATE_CHANGED", checkpoint) end
            end
            if humanoid:GetState() == Enum.HumanoidStateType.Jumping then
                result.jumps += 1
                return finish("JUMPED", checkpoint)
            end
            if humanoid.Health <= 0 or root.Position.Y < floor + hipHeight - 1.75 then
                return finish(if humanoid.Health <= 0 then "RIG_DIED" else "FELL", checkpoint)
            end
            local distance = horizontal(point - root.Position).Magnitude
            if distance <= reach and onDeck(checkpoint) then
                result.seamsCrossed += 1
                break
            end
            local now = os.clock()
            if distance < bestDistance - 0.15 then
                bestDistance, lastProgress = distance, now
            elseif now - lastProgress > 1.5 then
                return finish("STALLED", checkpoint)
            end
            if now >= deadline then
                if options.graded then
                    result.reason = if now >= testDeadline then "The junction test reached its overall time limit."
                        else "The 20-second walking window expired."
                end
                return finish("TIMED_OUT", checkpoint)
            end
        end
    end
    return finish("PASS", route[#route])
end

local function hasFailure(direction)
    return direction.status ~= "PASS" and direction.status ~= "TIMED_OUT" and direction.status ~= "NOT_RUN"
end

local function gatePartsIssue(gates, poses)
    for index, gate in ipairs(gates) do
        local part = gate.part
        if not part:IsDescendantOf(workspace) or not part.Anchored or not part.CanCollide
            or part.Size ~= gate.originalSize or part.CollisionGroup ~= gate.originalGroup then
            return "A selected gate changed or disappeared during Play Mode: " .. gate.role
        end
        if poses then
            local delta = poses[index]:ToObjectSpace(part.CFrame)
            local _, angle = delta:ToAxisAngle()
            if delta.Position.Magnitude > 0.005 or math.abs(angle) > 0.005 then
                return "A selected gate moved during the scenario: " .. gate.role
            end
        end
    end
end

local function flatRoute(path, prepared)
    local source = locate(prepared.source)
    if not path or not source then return invalid("The path or template was not found in the Play copy.") end
    local index = prepared.moduleIndex
    local old = moduleAt(path, index)
    if not old then return invalid("The installed module was missing when Play started.") end
    local shift = CFrame.new(table.unpack(prepared.pivot)):ToObjectSpace(old:GetPivot())
    local _, angle = shift:ToAxisAngle()
    if shift.Position.Magnitude > 0.001 or math.abs(angle) > 0.001
        or fingerprintPathModule(old) ~= prepared.originalFingerprint then
        return invalid("The installed module moved or was missing when Play started.")
    end
    local left, right = surface(moduleAt(path, index - 1)), surface(moduleAt(path, index + 1))
    if not left or not right then return invalid("Both adjacent walking surfaces are required in Play Mode.") end
    local replacement = source:Clone()
    if not replacement then return invalid("The replacement template could not be copied.") end
    replacement.Name = old.Name
    for _, key in {"PathModule", "PathCell", "PathKind"} do
        replacement:SetAttribute(key, old:GetAttribute(key))
    end
    replacement:PivotTo(old:GetPivot())
    if fingerprintPathModule(replacement) ~= prepared.candidateFingerprint then
        replacement:Destroy()
        return invalid("The replacement's physical geometry or collision settings changed when Play started.")
    end
    local replacementSurface = surface(replacement)
    if not replacementSurface then
        replacement:Destroy()
        return invalid("The copied replacement has no walking surface.")
    end
    local route = {
        {deck = left, point = deckCenter(left), index = index - 1},
        {deck = replacementSurface, point = deckCenter(replacementSurface), index = index},
        {deck = right, point = deckCenter(right), index = index + 1},
    }
    if horizontal(route[2].point - route[1].point).Magnitude < 2
        or horizontal(route[3].point - route[2].point).Magnitude < 2 then
        replacement:Destroy()
        return invalid("The two adjacent module centers must each be at least 2 studs from the replacement center.")
    end
    return {status = "READY", route = route, old = old, replacement = replacement}
end

local function start()
    if not run:IsRunning() or not run:IsServer() then return invalid("Run the walk on the Studio Play server.") end
    if _G.StudAsset3DTraversal and not _G.StudAsset3DTraversal.report then
        return invalid("A traversal test is already running.")
    end
    local prepared = options.prepared
    local path = locate(prepared.path)
    local plan = if options.graded then gradedTraversal("resolve", prepared, path) else flatRoute(path, prepared)
    if plan.status ~= "READY" then return plan end
    local old, replacement, trips = plan.old, plan.replacement, plan.trips
    if not trips then
        local route, reverse = plan.route, {}
        for index = #route, 1, -1 do table.insert(reverse, route[index]) end
        trips = {{route = route, direction = "forward"}, {route = reverse, direction = "reverse"}}
    end

    local gates, gateRoles
    if prepared.gates then
        if plan.junction ~= "Cross" then return invalid("Select a walkway with two corridors for the gate scenarios.") end
        local resolved, reason = gateScenarios.resolve(prepared.gates)
        if not resolved then return invalid(reason) end
        gates, gateRoles = {resolved.primary, resolved.alternate}, {}
        for index, gate in ipairs(gates) do
            gate.role = if index == 1 then "primary" else "alternate"
            gate.original = gate.part.CFrame
            gate.originalSize = gate.part.Size
            gate.originalGroup = gate.part.CollisionGroup
            gateRoles[gate.part] = gate.role
        end
    end

    local state = {token = options.token}
    _G.StudAsset3DTraversal = state
    task.spawn(function()
        local rig
        local swapped = false
        local function spawnRig(at, testDeadline)
            rig = makeRig(testDeadline)
            if not rig then return nil, "Studio did not spawn an avatar to copy for the traversal." end
            local humanoid = rig:FindFirstChildOfClass("Humanoid")
            local root = rig:FindFirstChild("HumanoidRootPart")
            if not root or humanoid.WalkSpeed <= 0 then return nil, "The spawned avatar cannot walk." end
            humanoid.AutoJumpEnabled = false
            humanoid.JumpPower = 0
            humanoid.JumpHeight = 0
            humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
            rig.Name = "StudAsset3D Traversal Avatar"
            rig:SetAttribute("StudAsset3DTraversal", true)
            rig:PivotTo(CFrame.new(at + Vector3.yAxis * 4))
            rig.Parent = workspace
            local canOwn = root:CanSetNetworkOwnership()
            if not canOwn then return nil, "The test avatar's root is anchored or cannot be server controlled." end
            root:SetNetworkOwner(nil)
            return humanoid, root
        end
        local function runWalks(gateIssue)
            local testDeadline = if plan.junction == "Cross" then os.clock() + 85
                elseif plan.junction then os.clock() + 55 else math.huge
            local humanoid, root = spawnRig(trips[1].route[1].point, testDeadline)
            if not humanoid then return invalid(root) end
            local rigType, speed = humanoid.RigType.Name, humanoid.WalkSpeed
            local directions, status = {}, "PASS"
            local blockerGroups, groupByPart = {}, {}
            local function walk(route, direction)
                if humanoid and humanoid.Health <= 0 and os.clock() < testDeadline then
                    rig:Destroy()
                    humanoid, root = spawnRig(route[1].point, testDeadline)
                end
                local result, blocker, hitAt
                if os.clock() >= testDeadline then
                    result = {direction = direction, status = "NOT_RUN",
                        reason = "The junction test reached its overall time limit.", seamsCrossed = 0, jumps = 0}
                elseif not humanoid then
                    result = {direction = direction, status = "NOT_RUN", reason = root, seamsCrossed = 0, jumps = 0}
                else
                    result, blocker, hitAt = traverse(rig, humanoid, root, route, direction, testDeadline, gateIssue)
                end
                if plan.junctionCount == 2 and blocker and blocker ~= workspace.Terrain then
                    local groupIndex = groupByPart[blocker]
                    if not groupIndex then
                        groupIndex = #blockerGroups + 1
                        groupByPart[blocker] = groupIndex
                        blockerGroups[groupIndex] = {
                            blocker = result.blocker, position = vectorArray(hitAt), directions = {},
                        }
                    end
                    local affected = blockerGroups[groupIndex].directions
                    if not table.find(affected, direction) then table.insert(affected, direction) end
                    result.blockerGroup = groupIndex
                end
                if gateRoles and blocker then result.gate = gateRoles[blocker] end
                return result
            end
            local function summarizeAttempt(attempt, corridor)
                return {
                    corridor = corridor, status = attempt.status, seamsCrossed = attempt.seamsCrossed,
                    jumps = attempt.jumps, targetDeck = attempt.targetDeck, reason = attempt.reason,
                    blocker = attempt.blocker, blockerGroup = attempt.blockerGroup, gate = attempt.gate,
                }
            end
            for _, trip in trips do
                local direction = trip.direction or (trip.fromPort .. " to " .. trip.toPort)
                local result = walk(trip.route, direction)
                if trip.alternateRoute then
                    local attempts = {summarizeAttempt(result, trip.corridor)}
                    result.corridor = trip.corridor
                    if result.status == "BLOCKED" or result.status == "STALLED" then
                        local primaryJumps = result.jumps
                        result = walk(trip.alternateRoute, direction)
                        table.insert(attempts, summarizeAttempt(result, trip.alternateCorridor))
                        result.corridor = trip.alternateCorridor
                        result.rerouted = result.status == "PASS"
                        result.jumps += primaryJumps
                    end
                    result.attempts = attempts
                end
                result.fromPort, result.toPort = trip.fromPort, trip.toPort
                result.fromLanding, result.toLanding = trip.fromLanding, trip.toLanding
                table.insert(directions, result)
                if result.status ~= "PASS" then
                    if not options.graded or hasFailure(result) then
                        status = "ISSUE"
                    elseif status == "PASS" then
                        status = "INCOMPLETE"
                    end
                end
            end
            return {
                status = status,
                model = path:GetFullName(), moduleIndex = prepared.moduleIndex, rigType = rigType,
                walkSpeed = speed, directions = directions, junction = plan.junction,
                junctionCount = plan.junctionCount,
                blockerGroups = if plan.junctionCount == 2 then blockerGroups else nil,
            }
        end
        local ok, report = pcall(function()
            if old then
                old.Parent = nil
                swapped = true
                replacement.Parent = path
            end
            if not gates then return runWalks() end
            local primary, alternate = table.unpack(gates)
            local scenarios, rigType = {}, nil
            for index, case in ipairs({"open", "primaryClosed", "bothClosed"}) do
                local poses = {
                    if index >= 2 then primary.closed else primary.open,
                    if index == 3 then alternate.closed else alternate.open,
                }
                local function gateIssue()
                    return gatePartsIssue(gates, poses)
                end
                local reason = gatePartsIssue(gates)
                if not reason then
                    for gateIndex, gate in ipairs(gates) do gate.part.CFrame = poses[gateIndex] end
                    run.Heartbeat:Wait()
                    reason = gateIssue()
                end
                local scenario = if reason then invalid(reason) else runWalks(gateIssue)
                if rig then rig:Destroy(); rig = nil end
                scenario.case = case
                table.insert(scenarios, scenario)
                rigType = rigType or scenario.rigType
            end
            return {status = "MEASURED", model = path:GetFullName(), rigType = rigType, scenarios = scenarios}
        end)
        if rig then rig:Destroy() end
        if replacement then replacement:Destroy() end
        if swapped then old.Parent = path end
        if gates then
            for _, gate in ipairs(gates) do
                if gate.part:IsDescendantOf(workspace) then gate.part.CFrame = gate.original end
            end
        end
        state.report = if ok then report else invalid(tostring(report))
    end)
    return {status = "STARTED"}
end

local function show()
    if not run:IsEdit() then return invalid("Return Studio to Edit Mode to show the traversal result.") end
    local overlayName = "StudAsset3DTraversalMarkers"
    local previous = core:FindFirstChild(overlayName)
    if previous then
        if not previous:GetAttribute("StudAsset3DTraversalMarkers") then
            return invalid("The traversal marker name is already in use.")
        end
        previous:Destroy()
    end
    if options.report.status ~= "ISSUE" and #(options.report.blockerGroups or {}) == 0 then
        return {status = "SHOWN", markers = 0, focused = false}
    end
    local path = locate(options.prepared.path)
    local part
    if path then
        part = if options.graded then path:FindFirstChild(options.prepared.steps[1].name)
            else surface(moduleAt(path, options.prepared.moduleIndex))
    end
    if not part or not part:IsA("BasePart") then return invalid("The tested walkway is missing from Edit Mode.") end
    local overlay = Instance.new("Folder")
    overlay.Name = overlayName
    overlay.Archivable = false
    overlay:SetAttribute("StudAsset3DTraversalMarkers", true)
    local first
    local function mark(name, position, anchor)
        local marker = Instance.new("BoxHandleAdornment")
        marker.Name = name
        marker.Adornee = anchor
        marker.CFrame = anchor.CFrame:ToObjectSpace(CFrame.new(position))
        marker.Size = Vector3.new(0.65, 0.65, 0.65)
        marker.Color3 = Color3.fromRGB(255, 52, 52)
        marker.AlwaysOnTop = true
        marker.Transparency = 0.24
        marker.ZIndex = 6
        marker.Parent = overlay
        first = first or position
    end
    for _, group in options.report.blockerGroups or {} do
        mark(group.blocker .. " (" .. #group.directions .. " trips)", Vector3.new(table.unpack(group.position)), part)
    end
    for _, direction in options.report.directions do
        if direction.blockerGroup or not direction.position or direction.status == "PASS"
            or (options.graded and not hasFailure(direction)) then
            continue
        end
        local targetPart = direction.targetDeck and path:FindFirstChild(direction.targetDeck)
        local anchor = if targetPart and targetPart:IsA("BasePart") then targetPart else part
        local name = direction.direction .. " " .. direction.status .. (direction.targetDeck and " " .. direction.targetDeck or "")
        mark(name, Vector3.new(table.unpack(direction.position)), anchor)
    end
    overlay.Parent = core
    local camera = workspace.CurrentCamera
    if camera and first then
        camera.CFrame = CFrame.lookAt(first + Vector3.new(5, 4, 7), first)
        camera.Focus = CFrame.new(first)
    end
    return {status = "SHOWN", markers = #overlay:GetChildren(), focused = camera ~= nil and first ~= nil}
end

if options.phase == "poll" then
    local state = _G.StudAsset3DTraversal
    return http:JSONEncode(if state and state.token == options.token
        then state.report or {status = "RUNNING"} else invalid("The traversal session was interrupted."))
end
return http:JSONEncode(if options.phase == "play" then start() else show())
