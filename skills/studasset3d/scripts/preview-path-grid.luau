-- Load this helper in Studio Edit Mode, then call previewPathGrid(spec, mode).
local previewName = "__StudAsset3DPathPreview"
local previewMarker = "StudAsset3DPathPreview"
local defaultPathName = "StudAsset3DFootpath"
local maxModules = 64
local tolerance = 0.01
local red = Color3.fromRGB(255, 52, 52)
local green = Color3.fromRGB(99, 231, 154)

local function finite(value)
    return typeof(value) == "number" and value == value and math.abs(value) < math.huge
end

local function integer(value)
    return finite(value) and value % 1 == 0
end

local function expandPath(path)
    assert(typeof(path) == "table" and #path >= 2 and #path <= maxModules,
        "Supply an ordered array of 2 to 64 waypoints")
    for index in pairs(path) do
        assert(integer(index) and index >= 1 and index <= #path, "Supply an ordered array of grid waypoints")
    end
    for index = 1, #path do
        local point = path[index]
        assert(typeof(point) == "Vector2" and integer(point.X) and integer(point.Y),
            string.format("Waypoint %d must be an integer Vector2", index))
    end

    local nodes, seen = {}, {}
    local function add(point)
        local key = string.format("%.0f,%.0f", point.X + 0, point.Y + 0)
        assert(not seen[key], "Path crosses or retraces grid cell " .. key)
        seen[key] = true
        nodes[#nodes + 1] = point
    end
    add(path[1])
    for index = 2, #path do
        local first = path[index - 1]
        local difference = path[index] - first
        assert((difference.X == 0) ~= (difference.Y == 0),
            string.format("Segment %d must be nonzero and run along X or Z", index - 1))
        local length = math.abs(difference.X) + math.abs(difference.Y)
        assert(#nodes + length <= maxModules, "The path exceeds 64 modules")
        local step = difference / length
        for offset = 1, length do
            add(first + step * offset)
        end
    end
    return nodes
end

local function isBlock(instance)
    return typeof(instance) == "Instance" and instance:IsA("Part") and instance.Shape == Enum.PartType.Block
end

local function isContainer(instance)
    return instance:IsA("Model") or instance:IsA("Folder")
end

local function validateTemplate(source, kind, applying)
    assert(typeof(source) == "Instance" and (isBlock(source) or source:IsA("Model")),
        "Supply a block Part or Model for " .. kind)
    assert(source.Archivable, kind .. " must be Archivable")
    local surface = source
    if source:IsA("Model") then
        surface = nil
        for _, child in ipairs(source:GetChildren()) do
            if child.Name == "WalkSurface" then
                assert(not surface, kind .. " must have exactly one direct child named WalkSurface")
                surface = child
            end
        end
        assert(isBlock(surface), kind .. " must have a direct block Part named WalkSurface")
    end
    if applying then
        assert(surface.Anchored and surface.CanCollide, kind .. " walk surface must be anchored and collidable")
    end
    for _, descendant in ipairs(source:GetDescendants()) do
        if applying then
            assert(descendant.Archivable, descendant:GetFullName() .. " must be Archivable to assemble an exact copy")
            assert(not (descendant:IsA("LuaSourceContainer") or descendant:IsA("JointInstance")
                or descendant:IsA("Constraint") or descendant:IsA("WeldConstraint")
                or descendant:IsA("NoCollisionConstraint")),
                descendant:GetFullName() .. " must be removed from the static path template before assembly")
        end
        if descendant:IsA("BasePart") then
            assert(isBlock(descendant) and source:IsA("Model"),
                kind .. " geometry must use block Parts inside a Model or Folder")
            local parent = descendant.Parent
            while parent ~= source do
                assert(isContainer(parent) and parent.Archivable,
                    kind .. " geometry must use Archivable Model or Folder containers")
                parent = parent.Parent
            end
            assert(descendant.Archivable, descendant:GetFullName() .. " must be Archivable")
            if applying then
                assert(descendant.Anchored, descendant:GetFullName() .. " must be anchored to assemble a static path")
            end
        end
    end
end

local function yawFor(direction)
    return math.atan2(-direction.Y, direction.X)
end

local function turnYaw(incoming, outgoing)
    -- The source corner connects on its local +X and +Z sides.
    local sides = outgoing - incoming
    if sides.X > 0 then
        return sides.Y > 0 and 0 or math.pi / 2
    end
    return sides.Y > 0 and -math.pi / 2 or math.pi
end

local function bounds(part)
    local frame, size = part.CFrame, part.Size
    local right, up, back = frame.RightVector, frame.UpVector, -frame.LookVector
    local half = Vector3.new(
        math.abs(right.X) * size.X + math.abs(up.X) * size.Y + math.abs(back.X) * size.Z,
        math.abs(right.Y) * size.X + math.abs(up.Y) * size.Y + math.abs(back.Y) * size.Z,
        math.abs(right.Z) * size.X + math.abs(up.Z) * size.Y + math.abs(back.Z) * size.Z
    ) / 2
    return {lo = frame.Position - half, hi = frame.Position + half}
end

local function overlapSize(first, second)
    return first.hi:Min(second.hi) - first.lo:Max(second.lo)
end

local function intersects(first, second)
    local overlap = overlapSize(first, second)
    return overlap.X > tolerance and overlap.Y > tolerance and overlap.Z > tolerance
end

local function describe(box)
    return CFrame.new((box.lo + box.hi) / 2), box.hi - box.lo
end

local function inspectSeam(a, b, step)
    local alongX = math.abs(step.X) >= math.abs(step.Z)
    local positive = (if alongX then step.X else step.Z) > 0
    local before, after = positive and a or b, positive and b or a
    local gap = alongX and after.lo.X - before.hi.X or after.lo.Z - before.hi.Z
    local shared = overlapSize(a, b)
    local width = alongX and shared.Z or shared.X
    local aSize, bSize = a.hi - a.lo, b.hi - b.lo
    local requiredWidth = alongX and math.min(aSize.Z, bSize.Z) or math.min(aSize.X, bSize.X)
    local heightDifference = math.abs(a.hi.Y - b.hi.Y)
    local x = if alongX then (before.hi.X + after.lo.X) / 2 else (math.max(a.lo.X, b.lo.X) + math.min(a.hi.X, b.hi.X)) / 2
    local z = if alongX then (math.max(a.lo.Z, b.lo.Z) + math.min(a.hi.Z, b.hi.Z)) / 2 else (before.hi.Z + after.lo.Z) / 2
    local frame = CFrame.new(x, math.max(a.hi.Y, b.hi.Y) + 0.07, z)
    local band = math.min(requiredWidth, 1.5)
    local size = alongX and Vector3.new(0.18, 0.08, band) or Vector3.new(band, 0.08, 0.18)
    local code, detail, distance
    if gap > tolerance then
        code, detail, distance = "seam_gap", "has a gap to ", gap
    elseif gap < -tolerance then
        code, detail, distance = "seam_overlap", "extends past the joining edge of ", -gap
    elseif width < requiredWidth - tolerance or width <= 0 then
        code, detail, distance = "seam_offset", "does not align across the full seam with ", requiredWidth - width
    elseif heightDifference > tolerance then
        code, detail, distance = "seam_height", "has a deck height mismatch with ", heightDifference
    end
    return frame, size, code, detail, distance
end

local function makeInert(part)
    part.Anchored = true
    part.CanCollide = false
    part.CanTouch = false
    part.CanQuery = false
    part.CastShadow = false
end

local function stripInteractions(container)
    for _, child in ipairs(container:GetChildren()) do
        if isContainer(container) and (isContainer(child) or isBlock(child)) then
            stripInteractions(child)
        elseif container:IsA("Part") and child:IsA("Decal") then
            child.Transparency = 0.45 + child.Transparency * 0.55
            stripInteractions(child)
        else
            child:Destroy()
        end
    end
end

local function drawMarker(anchor, label, frame, size, color, transparency, parent)
    local marker = Instance.new("BoxHandleAdornment")
    marker.Name = label
    marker.Adornee = anchor
    marker.CFrame = anchor.CFrame:ToObjectSpace(frame)
    marker.Size = size
    marker.Color3 = color
    marker.Transparency = transparency
    marker.AlwaysOnTop = true
    marker.ZIndex = color == red and 2 or 1
    marker.Archivable = false
    marker.Parent = parent or anchor
end

local function assembleLayout(spec, kit, nodes, floorY, baseY, overlap, applying)
    local floor, cellSize = spec.floor, spec.cellSize
    local modules, issues, validated = {}, {}, {}
    local anchor = Instance.new("Part")
    anchor.Name = "Preview Markers"
    anchor.Transparency = 1
    anchor.CFrame = CFrame.new(spec.originXZ.X, baseY, spec.originXZ.Y)
    makeInert(anchor)
    anchor.Parent = kit

    local function report(code, module, frame, size, detail, extra)
        local issue = extra or {}
        issue.code, issue.module, issue.label = code, module.index, module.label
        issue.frame, issue.size = frame, size
        issue.message = module.label .. " " .. detail
        issues[#issues + 1] = issue
    end

    for index, point in ipairs(nodes) do
        local incoming = index > 1 and point - nodes[index - 1]
        local outgoing = index < #nodes and nodes[index + 1] - point
        local source, kind, yaw
        if incoming and outgoing and incoming:Dot(outgoing) == 0 then
            source, kind, yaw = spec.turn, "Turn", turnYaw(incoming, outgoing)
        elseif spec.endPiece and (not incoming or not outgoing) then
            source, kind, yaw = spec.endPiece, "End", yawFor(outgoing or -incoming)
        else
            source, kind, yaw = spec.straight, "Straight", yawFor(outgoing or incoming)
        end

        if not validated[source] then
            validateTemplate(source, kind, applying)
            validated[source] = true
        end
        local label = string.format("%s %02d", kind, index)
        local center = Vector3.new(spec.originXZ.X + point.X * cellSize, baseY, spec.originXZ.Y + point.Y * cellSize)
        assert(finite(center.X) and finite(center.Y) and finite(center.Z), "Path contains an out-of-range world position")
        local clone = source:Clone()
        clone.Name = label
        clone.Parent = kit
        clone:PivotTo(CFrame.new(center) * CFrame.Angles(0, yaw, 0))
        clone:SetAttribute("PathModule", index)
        clone:SetAttribute("PathCell", point)
        clone:SetAttribute("PathKind", kind)
        local deck = clone:IsA("Part") and clone or clone:FindFirstChild("WalkSurface")
        local geometry, envelope = {}, nil
        for _, part in ipairs(clone:IsA("Part") and {clone} or clone:GetDescendants()) do
            if part:IsA("Part") then
                assert(part.CFrame.UpVector.Y > 0.999999
                    and math.max(math.abs(part.CFrame.RightVector.X), math.abs(part.CFrame.RightVector.Z)) > 0.999999,
                    part:GetFullName() .. " must be upright and grid-aligned relative to the template pivot")
                local box = bounds(part)
                geometry[#geometry + 1] = box
                envelope = envelope and {lo = envelope.lo:Min(box.lo), hi = envelope.hi:Max(box.hi)} or box
            end
        end
        modules[index] = {label = label, index = index, deck = bounds(deck), clone = clone,
            geometry = geometry, envelope = envelope}
    end

    for _, module in ipairs(modules) do
        local deck = module.deck
        local frame, size = describe(deck)
        local offFloor = false
        for _, x in ipairs({deck.lo.X, deck.hi.X}) do
            for _, z in ipairs({deck.lo.Z, deck.hi.Z}) do
                local corner = floor.CFrame:PointToObjectSpace(Vector3.new(x, floorY, z))
                offFloor = offFloor or math.abs(corner.X) > floor.Size.X / 2 + tolerance
                    or math.abs(corner.Z) > floor.Size.Z / 2 + tolerance
            end
        end
        local gap = deck.lo.Y - floorY
        local supportIssue
        if offFloor then
            supportIssue = "unsupported"
            report(supportIssue, module, frame, size, "extends beyond the designated floor")
        elseif gap > tolerance then
            supportIssue = "ground_gap"
            report(supportIssue, module, frame, size, string.format("sits %.3f studs above the floor", gap),
                {distance = gap})
        end

        local obstacleFound = false
        local envelope = {lo = module.geometry[1].lo, hi = module.geometry[1].hi}
        for _, box in ipairs(module.geometry) do
            envelope.lo = envelope.lo:Min(box.lo)
            envelope.hi = envelope.hi:Max(box.hi)
        end
        if not offFloor and envelope.lo.Y < floorY - tolerance then
            supportIssue = "ground_penetration"
            local lowFrame, lowSize = describe(envelope)
            report(supportIssue, module, lowFrame, lowSize, "extends below the designated floor top",
                {distance = floorY - envelope.lo.Y})
        end
        local areaFrame, areaSize = describe(envelope)
        for _, obstacle in ipairs(workspace:GetPartBoundsInBox(areaFrame, areaSize, overlap)) do
            local obstacleBounds = bounds(obstacle)
            for _, box in ipairs(module.geometry) do
                if intersects(box, obstacleBounds) then
                    local blockFrame, blockSize = describe(box)
                    local path = obstacle:GetFullName()
                    report("obstacle", module, blockFrame, blockSize, "intersects " .. path,
                        {blockingPart = obstacle, blockingPath = path})
                    drawMarker(anchor, module.label .. " obstacle " .. obstacle.Name, obstacle.CFrame,
                        obstacle.Size + Vector3.new(0.04, 0.04, 0.04), red, 0.72)
                    obstacleFound = true
                    break
                end
            end
        end
        if supportIssue or obstacleFound then
            local top = Vector3.new(frame.X, deck.hi.Y + 0.06, frame.Z)
            drawMarker(anchor, module.label .. " " .. (supportIssue or "blocked"), CFrame.new(top),
                Vector3.new(size.X, 0.06, size.Z), red, 0.56)
        end
    end

    for index = 1, #modules - 1 do
        local first, second = modules[index], modules[index + 1]
        local step = nodes[index + 1] - nodes[index]
        local markerFrame, markerSize, code, detail, distance =
            inspectSeam(first.deck, second.deck, Vector3.new(step.X, 0, step.Y))
        if code then
            report(code, first, markerFrame, markerSize,
                detail .. second.label .. string.format(" (%.3f studs)", distance),
                {nextModule = second.index, distance = distance})
        end
        drawMarker(anchor, string.format("Seam %02d %s", index, code or "connected"),
            markerFrame, markerSize, code and red or green, 0.2)
    end

    for index, first in ipairs(modules) do
        for otherIndex = index + 1, #modules do
            local second = modules[otherIndex]
            if not intersects(first.envelope, second.envelope) then continue end
            local crossing
            for _, a in ipairs(first.geometry) do
                for _, b in ipairs(second.geometry) do
                    if intersects(a, b) then
                        crossing = {lo = a.lo:Max(b.lo), hi = a.hi:Min(b.hi)}
                        break
                    end
                end
                if crossing then break end
            end
            if crossing then
                local frame, size = describe(crossing)
                report("module_overlap", first, frame, size, "overlaps " .. second.label, {otherModule = otherIndex})
                drawMarker(anchor, first.label .. " overlaps " .. second.label, frame, size, red, 0.3)
            end
        end
    end
    if applying and #issues == 0 then
        anchor:Destroy()
    else
        for _, module in ipairs(modules) do
            local clone = module.clone
            stripInteractions(clone)
            for _, part in ipairs(clone:IsA("Part") and {clone} or clone:GetDescendants()) do
                if part:IsA("Part") then
                    makeInert(part)
                    part.Transparency = 0.45 + part.Transparency * 0.55
                end
            end
        end
    end
    return issues
end

local function inspectPlacedPath(model, clearanceHeight, showMarkers, replacement)
    local name = "StudAsset3DPlacedPathMarkers"
    local core = game:GetService("CoreGui")
    local previous = core:FindFirstChild(name)
    local owned = previous and previous:IsA("Folder") and previous:GetAttribute("StudAsset3DPlacedPath") == true
    if showMarkers and owned then previous:Destroy() end
    local function invalid(reason)
        return {status = "INVALID", reason = reason}
    end
    if typeof(model) ~= "Instance" or not model:IsA("Model") or not model:IsDescendantOf(workspace) then
        return invalid("Select one assembled grid path Model under Workspace.")
    end
    local count = model:GetAttribute("ModuleCount")
    if model:GetAttribute(previewMarker) or not integer(count) or count < 2 or count > maxModules then
        return invalid("Select an assembled grid path with 2 to 64 numbered modules.")
    end
    clearanceHeight = clearanceHeight or 6
    if not finite(clearanceHeight) or clearanceHeight < 1 or clearanceHeight > 30 then
        return invalid("Use a clearance height from 1 to 30 studs.")
    end

    local modules = {}
    for _, child in model:GetChildren() do
        local index = child:GetAttribute("PathModule")
        if index == nil then continue end
        if not integer(index) or index < 1 or index > count or modules[index] then
            return invalid("The path has an invalid or duplicate PathModule index at " .. child:GetFullName() .. ".")
        end
        local item = if replacement and child == replacement.old then replacement.clone else child
        local surface = item
        if item:IsA("Model") then
            surface = nil
            for _, part in item:GetChildren() do
                if part.Name ~= "WalkSurface" then continue end
                if surface then return invalid("Module " .. index .. " has more than one WalkSurface.") end
                surface = part
            end
        end
        if not isBlock(surface) or surface.CFrame.UpVector.Y <= 0.999999
            or math.max(math.abs(surface.CFrame.RightVector.X), math.abs(surface.CFrame.RightVector.Z)) <= 0.999999 then
            return invalid("Module " .. index .. " needs an upright, grid-aligned block WalkSurface.")
        end
        modules[index] = {item = item, surface = surface, box = bounds(surface)}
    end
    for index = 1, count do
        if not modules[index] then return invalid("The path is missing module " .. index .. ".") end
    end

    local overlay
    if showMarkers and (not previous or owned) then
        overlay = Instance.new("Folder")
        overlay.Name = name
        overlay.Archivable = false
        overlay:SetAttribute("StudAsset3DPlacedPath", true)
    end
    local function mark(module, label, frame, size, color)
        if overlay then drawMarker(module.surface, label, frame, size, color, 0.26, overlay) end
        if replacement and replacement.mark then replacement.mark(label, frame, size, color) end
    end

    local findings = {}
    local function report(code, index, position, detail)
        local finding = detail or {}
        finding.code, finding.module, finding.path = code, index, modules[index].surface:GetFullName()
        finding.position = {position.X, position.Y, position.Z}
        table.insert(findings, finding)
    end

    local grid = model:GetPivot()
    local gridX, gridZ = model:GetAttribute("PathGridX"), model:GetAttribute("PathGridZ")
    local hasGrid = typeof(gridX) == "Vector3" and typeof(gridZ) == "Vector3"
    local firstSeam = if replacement then math.max(1, replacement.index - 1) else 1
    local lastSeam = if replacement then math.min(count - 1, replacement.index) else count - 1
    for index = firstSeam, lastSeam do
        local first, second = modules[index], modules[index + 1]
        local firstCell, secondCell = first.item:GetAttribute("PathCell"), second.item:GetAttribute("PathCell")
        local step = second.item:GetPivot().Position - first.item:GetPivot().Position
        if hasGrid and typeof(firstCell) == "Vector2" and typeof(secondCell) == "Vector2" then
            local delta = secondCell - firstCell
            if (math.abs(delta.X) + math.abs(delta.Y)) ~= 1 then
                if overlay then overlay:Destroy() end
                return invalid("The stored grid cells for modules " .. index .. " and " .. (index + 1) .. " are not adjacent.")
            end
            step = grid:VectorToWorldSpace(gridX * delta.X + gridZ * delta.Y)
        end
        local frame, size, code, _, distance = inspectSeam(first.box, second.box, step)
        if math.max(math.abs(step.X), math.abs(step.Z)) <= tolerance then
            code, distance = "seam_direction", nil
        end
        if code then report(code, index, frame.Position, {nextModule = index + 1, distance = distance}) end
        mark(first, string.format("Seam %02d %s", index, code or "connected"), frame, size, code and red or green)
    end

    local overlap = OverlapParams.new()
    overlap.FilterType = Enum.RaycastFilterType.Exclude
    overlap.RespectCanCollide = true
    local candidateParts = {}
    if replacement then
        local clone = replacement.clone
        for _, part in if clone:IsA("BasePart") then {clone} else clone:GetDescendants() do
            if not part:IsA("BasePart") then continue end
            if part.CFrame.UpVector.Y <= 0.999999
                or math.max(math.abs(part.CFrame.RightVector.X), math.abs(part.CFrame.RightVector.Z)) <= 0.999999 then
                return invalid("The replacement's blocks must be upright and grid-aligned at the target pivot.")
            end
            if part.CanCollide then table.insert(candidateParts, part) end
        end
    end
    for index, module in ipairs(modules) do
        local surface, box = module.surface, module.box
        local center = Vector3.new(surface.Position.X, box.hi.Y, surface.Position.Z)
        local width, depth = box.hi.X - box.lo.X, box.hi.Z - box.lo.Z
        local nearby = not replacement or math.abs(index - replacement.index) <= 1
        if nearby and (not surface.Anchored or not surface.CanCollide) then
            report("walk_surface", index, center)
            mark(module, "Non-walkable deck", CFrame.new(center), Vector3.new(width, 0.08, depth), red)
        end
        overlap.FilterDescendantsInstances =
            if replacement then {surface, workspace.Terrain, replacement.old} else {surface, workspace.Terrain}
        local frame = CFrame.new(center + Vector3.yAxis * clearanceHeight / 2)
        local size = Vector3.new(math.max(width - 2 * tolerance, width / 2),
            clearanceHeight - 2 * tolerance, math.max(depth - 2 * tolerance, depth / 2))
        local lowest, lowestGap, lowestPath
        local function consider(blocker)
            local gap = math.max(0, bounds(blocker).lo.Y - center.Y)
            local path = blocker:GetFullName()
            if not lowest or gap < lowestGap or (gap == lowestGap and path < lowestPath) then
                lowest, lowestGap, lowestPath = blocker, gap, path
            end
        end
        if nearby then
            for _, blocker in workspace:GetPartBoundsInBox(frame, size, overlap) do consider(blocker) end
        end
        if replacement then
            local clearance = {lo = frame.Position - size / 2, hi = frame.Position + size / 2}
            for _, part in candidateParts do
                if part ~= surface and intersects(bounds(part), clearance) then consider(part) end
            end
        end
        if lowest then
            local at = Vector3.new(math.clamp(lowest.Position.X, box.lo.X, box.hi.X), center.Y + lowestGap,
                math.clamp(lowest.Position.Z, box.lo.Z, box.hi.Z))
            report("headroom", index, at, {blocker = lowestPath, available = lowestGap, required = clearanceHeight})
            mark(module, "Low clearance: " .. lowest.Name, lowest.CFrame, lowest.Size, red)
        end
    end
    if replacement then
        overlap.FilterDescendantsInstances = {replacement.old, workspace.Terrain}
        for _, part in candidateParts do
            local box = bounds(part)
            for _, blocker in workspace:GetPartBoundsInBox(part.CFrame, part.Size, overlap) do
                if intersects(box, bounds(blocker)) then
                    report("replacement_overlap", replacement.index, part.Position, {blocker = blocker:GetFullName()})
                    mark(modules[replacement.index], "Replacement overlaps " .. blocker.Name,
                        part.CFrame, part.Size, red)
                    break
                end
            end
        end
    end

    local markerCount = 0
    if overlay then
        overlay.Parent = core
        markerCount = #overlay:GetChildren()
    end
    local first, camera = findings[1], workspace.CurrentCamera
    local focused = first ~= nil and camera ~= nil and markerCount > 0
    if focused then
        local position = Vector3.new(table.unpack(first.position))
        camera.CFrame = CFrame.lookAt(position + Vector3.new(4, 4, 7), position)
        camera.Focus = CFrame.new(position)
    end
    return {
        status = if #findings > 0 then "ISSUE" else "PASS",
        model = model:GetFullName(), modules = count, seams = lastSeam - firstSeam + 1, clearanceHeight = clearanceHeight,
        findings = findings, markers = markerCount, focused = focused,
    }
end

local function previewPathGrid(spec, mode, clearanceHeight, showMarkers)
    assert(game:GetService("RunService"):IsEdit(), "Use the path helper in Studio Edit Mode")
    if mode == "inspectPlaced" then return inspectPlacedPath(spec, clearanceHeight, showMarkers ~= false) end
    if mode == "inspectReplacement" then return inspectPlacedPath(spec.path, clearanceHeight, false, spec) end
    if mode == "validateReplacement" then return validateTemplate(spec, "Replacement", true) end
    assert(mode == nil or mode == "preview" or mode == "apply" or mode == "clearPreview",
        "Use preview, apply, or clearPreview")
    assert(typeof(spec) == "table" or (spec == nil and mode == "clearPreview"),
        "Supply a path preview specification")
    local previewParent = spec and spec.previewParent
    if previewParent == nil then previewParent = workspace end
    assert(previewParent == workspace or (typeof(previewParent) == "Instance" and isContainer(previewParent)
        and previewParent:IsDescendantOf(workspace)), "Supply a Folder or Model in Workspace as previewParent")
    local existing = previewParent:FindFirstChild(previewName)
    local previous = existing and existing:IsA("Model") and existing:GetAttribute(previewMarker) == 1 and existing
    if mode == "clearPreview" then
        if previous then previous:Destroy() end
        return
    end
    assert(not existing or previous, "The path preview name is already in use")
    local applying = mode == "apply"
    local pathName = spec.name
    if applying then
        if pathName == nil then pathName = defaultPathName end
        assert(typeof(pathName) == "string" and pathName:find("%S") and pathName ~= previewName,
            "Supply a nonblank spec.name distinct from the preview name")
    end
    local origin, cellSize, floor = spec.originXZ, spec.cellSize, spec.floor
    assert(typeof(origin) == "Vector2" and finite(origin.X) and finite(origin.Y), "Supply a finite Vector2 originXZ")
    assert(finite(cellSize) and cellSize > tolerance, "Supply cellSize greater than 0.01 studs")
    assert(isBlock(floor) and floor:IsDescendantOf(workspace) and floor.Anchored and floor.CanCollide
        and floor.CFrame.UpVector.Y > 0.999999, "Supply a level, anchored, collidable block Part in Workspace as floor")
    local floorY = floor.Position.Y + floor.Size.Y / 2
    local baseY = spec.baseY
    if baseY == nil then baseY = floorY end
    assert(finite(baseY), "Supply a finite baseY or omit it to use the floor top")
    local nodes = expandPath(spec.path)
    local overlap = OverlapParams.new()
    overlap.FilterType = Enum.RaycastFilterType.Exclude
    overlap.FilterDescendantsInstances = previous and {workspace.Terrain, previous} or {workspace.Terrain}
    overlap.BruteForceAllSlow = true

    local kit = Instance.new("Model")
    kit:SetAttribute("ModuleCount", #nodes)
    local ok, issues = pcall(assembleLayout, spec, kit, nodes, floorY, baseY, overlap, applying)
    if not ok then
        kit:Destroy()
        error(issues, 2)
    end

    if applying and #issues == 0 then
        if workspace:FindFirstChild(pathName) then
            kit:Destroy()
            error("A Workspace child already uses the path name " .. pathName, 2)
        end
        kit.Name = pathName
        local grid = kit:GetPivot()
        kit.WorldPivot = grid
        kit:SetAttribute("PathGridX", grid:VectorToObjectSpace(Vector3.xAxis))
        kit:SetAttribute("PathGridZ", grid:VectorToObjectSpace(Vector3.zAxis))
        local history = game:GetService("ChangeHistoryService")
        local started, recording = pcall(history.TryBeginRecording, history,
            "StudAsset3DPathAssembly", "Assemble Footpath")
        if not started or not recording then
            kit:Destroy()
            error(started and "Studio could not begin an undo recording for the path" or recording, 2)
        end
        local committed, failure = pcall(function()
            kit.Parent = workspace
            history:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
        end)
        if not committed then
            pcall(history.FinishRecording, history, recording, Enum.FinishRecordingOperation.Cancel)
            kit:Destroy()
            error(failure, 2)
        end
        if previous then previous:Destroy() end
        print(string.format("STUDASSET3D_PATH APPLIED %d module(s) to %s", #nodes, kit:GetFullName()))
        return kit, issues
    end

    kit.Name = previewName
    kit.Archivable = false
    kit:SetAttribute(previewMarker, 1)
    kit:SetAttribute("IssueCount", #issues)
    kit.Parent = previewParent
    if previous then previous:Destroy() end
    print(string.format("STUDASSET3D_PATH PREVIEW %d module(s), %d issue(s)", #nodes, #issues))
    if applying then return nil, issues, kit end
    return kit, issues
end

return previewPathGrid
