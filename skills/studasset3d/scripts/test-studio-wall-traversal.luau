local run = game:GetService("RunService")
local http = game:GetService("HttpService")
local options = traversalOptions

local function failure(reason, status)
    return {status = status or "INVALID", reason = reason}
end

local function vector(v)
    return {v.X, v.Y, v.Z}
end

local function locate(path)
    local parent = workspace
    for _, name in path do
        local match
        for _, child in parent:GetChildren() do
            if child.Name == name then
                if match then return nil end
                match = child
            end
        end
        if not match then return nil end
        parent = match
    end
    return parent
end

local function prepare()
    local report = wallKit.traversalLayout()
    if report.status ~= "READY" then return report end
    if #report.targets == 0 then
        return failure("The selected wall kit has no straight walls or doorways to test.")
    end
    if not locate(report.path) then
        return failure("Use a unique Model path for the selected Slate wall kit.")
    end
    report.mode = "wall_kit"
    local captured = traversalEvidence.capture(report)
    if captured.status == "READY" then report.revision = captured.revision
    else report.revisionError = captured.reason end
    return report
end

local function walk(rig, humanoid, root, target, sign, expectedBlocker)
    local mesh = target.mesh
    local normal = if target.kind == "Doorway" then mesh.CFrame.RightVector else -mesh.CFrame.LookVector
    local direction = Vector3.new(normal.X, 0, normal.Z).Unit * sign
    local axis = if math.abs(direction.X) >= math.abs(direction.Z) then "X" else "Z"
    local heading = math.sign(if axis == "X" then direction.X else direction.Z)
    local directionLabel = if heading > 0 then "-" .. axis .. " to +" .. axis else "+" .. axis .. " to -" .. axis
    local floor = mesh.Position - Vector3.yAxis * (mesh.Size.Y / 2)
    local start, finish = floor - direction * 4.5, floor + direction * 4.5
    local hip = humanoid.HipHeight + root.Size.Y / 2
    if humanoid.RigType == Enum.HumanoidRigType.R6 then
        local leg = rig:FindFirstChild("Left Leg")
        if leg and leg:IsA("BasePart") then hip += leg.Size.Y end
    end
    local params = RaycastParams.new()
    params.RespectCanCollide = true
    params.CollisionGroup = root.CollisionGroup
    params.FilterDescendantsInstances = {rig}
    params.IgnoreWater = true

    local row = {
        module = target.name,
        kind = target.kind,
        direction = directionLabel,
        heading = vector(direction),
        expected = if expectedBlocker then "BLOCKED" else "CROSSED",
        jumps = 0,
    }
    local function conclude(status, reason, hit)
        humanoid:Move(Vector3.zero)
        row.observed = status
        row.reason = reason
        row.position = vector(root.Position)
        row.start = vector(start)
        row.destination = vector(finish)
        row.blocker = if hit then hit:GetFullName() else nil
        row.status = if status == "INCOMPLETE" then "INCOMPLETE"
            elseif row.jumps == 0 and status == row.expected
                and (not expectedBlocker or hit == expectedBlocker) then "PASS"
            else "ISSUE"
        return row
    end

    local function floorAt(point)
        local hit = workspace:Raycast(point + Vector3.yAxis * 0.45, -Vector3.yAxis, params)
        return hit and math.abs(hit.Position.Y - floor.Y) <= 0.4 and hit.Normal.Y > 0.95
    end
    if not floorAt(start) or not floorAt(finish) then
        row.observed, row.status = "INCOMPLETE", "INCOMPLETE"
        row.reason = "Both approaches need level, collidable support at the wall base."
        return row
    end

    local startRoot = start + Vector3.yAxis * (hip + 0.2)
    rig:PivotTo(CFrame.lookAt(startRoot, startRoot + direction) * root.CFrame:ToObjectSpace(rig:GetPivot()))
    root.AssemblyLinearVelocity, root.AssemblyAngularVelocity = Vector3.zero, Vector3.zero
    humanoid:MoveTo(startRoot)
    humanoid.Jump = false
    local settle = os.clock() + 1.5
    repeat
        run.Heartbeat:Wait()
    until humanoid.FloorMaterial ~= Enum.Material.Air or os.clock() >= settle or humanoid.Health <= 0
    if humanoid.FloorMaterial == Enum.Material.Air or humanoid.Health <= 0 then
        return conclude("INCOMPLETE", "The avatar did not settle on the approach.")
    end

    humanoid:MoveTo(finish)
    local distance = (finish - start).Magnitude
    local timeout = os.clock() + math.clamp(distance / humanoid.WalkSpeed + 2, 3, 7)
    local furthest, lastProgress = 0, os.clock()
    repeat
        run.Heartbeat:Wait()
        local position = root.Position
        local traveled = (position - start):Dot(direction)
        local sideways = math.abs((position - start):Dot(direction:Cross(Vector3.yAxis)))
        if humanoid:GetState() == Enum.HumanoidStateType.Jumping then
            row.jumps += 1
            return conclude("INCOMPLETE", "The avatar entered the jumping state.")
        end
        if humanoid.Health <= 0 or position.Y < floor.Y + hip - 1 or sideways > 1.4 then
            return conclude("INCOMPLETE", "The avatar left the level approach or could not continue walking.")
        end
        -- MoveTo can stop roughly one stud short of its target. This band is still
        -- over three studs beyond the wall's center plane and clear of the doorway.
        if traveled >= distance - 1.1 and humanoid.FloorMaterial ~= Enum.Material.Air then
            return conclude("CROSSED")
        end
        if traveled >= furthest + 0.08 then
            furthest, lastProgress = traveled, os.clock()
        end
        if os.clock() - lastProgress >= 0.8 then
            local cast = CFrame.lookAt(position, position + direction)
            local hit = workspace:Blockcast(cast, Vector3.new(1.2, 2.4, 0.05), direction * 2, params)
            if hit then
                return conclude("BLOCKED", "The avatar stopped against a collider.", hit.Instance)
            end
            return conclude("INCOMPLETE", "The avatar stopped without an identified collider.")
        end
    until os.clock() >= timeout
    return conclude("INCOMPLETE", "The avatar did not reach its destination before the walk timed out.")
