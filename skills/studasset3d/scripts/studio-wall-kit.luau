-- Slate wall modules share upright 2-stud-thick connection faces.
local selection = game:GetService("Selection")
local http = game:GetService("HttpService")
local tolerance = 0.05
local facing = math.cos(math.rad(1))
local halfTurn = CFrame.Angles(0, math.pi, 0)
local portNames = {"A", "B"}

local function port(x, z, normal)
    local point = Vector3.new(x, 0, z)
    return CFrame.lookAt(point, point + normal)
end

local profiles = {
    Straight = {
        size = Vector3.new(8, 8, 2),
        A = port(-4, 0, -Vector3.xAxis), B = port(4, 0, Vector3.xAxis),
        footprint = {{0, 0, 8, 2}},
    },
    Corner = {
        size = Vector3.new(6, 8, 6),
        A = port(-3, -2, -Vector3.xAxis), B = port(2, 3, Vector3.zAxis),
        footprint = {{0, -2, 6, 2}, {2, 1, 2, 4}},
    },
    Doorway = {
        size = Vector3.new(2, 8, 8),
        A = port(0, -4, -Vector3.zAxis), B = port(0, 4, Vector3.zAxis),
        footprint = {{0, 0, 2, 8}}, -- Reserve the passage as part of the doorway's footprint.
    },
}

local function vector(v)
    return {v.X, v.Y, v.Z}
end

local function invalid(reason)
    return {status = "INVALID", reason = reason}
end

local function readMesh(model)
    if not model:IsA("Model") then
        return nil, model.Name .. " must be a Model."
    end
    local mesh
    for _, item in model:GetDescendants() do
        if item:IsA("LuaSourceContainer") then
            return nil, model.Name .. " must contain only the static module."
        end
        if item:IsA("BasePart") then
            if mesh or not item:IsA("MeshPart") then
                return nil, model.Name .. " must contain exactly one MeshPart."
            end
            mesh = item
        end
    end
    if not mesh then return nil, model.Name .. " must contain exactly one MeshPart." end
    return mesh
end

local function readModule(model, kind, visualOnly)
    local profile = profiles[kind]
    if not model or not profile then
        return nil, "Missing or invalid " .. tostring(kind) .. " module."
    end
    local mesh, reason = readMesh(model)
    if not mesh then return nil, reason end
    if (mesh.Size - profile.size).Magnitude > tolerance then
        return nil, model.Name .. " needs its original-size Slate mesh."
    end
    if not visualOnly and (not mesh.Anchored or not mesh.CanCollide) then
        return nil, model.Name .. " needs its anchored, collidable Slate mesh."
    end
    local frame = mesh.CFrame
    local forward = frame.LookVector
    if frame.UpVector:Dot(Vector3.yAxis) < facing or math.max(math.abs(forward.X), math.abs(forward.Z)) < facing then
        return nil, model.Name .. " must be upright and face a grid axis."
    end
    return {model = model, mesh = mesh, kind = kind, profile = profile, frame = frame}
end

local function slot(index, kind)
    return string.format("%02d %s", index, kind)
end

local function portsFor(reverse)
    return if reverse then "B" else "A", if reverse then "A" else "B"
end

local function readLayout(root, visualOnly)
    local modules, joints = {}, {}
    local encoded = root:GetAttribute("StudAsset3DWallRoute")
    local route
    if encoded then
        if type(encoded) ~= "string" then return nil, "The wall route is invalid." end
        local ok, decoded = pcall(http.JSONDecode, http, encoded)
        if not ok or type(decoded) ~= "table" or #decoded < 2 or #decoded > 40 then
            return nil, "The wall route is invalid."
        end
        route = decoded
    else
        -- The original imported L has these named modules and two known joints.
        route = {{kind = "Straight"}, {kind = "Corner"}, {kind = "Doorway"}}
    end
    local names = {}
    for i, item in route do
        if type(item) ~= "table" or type(item.kind) ~= "string" or not profiles[item.kind]
            or (item.reverse ~= nil and type(item.reverse) ~= "boolean") then
            return nil, "The wall route has an invalid module entry."
        end
        local name = if encoded then slot(i, item.kind) else "Slate " .. item.kind
        local module, reason = readModule(root:FindFirstChild(name), item.kind, visualOnly)
        if not module then return nil, reason end
        if names[name] then return nil, "Duplicate wall module slot." end
        names[name] = true
        local entry, exit = portsFor(item.reverse)
        module.entry = module.frame * module.profile[entry]
        module.exit = module.frame * module.profile[exit]
        modules[i] = module
        if i > 1 then
            joints[i - 1] = {left = modules[i - 1], right = module}
        end
    end
    for _, item in root:GetChildren() do
        if item:IsA("Model") or item:IsA("BasePart") then
            if not names[item.Name] or root:FindFirstChild(item.Name) ~= item then
                return nil, "Unexpected or duplicate wall module " .. item.Name .. "."
            end
        end
    end
    return modules, joints
