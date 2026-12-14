local ROLES = {"primary", "alternate"}
local CLOSED_MARKERS = {
    primary = "StudAsset3DPrimaryClosed",
    alternate = "StudAsset3DAlternateClosed",
}
local POSITION_TOLERANCE = 0.001
local ANGLE_TOLERANCE = 0.001

local function invalid(reason)
    return {status = "INVALID", reason = reason}
end

local function uniqueChild(parent, name)
    local match
    for _, child in parent:GetChildren() do
        if child.Name ~= name then continue end
        if match then return nil end
        match = child
    end
    return match
end

local function workspacePath(instance)
    local path = {}
    while instance ~= workspace do
        local parent = instance.Parent
        if not parent or not instance.Archivable or uniqueChild(parent, instance.Name) ~= instance then
            return nil
        end
        table.insert(path, 1, instance.Name)
        instance = parent
    end
    return path
end

local function findGate(path)
    local part = workspace
    for _, name in path do
        part = uniqueChild(part, name)
        if not part or not part.Archivable then return nil end
    end
    return part
end

local function isIndependentGate(part)
    if not part or not part:IsA("BasePart") or part == workspace.Terrain
        or not part.Anchored or not part.CanCollide or part:FindFirstChildWhichIsA("BasePart", true)
        or #part:GetJoints() > 0 then
        return false
    end
    for _, connected in part:GetConnectedParts(true) do
        if connected ~= part then return false end
    end
    return true
end

local function closedMarker(part)
    local found, role
    for _, child in part:GetChildren() do
        for _, candidate in ROLES do
            if child.Name ~= CLOSED_MARKERS[candidate] then continue end
            if found or child.ClassName ~= "Attachment" or not child.Archivable then return nil end
            found, role = child, candidate
        end
    end
    return found, role
end

local function sameFrame(first, second)
    local _, angle = first:ToObjectSpace(second):ToAxisAngle()
    return (first.Position - second.Position).Magnitude <= POSITION_TOLERANCE
        and math.abs(angle) <= ANGLE_TOLERANCE
end

local function prepareTargets(gradedTraversal, gradedChecker, model, parts)
    local gates = {}
    for _, part in parts do
        if not isIndependentGate(part) or part:IsDescendantOf(model) then
            return invalid("Each gate must be one independent anchored, collidable BasePart outside the walkway Model.")
        end
        local path = workspacePath(part)
        if not path then
            return invalid("The gates need unique Workspace paths and must be copyable into Play Mode.")
        end
        local marker, role = closedMarker(part)
        if not marker or gates[role] then
            return invalid("Give one gate a StudAsset3DPrimaryClosed Attachment and the other a StudAsset3DAlternateClosed Attachment.")
        end
        if sameFrame(part.CFrame, marker.WorldCFrame) then
            return invalid(part.Name .. " needs a closed pose different from its Edit Mode pose.")
        end
        local size = part.Size
        gates[role] = {
            path = path, open = {part.CFrame:GetComponents()}, closed = {marker.WorldCFrame:GetComponents()},
            size = {size.X, size.Y, size.Z}, collisionGroup = part.CollisionGroup,
        }
    end

    local report = gradedTraversal("prepare", model, gradedChecker)
    if report.status ~= "READY" then return report end
    if report.junction ~= "Cross" or report.junctionCount ~= 2 then
        return invalid("The gate test requires two four-way junctions joined by two separate corridors.")
    end
    report.gates = gates
    return report
end

local function prepare(gradedTraversal, gradedChecker)
    local selected = game:GetService("Selection"):Get()
    if #selected ~= 3 then return invalid("Select one graded walkway Model and two gate BaseParts.") end
    local model, parts = nil, {}
    for _, instance in selected do
        if instance:IsA("Model") and not model then
            model = instance
        elseif instance:IsA("BasePart") then
            table.insert(parts, instance)
        end
    end
    if not model or #parts ~= 2 then
        return invalid("Select one graded walkway Model and two gate BaseParts.")
    end

    return prepareTargets(gradedTraversal, gradedChecker, model, parts)
end

local function prepareRetest(gradedTraversal, gradedChecker, model, snapshots)
    local parts = {}
    for _, role in ROLES do
        local path = snapshots[role].path
        local part = findGate(path)
        local _, markerRole
        if part then _, markerRole = closedMarker(part) end
        if markerRole ~= role then
            return invalid("Choose the " .. role .. " gate again: " .. table.concat(path, " / "))
        end
        table.insert(parts, part)
    end
    return prepareTargets(gradedTraversal, gradedChecker, model, parts)
end

local function resolve(gates)
    local resolved = {}
    for _, role in ROLES do
        local snapshot = gates[role]
        local part = findGate(snapshot.path)
        local open = CFrame.new(table.unpack(snapshot.open))
        local closed = CFrame.new(table.unpack(snapshot.closed))
        local size = Vector3.new(table.unpack(snapshot.size))
        if not isIndependentGate(part) or part.CollisionGroup ~= snapshot.collisionGroup
            or (part.Size - size).Magnitude > POSITION_TOLERANCE or not sameFrame(part.CFrame, open) then
            return nil, "The " .. role .. " gate was missing or changed: " .. table.concat(snapshot.path, " / ")
        end
        local marker, markerRole = closedMarker(part)
        if not marker or markerRole ~= role or not sameFrame(marker.WorldCFrame, closed) then
            return nil, "The " .. role .. " gate's closed-pose Attachment was missing or changed: " .. table.concat(snapshot.path, " / ")
        end
        resolved[role] = {part = part, open = open, closed = closed}
    end
    return resolved
end

return {prepare = prepare, prepareRetest = prepareRetest, resolve = resolve}
