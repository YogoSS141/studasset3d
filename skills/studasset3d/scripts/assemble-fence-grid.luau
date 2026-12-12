-- Load this helper in Studio Edit Mode, then call buildFenceGrid(spec).
local bayLength = 6
local maxBays = 64
local epsilon = 0.001
local previewName = "__StudAsset3DFencePreview"
local previewMarker = "StudAsset3DFencePreview"
local blockedColor = Color3.fromRGB(255, 52, 52)
local swingColor = Color3.fromRGB(255, 196, 61)

local function finite(number)
    return number == number and math.abs(number) < math.huge
end

local function integer(number)
    return typeof(number) == "number" and finite(number) and number % 1 == 0
end

local function expandPath(path)
    assert(typeof(path) == "table" and #path >= 2 and #path <= maxBays + 1,
        "Supply at least two grid waypoints and at most 64 bays")
    for index in pairs(path) do
        assert(integer(index) and index >= 1 and index <= #path, "Use an ordered array of grid waypoints")
    end
    for index = 1, #path do
        local point = path[index]
        assert(typeof(point) == "Vector2" and integer(point.X) and integer(point.Y),
            string.format("Waypoint %d must be an integer Vector2", index))
    end

    local nodes, seen = {}, {}
    local function add(point)
        local key = string.format("%d,%d", point.X, point.Y)
        assert(not seen[key], string.format("Path intersects itself at grid (%s), already used by post %d",
            key, seen[key] or 0))
        nodes[#nodes + 1] = point
        seen[key] = #nodes
    end

    add(path[1])
    for index = 2, #path do
        local first = path[index - 1]
        local difference = path[index] - first
        assert((difference.X == 0) ~= (difference.Y == 0),
            string.format("Segment %d must be nonzero and run along X or Z", index - 1))
        local length = math.abs(difference.X) + math.abs(difference.Y)
        assert(#nodes - 1 + length <= maxBays, "The fence footprint exceeds 64 bays")
        local step = difference / length
        for offset = 1, length do
            add(first + step * offset)
        end
    end
    return nodes
end

local function postName(index)
    return string.format("Post %02d", index)
end

local function yawFor(direction)
    return math.atan2(-direction.Y, direction.X)
end

local function cornerYaw(incoming, outgoing)
    -- The source corner accepts rails on its local -X and +Z sides.
    local sides = outgoing - incoming
    if sides.X > 0 then
        return sides.Y > 0 and math.pi / 2 or math.pi
    end
    return sides.Y > 0 and 0 or -math.pi / 2
end

local function template(parent, name, kind)
    local model = assert(parent:FindFirstChild(name), "Missing " .. name)
    assert(model:IsA("Model") and model:GetAttribute("ModuleType") == kind, "Wrong source module " .. name)
    return model
end

local function worldHalfSize(frame, size)
    local right, up, back = frame.RightVector, frame.UpVector, -frame.LookVector
    return Vector3.new(
        math.abs(right.X) * size.X + math.abs(up.X) * size.Y + math.abs(back.X) * size.Z,
        math.abs(right.Y) * size.X + math.abs(up.Y) * size.Y + math.abs(back.Y) * size.Z,
        math.abs(right.Z) * size.X + math.abs(up.Z) * size.Y + math.abs(back.Z) * size.Z
    ) / 2
end

local function swingBounds(leaf)
    local hinge = leaf:GetPivot()
    local frame, size = leaf:GetBoundingBox()
    local minX, minY, minZ = math.huge, math.huge, math.huge
    local maxX, maxY, maxZ = -math.huge, -math.huge, -math.huge
    for _, sx in ipairs({-1, 1}) do
        for _, sy in ipairs({-1, 1}) do
            for _, sz in ipairs({-1, 1}) do
                local corner = frame:PointToWorldSpace(Vector3.new(sx * size.X, sy * size.Y, sz * size.Z) / 2)
                local point = hinge:PointToObjectSpace(corner)
                local x, y, z = point.X, point.Y, point.Z
                minX, maxX = math.min(minX, x, z), math.max(maxX, x, z)
                minZ, maxZ = math.min(minZ, z, -x), math.max(maxZ, z, -x)
                minY, maxY = math.min(minY, y), math.max(maxY, y)
                -- A 90-degree swing can reach an axis extremum between the endpoints.
                local radius = math.sqrt(x * x + z * z)
                if x > 0 and z > 0 then maxX = math.max(maxX, radius) end
                if x < 0 and z < 0 then minX = math.min(minX, -radius) end
                if x > 0 and z < 0 then minZ = math.min(minZ, -radius) end
                if x < 0 and z > 0 then maxZ = math.max(maxZ, radius) end
            end
        end
    end
    local lo, hi = Vector3.new(minX, minY, minZ), Vector3.new(maxX, maxY, maxZ)
    return hinge * CFrame.new((lo + hi) / 2), hi - lo
end

local function previewPart(parent, name, frame, size, color, transparency)
    local part = Instance.new("Part")
    part.Name = name
    part.Size = size
    part.CFrame = frame
    part.Color = color
    part.Material = Enum.Material.Neon
    part.Transparency = transparency
    part.Anchored = true
    part.CanCollide = false
    part.CanTouch = false
    part.CanQuery = false
    part.CastShadow = false
    part.Parent = parent
end

local function drawSwing(parent, hinge, radius, height, color)
    local function segment(name, from, to)
        previewPart(parent, name, CFrame.lookAt((from + to) / 2, to),
            Vector3.new(0.1, 0.1, (to - from).Magnitude), color, 0.12)
    end
    local previous = hinge:PointToWorldSpace(Vector3.new(radius, height, 0))
    for step = 1, 9 do
        local angle = step * math.pi / 18
        local point = hinge:PointToWorldSpace(Vector3.new(radius * math.cos(angle), height, -radius * math.sin(angle)))
        segment("Swing arc", previous, point)
        previous = point
    end
    for _, side in ipairs({-1, 1}) do
        local tail = hinge:PointToWorldSpace(Vector3.new(0.45, height, -radius + side * 0.24))
        segment("Swing arrowhead", tail, previous)
    end
end

local function renderPreview(kit, issues, floorY, swing)
    for _, instance in ipairs(kit:GetDescendants()) do
        if instance:IsA("LuaSourceContainer") or instance:IsA("ProximityPrompt")
            or instance:IsA("ClickDetector") or instance:IsA("DragDetector") then
            instance:Destroy()
        elseif instance:IsA("BasePart") then
            instance.Anchored = true
            instance.CanCollide = false
            instance.CanTouch = false
            instance.CanQuery = false
            instance.CastShadow = false
            instance.Transparency = 0.45 + instance.Transparency * 0.55
        end
    end

    local markers = Instance.new("Folder")
    markers.Name = "Preview Markers"
    markers.Parent = kit
    local markedRegions, markedParts = {}, {}
    for _, issue in ipairs(issues) do
        if not markedRegions[issue.label] then
            local center = issue.frame.Position
            local frame = (issue.frame - center) + Vector3.new(center.X, floorY + 0.07, center.Z)
            previewPart(markers, issue.label .. " blocked area", frame,
                Vector3.new(issue.size.X, 0.08, issue.size.Z), blockedColor, 0.45)
            markedRegions[issue.label] = true
        end
        local part = issue.blockingPart
        if part and not markedParts[part] then
            local marker = Instance.new("BoxHandleAdornment")
            marker.Name = "Blocking part"
            marker.Adornee = part
            marker.Size = part.Size + Vector3.new(0.04, 0.04, 0.04)
            marker.Color3 = blockedColor
            marker.Transparency = 0.72
            marker.AlwaysOnTop = true
            marker.ZIndex = 1
            marker.Parent = markers
            markedParts[part] = true
        end
    end
    if swing then
        drawSwing(markers, swing.hinge, swing.radius, swing.height,
            markedRegions["Garden Gate swing"] and blockedColor or swingColor)
    end
end

local function buildFenceGrid(spec, mode)
    assert(game:GetService("RunService"):IsEdit(), "Assemble the fence in Studio Edit Mode")
    assert(mode == nil or mode == "preview" or mode == "clearPreview", "Use preview, clearPreview, or omit mode")
    local existing = workspace:FindFirstChild(previewName)
    local previousPreview = existing and existing:IsA("Model") and existing:GetAttribute(previewMarker) == 1 and existing
    if mode == "clearPreview" then
        if previousPreview then
            previousPreview:Destroy()
        end
        return
    end
    local preview = mode == "preview"
    assert(not preview or not existing or previousPreview, "The preview model name is already in use")
    assert(typeof(spec) == "table" and typeof(spec.name) == "string" and spec.name:match("%S"),
        "Supply a nonempty model name")
    assert(not preview or spec.name ~= previewName, "Choose a name distinct from the preview model")
    assert(not workspace:FindFirstChild(spec.name), "Choose an unused model name")
    local originXZ = spec.originXZ
    assert(typeof(originXZ) == "Vector2" and finite(originXZ.X) and finite(originXZ.Y)
        and integer(originXZ.X * 4) and integer(originXZ.Y * 4), "Use a world origin on the 0.25-stud grid")
    local nodes = expandPath(spec.path)
    local gate = spec.gate
    if gate ~= nil then
        assert(typeof(gate) == "table" and integer(gate.bay) and gate.bay >= 1 and gate.bay < #nodes,
            "Gate bay must be an expanded bay number along the path")
        assert(gate.hinge == "from" or gate.hinge == "to", 'Set gate.hinge to "from" or "to"')
    end

    local floor = assert(workspace:FindFirstChild("Baseplate"), "Use the intended flat Baseplate")
    assert(floor:IsA("Part") and floor.Shape == Enum.PartType.Block and floor.Anchored and floor.CanCollide
        and math.abs(floor.CFrame.RightVector.Y) < 1e-5 and floor.CFrame.UpVector.Y > 0.999999
        and math.abs(floor.CFrame.LookVector.Y) < 1e-5, "Use a level, anchored block as the floor")
    local floorY = floor.Position.Y + floor.Size.Y / 2
    local origin = CFrame.new(originXZ.X, floorY, originXZ.Y)
    local fence = assert(workspace:FindFirstChild("Voxel Modular Fence"), "Assemble Voxel Modular Fence first")
    local straight = template(fence, "Start Post", "StraightPost")
    local corner = template(fence, "Corner Joint", "CornerPost")
    local rail = template(fence, "Rail A", "FenceRail")

    local gateSource
    if gate then
        gateSource = assert(workspace:FindFirstChild("Voxel Garden Gate"), "Install Voxel Garden Gate first")
        assert(gateSource:IsA("Model") and gateSource:GetAttribute("GardenGateInstalled") == true
            and gateSource:GetAttribute("GateState") == "Closed" and gateSource:GetAttribute("OpenDegrees") == 90,
            "Use the installed closed 90-degree garden gate")
    end

    local kit = Instance.new("Model")
    kit.Name = spec.name
    kit.WorldPivot = origin
    if preview then
        kit:SetAttribute(previewMarker, 1)
        kit:SetAttribute("PreviewFor", spec.name)
    else
        kit:SetAttribute("StudAsset3DFenceKit", 1)
    end
    kit:SetAttribute("GridBayCount", #nodes - 1)
    kit:SetAttribute("GridGateBay", gate and gate.bay or 0)
    kit:SetAttribute("Grid", 0.25)
    kit:SetAttribute("PostSpacing", bayLength)

    local bounds, issues = {}, {}
    local swing
    local overlap = OverlapParams.new()
    overlap.FilterType = Enum.RaycastFilterType.Exclude
    overlap.FilterDescendantsInstances = previousPreview and {floor, previousPreview} or {floor}
    overlap.BruteForceAllSlow = true
    overlap.MaxParts = preview and 0 or 1

    local function report(issue)
        if not preview then
            error(issue.message, 2)
        end
        table.insert(issues, issue)
    end

    local function checkSpace(label, frame, size)
        local offFloor = false
        for _, sx in ipairs({-1, 1}) do
            for _, sz in ipairs({-1, 1}) do
                local point = frame:PointToWorldSpace(Vector3.new(sx * size.X / 2, 0, sz * size.Z / 2))
                local localPoint = floor.CFrame:PointToObjectSpace(point)
                offFloor = offFloor or math.abs(localPoint.X) > floor.Size.X / 2 + epsilon
                    or math.abs(localPoint.Z) > floor.Size.Z / 2 + epsilon
            end
        end
        if offFloor then
            report({code = "beyond_baseplate", label = label, frame = frame, size = size,
                message = label .. " extends beyond the Baseplate"})
        end
        for _, blocking in ipairs(workspace:GetPartBoundsInBox(frame, size, overlap)) do
            local path = blocking:GetFullName()
            report({code = "obstacle", label = label, frame = frame, size = size, blockingPart = blocking,
                blockingPath = path, message = label .. " intersects " .. path})
        end
    end

    local function addModule(source, name, frame)
        local model = assert(source:Clone(), "Source module must be Archivable: " .. source.Name)
        model.Parent = kit
        model.Name = name
        model:PivotTo(frame)
        return model
    end

    local function frameAt(point, yaw)
        return origin * CFrame.new(point.X * bayLength, 0, point.Y * bayLength) * CFrame.Angles(0, yaw, 0)
    end

    local function reserve(model)
        local frame, size = model:GetBoundingBox()
        checkSpace(model.Name, frame, size)
        bounds[model] = {center = frame.Position, half = worldHalfSize(frame, size)}
    end

    local ok, failure = pcall(function()
        local posts = {}
        for index, point in ipairs(nodes) do
            local incoming = index > 1 and point - nodes[index - 1]
            local outgoing = index < #nodes and nodes[index + 1] - point
            local isCorner = incoming and outgoing and incoming:Dot(outgoing) == 0
            local yaw = isCorner and cornerYaw(incoming, outgoing) or yawFor(outgoing or incoming)
            local model = addModule(isCorner and corner or straight, postName(index), frameAt(point, yaw))
            posts[index] = model
            reserve(model)
        end
        for index = 1, #nodes - 1 do
            local first, second = nodes[index], nodes[index + 1]
            if gate and index == gate.bay then
                continue
            end
            local model = addModule(rail, string.format("Rail %02d", index),
                frameAt((first + second) / 2, yawFor(second - first)))
            model:SetAttribute("FenceFrom", postName(index))
            model:SetAttribute("FenceTo", postName(index + 1))
            reserve(model)
        end
        if gate then
            local index = gate.bay
            local hinge = gate.hinge == "from" and index or index + 1
            local latch = gate.hinge == "from" and index + 1 or index
            local model = addModule(gateSource, "Garden Gate", frameAt(nodes[hinge], yawFor(nodes[latch] - nodes[hinge])))
            assert(model:FindFirstChild("Hinge Post"), "The source gate is missing its hinge post"):Destroy()
            model:SetAttribute("FenceFrom", postName(hinge))
            model:SetAttribute("FenceTo", postName(latch))

            local closed = assert(model:FindFirstChild("Closed Barrier"), "The source gate has no closed barrier")
            local leaf = assert(model:FindFirstChild("Gate Leaf"), "The source gate has no leaf")
            assert(closed:IsA("BasePart") and leaf:IsA("Model"), "Invalid installed gate template")
            checkSpace("Garden Gate closed bay", closed.CFrame, closed.Size)
            local swingFrame, swingSize = swingBounds(leaf)
            checkSpace("Garden Gate swing", swingFrame, swingSize)
            if preview then
                local hingePivot = leaf:GetPivot()
                swing = {hinge = hingePivot, radius = math.min(swingSize.X, swingSize.Z) * 0.8,
                    height = hingePivot:PointToObjectSpace(swingFrame.Position).Y}
            end
            local swingHalf = worldHalfSize(swingFrame, swingSize)
            for other, box in pairs(bounds) do
                if other ~= posts[hinge] and other ~= posts[latch] then
                    local distance = box.center - swingFrame.Position
                    local reach = box.half + swingHalf
                    if math.abs(distance.X) < reach.X - epsilon and math.abs(distance.Y) < reach.Y - epsilon
                        and math.abs(distance.Z) < reach.Z - epsilon then
                        report({code = "gate_swing_overlap", label = "Garden Gate swing", frame = swingFrame,
                            size = swingSize, blockingModule = other,
                            message = "Garden Gate swing overlaps " .. other.Name})
                    end
                end
            end
        end

        assert(not workspace:FindFirstChild(spec.name), "The model name is already in use")
        if preview then
            kit.Name = previewName
            kit.Archivable = false
            kit:SetAttribute("IssueCount", #issues)
            renderPreview(kit, issues, floorY, swing)
        end
        kit.Parent = workspace
    end)
    if not ok then
        kit:Destroy()
        error(failure, 2)
    end

    if previousPreview and (preview or previousPreview:GetAttribute("PreviewFor") == spec.name) then
        previousPreview:Destroy()
    end
    if preview then
        print(string.format("STUDASSET3D_FENCE PREVIEW %s, %d bay(s), %d issue(s)", spec.name, #nodes - 1, #issues))
        return kit, issues
    end
    print(string.format("STUDASSET3D_FENCE BUILT %s, %d bay(s)", kit:GetFullName(), #nodes - 1))
    return kit
end

return buildFenceGrid