end

local function footprint(module)
    local boxes = {}
    for _, rect in module.profile.footprint do
        table.insert(boxes, {
            frame = module.frame * CFrame.new(rect[1], 0, rect[2]),
            size = Vector3.new(rect[3], 8, rect[4]),
        })
    end
    return boxes
end

local function halfBounds(box)
    local frame, size = box.frame, box.size
    local function absolute(v)
        return Vector3.new(math.abs(v.X), math.abs(v.Y), math.abs(v.Z))
    end
    return (absolute(frame.RightVector) * size.X + absolute(frame.UpVector) * size.Y
        + absolute(frame.LookVector) * size.Z) / 2
end

local function intersect(a, b)
    local half = halfBounds(a) + halfBounds(b)
    local d = a.frame.Position - b.frame.Position
    return math.abs(d.X) < half.X - tolerance and math.abs(d.Y) < half.Y - tolerance
        and math.abs(d.Z) < half.Z - tolerance
end

local doorwayProbe = Vector3.new(0.05, 5, 3)

local function doorwayObstruction(module)
    -- The authored 4 x 6 opening includes the jamb and lintel collision margins.
    -- Sweep a 3 x 5 clearance envelope through the opening in both directions.
    local cast = RaycastParams.new()
    cast.RespectCanCollide = true
    cast.CollisionGroup = module.mesh.CollisionGroup
    cast.IgnoreWater = true
    local frame = module.frame * CFrame.new(0, doorwayProbe.Y / 2 - 4 + tolerance, 0)
    local halfTravel = frame.RightVector * 1.5
    local hit = workspace:Blockcast(frame - halfTravel, doorwayProbe, 2 * halfTravel, cast)
        or workspace:Blockcast(frame + halfTravel, doorwayProbe, -2 * halfTravel, cast)
    if hit then
        return hit.Instance, hit.Position, "DOOR_BLOCKED"
    end

    -- A shapecast skips parts already overlapping its starting volume.
    local overlap = OverlapParams.new()
    overlap.FilterDescendantsInstances = {module.model}
    overlap.RespectCanCollide = true
    overlap.CollisionGroup = cast.CollisionGroup
    overlap.MaxParts = 1
    local parts = workspace:GetPartBoundsInBox(frame, doorwayProbe + Vector3.new(3, 0, 0), overlap)
    if #parts > 0 then
        return parts[1], nil, "DOOR_CLEARANCE_REVIEW"
    end
    return nil
end