end

local function scenario(folder, rig, humanoid, root, targets, blocked)
    local report = {name = if blocked then "blocked" else "open", trips = {}}
    local blockers = {}
    if blocked then
        for _, target in targets do
            if target.kind == "Doorway" then
                local part = Instance.new("Part")
                part.Name = target.name .. " test obstruction"
                part.Size = Vector3.new(0.4, 5.8, 3.8)
                part.CFrame = target.mesh.CFrame * CFrame.new(0, -1.05, 0)
                part.Anchored = true
                part.CollisionGroup = target.mesh.CollisionGroup
                part.Parent = folder
                blockers[target.mesh] = part
            end
        end
        run.Heartbeat:Wait()
    end
    local deadline = os.clock() + 10 * #targets * 2 + 5
    for _, target in targets do
        if blocked and target.kind ~= "Doorway" then continue end
        local expectedBlocker = if target.kind == "Straight" then target.mesh else blockers[target.mesh]
        for _, sign in {1, -1} do
            if os.clock() > deadline then
                return nil, "The Play Mode scenario exceeded its time limit."
            end
            table.insert(report.trips, walk(rig, humanoid, root, target, sign, expectedBlocker))
        end
    end
    return report
end

local function start()
    if not run:IsRunning() or not run:IsServer() then return failure("Run walks on the Studio Play server.") end
    if _G.StudAsset3DWallTraversal and not _G.StudAsset3DWallTraversal.report then
        return failure("A wall traversal test is already running.")
    end
    local model = locate(options.prepared.path)
    if not model then return failure("The selected kit is missing in Play Mode.") end
    local layout, targets = wallKit.traversalLayout(model)
    if layout.status ~= "READY" or layout.signature ~= options.prepared.signature then
        return failure("The wall layout or collision setup changed after the Edit Mode check.")
    end

    local state = {token = options.token}
    _G.StudAsset3DWallTraversal = state
    task.spawn(function()
        local folder = Instance.new("Folder")
        folder.Name = "StudAsset3D Wall Traversal"
        local ok, report = pcall(function()
            local rig = cloneSpawnedAvatar(os.clock() + 10)
            if not rig then return failure("Studio did not spawn an avatar to copy.", "INCOMPLETE") end
            rig.Name = "Test Avatar"
            rig.Parent = folder
            local humanoid = rig:FindFirstChildOfClass("Humanoid")
            local root = rig:FindFirstChild("HumanoidRootPart")
            if not root or not root:IsA("BasePart") or humanoid.WalkSpeed <= 0 then
                return failure("The spawned avatar cannot walk.", "INCOMPLETE")
            end
            humanoid.AutoJumpEnabled = false
            humanoid.JumpPower, humanoid.JumpHeight = 0, 0
            humanoid:SetStateEnabled(Enum.HumanoidStateType.Jumping, false)
            rig:PivotTo(CFrame.new(targets[1].mesh.Position + Vector3.yAxis * 8))
            folder.Parent = workspace
            if not root:CanSetNetworkOwnership() then
                return failure("The test avatar cannot be controlled by the Studio Play server.", "INCOMPLETE")
            end
            root:SetNetworkOwner(nil)
            local result = {status = "PASS", model = layout.model, rigType = humanoid.RigType.Name, scenarios = {}}
            for _, blocked in {false, true} do
                if blocked and layout.doorways == 0 then break end
                local measurements, reason = scenario(folder, rig, humanoid, root, targets, blocked)
                if not measurements then
                    result.status, result.reason = "INCOMPLETE", reason
                    break
                end
                table.insert(result.scenarios, measurements)
                for _, trip in measurements.trips do
                    if trip.status == "INCOMPLETE" then
                        result.status = "INCOMPLETE"
                    elseif trip.status == "ISSUE" and result.status == "PASS" then
                        result.status = "ISSUE"
                    end
                end
            end
            return result
        end)
        folder:Destroy()
        state.report = if ok then report else failure(tostring(report), "ERROR")
        state.report.playObjectsCleaned = folder.Parent == nil
    end)
    return {status = "STARTED"}
end

local function show()
    local model = locate(options.prepared.path)
    if not model then return failure("The tested wall kit is missing in Edit Mode.") end
    local layout, targets = wallKit.traversalLayout(model)
    if layout.status ~= "READY" or layout.signature ~= options.prepared.signature then
        return failure("The wall kit changed since the walk. Run the test again.")
    end
    local anchors, markers = {}, {}
    for _, target in targets do anchors[target.name] = target.mesh end
    for _, batch in options.report.scenarios or {} do
        for _, trip in batch.trips do
            if trip.status ~= "PASS" and trip.position then
                table.insert(markers, {part = anchors[trip.module], point = CFrame.new(table.unpack(trip.position)),
                    code = trip.module .. " " .. trip.direction, size = Vector3.one * 0.65})
            end
        end
    end
    return {status = "SHOWN", markers = wallKit.showMarkers(markers)}
end

if options.phase == "poll" then
    local state = _G.StudAsset3DWallTraversal
    return http:JSONEncode(if state and state.token == options.token
        then state.report or {status = "RUNNING"} else failure("The wall traversal session was interrupted."))
end
return http:JSONEncode(if options.phase == "prepare" then prepare() elseif options.phase == "play" then start() else show())