local function measure(root, modules, joints, checkDoorways)
    local report = {status = "PASS", model = root:GetFullName(), modules = #modules,
        seams = {}, doorways = {}, issues = {}, toleranceStuds = tolerance}
    local markers = {}
    local function finding(row, part, point)
        row.status = if row.code == "DOOR_CLEARANCE_REVIEW" then "REVIEW" else "ISSUE"
        row.path = part:GetFullName()
        row.position = row.point or vector(if point then point.Position else part.Position)
        table.insert(report.issues, row)
        table.insert(markers, {code = row.code, part = part, point = point})
        if row.status == "ISSUE" or report.status == "PASS" then report.status = row.status end
    end
    for _, joint in joints do
        local a, b = joint.left, joint.right
        local offset = a.exit:PointToObjectSpace(b.entry.Position)
        local aligned = a.exit.LookVector:Dot(-b.entry.LookVector) >= facing
            and a.exit.UpVector:Dot(b.entry.UpVector) >= facing
        local row = {left = a.model.Name, right = b.model.Name, gapStuds = -offset.Z,
            acrossStuds = offset.X, heightStuds = offset.Y, facing = aligned}
        row.studRowsAligned = aligned and math.abs(offset.X) <= tolerance and math.abs(offset.Y) <= tolerance
        row.status = if row.studRowsAligned and math.abs(row.gapStuds) <= tolerance then "PASS" else "ISSUE"
        table.insert(report.seams, row)
        local code
        if not row.studRowsAligned then
            code = "SEAM_ALIGNMENT"
        elseif row.gapStuds > tolerance then
            code = "SEAM_GAP"
        elseif row.gapStuds < -tolerance then
            code = "SEAM_OVERLAP"
        end
        if code then
            finding({code = code, left = row.left, right = row.right, module = row.left,
                nextModule = row.right, gapStuds = row.gapStuds,
                acrossStuds = row.acrossStuds, heightStuds = row.heightStuds},
                a.mesh, CFrame.new(a.exit.Position:Lerp(b.entry.Position, 0.5)) * a.exit.Rotation)
        end
    end

    local footprints = {}
    for index, module in modules do
        footprints[index] = footprint(module)
    end
    for i, a in modules do
        for j = i + 1, #modules do
            local overlaps = false
            for _, boxA in footprints[i] do
                for _, boxB in footprints[j] do
                    overlaps = overlaps or intersect(boxA, boxB)
                end
            end
            if overlaps and (j ~= i + 1 or report.seams[i].status == "PASS") then
                finding({code = "MODULE_OVERLAP", left = a.model.Name, right = modules[j].model.Name,
                    module = a.model.Name, nextModule = modules[j].model.Name}, modules[j].mesh)
            end
        end
        if checkDoorways and a.kind == "Doorway" then
            local blocker, point, code = doorwayObstruction(a)
            local opening = {module = a.model.Name, widthStuds = 4, heightStuds = 6,
                checkedWidthStuds = doorwayProbe.Z, checkedHeightStuds = doorwayProbe.Y,
                status = if code == "DOOR_BLOCKED" then "BLOCKED" elseif blocker then "REVIEW" else "CLEAR"}
            if blocker then
                opening.blocker = blocker:GetFullName()
                finding({code = code, module = a.model.Name, blocker = opening.blocker,
                    point = if point then vector(point) else nil}, if blocker:IsA("BasePart") then blocker else a.mesh)
            end
            table.insert(report.doorways, opening)
        end
    end
    return report, markers
end

local markerFolder
local function show(markers)
    local core = game:GetService("CoreGui")
    local previous = _G.StudAsset3DWallKitMarkers
    if previous and previous.Parent == core then previous:Destroy() end
    _G.StudAsset3DWallKitMarkers = nil
    if #markers == 0 then return 0 end
    markerFolder = Instance.new("Folder")
    markerFolder.Name = "StudAsset3DWallKitMarkers"
    local red = Color3.fromRGB(255, 93, 76)
    for _, marker in markers do
        if marker.point then
            local box = Instance.new("BoxHandleAdornment")
            box.Name = marker.code
            box.Adornee = marker.part
            box.CFrame = marker.part.CFrame:ToObjectSpace(marker.point)
            box.Size = marker.size or Vector3.new(2.1, 8.1, 0.22)
            box.Color3 = red
            box.Transparency = 0.65
            box.AlwaysOnTop = true
            box.ZIndex = 3
            box.Parent = markerFolder
        else
            local outline = Instance.new("SelectionBox")
            outline.Name = marker.code
            outline.Adornee = marker.part
            outline.Color3 = red
            outline.SurfaceTransparency = 1
            outline.LineThickness = 0.06
            outline.Parent = markerFolder
        end
    end
    local folder = markerFolder
    folder.Parent = core
    _G.StudAsset3DWallKitMarkers = folder
    local camera = workspace.CurrentCamera
    if camera then
        local first = markers[1]
        local target = if first.point then first.point.Position else first.part.Position
        camera.CFrame = CFrame.lookAt(target + Vector3.new(11, 7, 13), target)
        camera.Focus = CFrame.new(target)
    end
    task.delay(120, function()
        if _G.StudAsset3DWallKitMarkers ~= folder then return end
        _G.StudAsset3DWallKitMarkers = nil
        folder:Destroy()
    end)
    return #markers
end

local function selected()
    local items = selection:Get()
    if #items == 1 and items[1]:IsA("Model") and items[1]:IsDescendantOf(workspace) then
        return items[1]
    end
end

local function check(root, showMarkers)
    local modules, joints = readLayout(root)
    local report, markers
    if modules then
        report, markers = measure(root, modules, joints, true)
    else
        report, markers = invalid(joints), {}
    end
    if showMarkers then
        local ok, count = pcall(show, markers)
        if ok then
            report.viewportMarkers = count
        else
            if markerFolder then markerFolder:Destroy() end
            report.viewportError = "Studio could not show wall-kit markers."
        end
    end
    return report
end

local function assemble(source, options, preview)
    local modules, reason = readLayout(source)
    if not modules then return invalid(reason) end
    local prototypes = {}
    for _, module in modules do
        prototypes[module.kind] = prototypes[module.kind] or module
    end

    local root = Instance.new("Model")
    root.Name = options.name
    local ok, report = pcall(function()
        if workspace:FindFirstChild(options.name) then
            return invalid("Workspace already contains a model named " .. options.name .. ".")
        end
        local origin = Vector3.new(table.unpack(options.origin))
        local frame = CFrame.new(origin + Vector3.yAxis * 4)
            * CFrame.Angles(0, math.rad(90 * options.quarterTurns), 0)
        root.WorldPivot = CFrame.new(origin)
        root:SetAttribute("StudAsset3DWallRoute", http:JSONEncode(options.route))
        local lastExit
        for index, item in options.route do
            local prototype = prototypes[item.kind]
            if not prototype then return invalid("The selected kit has no " .. item.kind .. " module to copy.") end
            local entry, exit = portsFor(item.reverse)
            if lastExit then
                frame = lastExit * halfTurn * prototype.profile[entry]:Inverse()
            end
            local copy = prototype.model:Clone()
            assert(copy, "A wall module cannot be cloned.")
            copy.Name = slot(index, item.kind)
            copy:PivotTo(frame * prototype.frame:ToObjectSpace(prototype.model:GetPivot()))
            copy.Parent = root
            lastExit = frame * prototype.profile[exit]
        end
        local placed, joints = readLayout(root)
        if not placed then return invalid(joints) end
        local dryRun = measure(root, placed, joints, false)
        if dryRun.status ~= "PASS" then return dryRun end
        local params = OverlapParams.new()
        params.RespectCanCollide = true
        params.MaxParts = 1
        for _, module in placed do
            params.CollisionGroup = module.mesh.CollisionGroup
            for _, box in footprint(module) do
                local hits = workspace:GetPartBoundsInBox(box.frame, box.size - Vector3.one * (2 * tolerance), params)
                if #hits > 0 then
                    return {status = "BLOCKED", reason = "Clear the intended wall footprint.",
                        module = module.model.Name, blocker = hits[1]:GetFullName()}
                end
            end
        end
        if preview then
            return {status = "PREVIEW", name = options.name, origin = options.origin,
                quarterTurns = options.quarterTurns, route = options.route, seams = dryRun.seams}
        end
        local history = game:GetService("ChangeHistoryService")
        local started, recording = pcall(history.TryBeginRecording, history,
            "StudAsset3DAssembleWallKit", "Assemble Wall Kit")
        local ownsRecording = started and recording ~= nil
        -- Studio MCP can already be recording this call as a single Undo action.
        if not ownsRecording and not history:IsRecordingInProgress() then
            return invalid("Studio could not start an Undo recording.")
        end
        local committed, err = pcall(function()
            root.Parent = workspace
            if ownsRecording then history:FinishRecording(recording, Enum.FinishRecordingOperation.Commit) end
        end)
        if not committed then
            if ownsRecording then pcall(history.FinishRecording, history, recording, Enum.FinishRecordingOperation.Cancel) end
            root.Parent = nil
            error(err)
        end
        selection:Set({root})
        local checked, result = pcall(check, root, true)
        if not checked then result = {status = "ERROR", reason = tostring(result)} end
        return {status = "ASSEMBLED", model = root:GetFullName(), check = result}
    end)
    if not root.Parent then root:Destroy() end
    if not ok then return {status = "ERROR", reason = tostring(report)} end
    return report
end

local function isWallKit(model)
    return model:GetAttribute("StudAsset3DWallRoute") ~= nil or model.Name == "Slate Wall Kit"
        or (model:FindFirstChild("Slate Straight") ~= nil and model:FindFirstChild("Slate Corner") ~= nil
            and model:FindFirstChild("Slate Doorway") ~= nil)
end

local function restoreSnapshot(root)
    root = root or selected()
    if not root or not root:IsA("Model") or not root:IsDescendantOf(workspace) then
        return invalid("Select one wall Model in Workspace.")
    end

    local modules, meshes = {}, {}
    for _, item in root:GetChildren() do
        if item:IsA("Model") or item:IsA("BasePart") then
            local mesh, reason = readMesh(item)
            if modules[item.Name] then
                modules[item.Name] = {reason = "Duplicate module name."}
                meshes[item.Name] = nil
            elseif mesh then
                meshes[item.Name] = mesh
                modules[item.Name] = {size = vector(mesh.Size), center = vector(mesh.Position),
                    front = vector(mesh.CFrame.LookVector), up = vector(mesh.CFrame.UpVector)}
            else
                modules[item.Name] = {reason = reason}
            end
        end
    end
    local layout, joints = readLayout(root, true)
    local wallCheck = if layout then measure(root, layout, joints, false) else invalid(joints)
    return {status = "MEASURED", model = root:GetFullName(), modules = modules, wallCheck = wallCheck}, root, meshes
end

local function traversalLayout(root)
    root = root or selected()
    if not root then return invalid("Select one Slate Wall Kit Model in Workspace.") end
    local modules, joints = readLayout(root)
    if not modules then return invalid(joints) end
    local path, current = {}, root
    while current ~= workspace do
        table.insert(path, 1, current.Name)
        current = current.Parent
    end
    local targets, names, signature, doors = {}, {}, {"wall_kit_v1"}, 0
    for _, module in modules do
        local mesh = module.mesh
        local pose = {mesh.CFrame:GetComponents()}
        for i, value in pose do pose[i] = math.round(value * 10000) end
        table.insert(signature, {module.model.Name, module.kind, mesh.Name, mesh.MeshId, mesh.CollisionGroup,
            mesh.CollisionFidelity.Name, mesh.CanCollide, mesh.Anchored, mesh.CanQuery, vector(mesh.Size), pose})
        if module.kind == "Doorway" or module.kind == "Straight" then
            table.insert(targets, {name = module.model.Name, kind = module.kind, mesh = mesh})
            table.insert(names, module.model.Name)
            if module.kind == "Doorway" then doors += 1 end
        end
    end
    for _, joint in joints do
        table.insert(signature, {joint.left.model.Name, joint.right.model.Name,
            vector(joint.left.exit.Position), vector(joint.right.entry.Position)})
    end
    return {status = "READY", model = root:GetFullName(), path = path, targets = names,
        signature = http:JSONEncode(signature), doorways = doors}, targets
end

return {
    isWallKit = isWallKit,
    inspectModel = function(model, quiet)
        local report = check(model, not quiet)
        report.route = "wall_kit"
        report.findings = report.issues or {}
        return report
    end,
    traversalLayout = traversalLayout,
    restoreSnapshot = restoreSnapshot,
    visualModules = function(model) return readLayout(model, true) end,
    showMarkers = show,
    check = function()
        local root = selected()
        if not root then
            pcall(show, {})
            return invalid("Select one Slate Wall Kit or assembled wall Model in Workspace.")
        end
        return check(root, true)
    end,
    assemble = function(options, preview)
        local source = selected()
        if not source then return invalid("Select the Slate Wall Kit source Model in Workspace.") end
        return assemble(source, options, preview)
    end,
}
