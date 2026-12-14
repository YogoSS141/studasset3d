-- Measure one selected asset and compare it with a saved local baseline.
local http = game:GetService("HttpService")
local positionTolerance = 0.01
local rotationTolerance = 1
local markerName = "StudAsset3DVersionFinding"

local function invalid(reason)
    return {status = "INVALID", reason = reason}
end

local function xyz(vector)
    return {vector.X, vector.Y, vector.Z}
end

local function relativePath(root, item)
    local path = {}
    while item ~= root do
        table.insert(path, 1, item.Name)
        item = item.Parent
    end
    return path
end

local function resolvePath(root, path)
    for _, name in path do
        local match
        for _, child in root:GetChildren() do
            if child.Name == name then
                if match then return nil end
                match = child
            end
        end
        if not match then return nil end
        root = match
    end
    return root
end

local function measure(model, baseline)
    local parts, attachments = {}, {}
    if model:IsA("BasePart") then table.insert(parts, model) end
    for _, item in model:GetDescendants() do
        if item:IsA("BasePart") then
            table.insert(parts, item)
        elseif item:IsA("Attachment") and not item:IsA("Bone") and not item:FindFirstAncestorWhichIsA("Bone") then
            table.insert(attachments, item)
        end
    end

    local reference, referencePath
    if baseline then
        referencePath = baseline.referencePart
        reference = resolvePath(model, referencePath)
        if not reference or not reference:IsA("BasePart") then
            return nil, "The baseline's reference part is missing or ambiguous in the selected asset."
        end
    else
        local primary = if model:IsA("Model") then model.PrimaryPart else model
        if primary then
            local path = relativePath(model, primary)
            if resolvePath(model, path) == primary then reference, referencePath = primary, path end
        end
        if not reference then
            local bestKey
            for _, part in parts do
                local path = relativePath(model, part)
                local key = http:JSONEncode(path)
                if (not referencePath or #path < #referencePath or (#path == #referencePath and key < bestKey))
                    and resolvePath(model, path) == part then
                    reference, referencePath, bestKey = part, path, key
                end
            end
        end
        if not reference then return nil, "Select an asset with a uniquely named reference part." end
    end

    local anchor = reference.CFrame
    local min = Vector3.new(math.huge, math.huge, math.huge)
    local max = -min
    for _, part in parts do
        local frame, half = anchor:ToObjectSpace(part.CFrame), part.Size / 2
        local x, y, z = frame.XVector * half.X, frame.YVector * half.Y, frame.ZVector * half.Z
        local radius = Vector3.new(
            math.abs(x.X) + math.abs(y.X) + math.abs(z.X),
            math.abs(x.Y) + math.abs(y.Y) + math.abs(z.Y),
            math.abs(x.Z) + math.abs(y.Z) + math.abs(z.Z))
        local low, high = frame.Position - radius, frame.Position + radius
        min = Vector3.new(math.min(min.X, low.X), math.min(min.Y, low.Y), math.min(min.Z, low.Z))
        max = Vector3.new(math.max(max.X, high.X), math.max(max.Y, high.Y), math.max(max.Z, high.Z))
    end
    local ports, seen = {}, {}
    for _, attachment in attachments do
        local path = relativePath(model, attachment)
        local key = http:JSONEncode(path)
        if seen[key] then return nil, "Duplicate attachment path: " .. key end
        seen[key] = true
        table.insert(ports, {key = key, path = path, frame = anchor:ToObjectSpace(attachment.WorldCFrame)})
    end
    table.sort(ports, function(a, b) return a.key < b.key end)
    return {
        anchor = reference, pivot = anchor:ToObjectSpace(model:GetPivot()), center = (min + max) / 2,
        size = max - min, referencePart = referencePath, ports = ports,
    }
end

local function snapshot(model, current)
    local attachments = {}
    for _, port in current.ports do
        table.insert(attachments, {path = port.path, frame = {port.frame:GetComponents()}})
    end
    return {format = "StudAsset3D.AssetBaseline", version = 1, model = model:GetFullName(),
        referencePart = current.referencePart, dimensions = xyz(current.size),
        pivot = {current.pivot:GetComponents()}, attachments = attachments}
end

local function compare(current, baseline)
    local findings = {}
    local previousPivot = CFrame.new(table.unpack(baseline.pivot))
    local function compareFrame(before, after, path)
        local positionDelta = after.Position - before.Position
        local _, angle = before:ToObjectSpace(after):ToAxisAngle()
        local degrees = math.deg(math.abs(angle))
        degrees = math.min(degrees, 360 - degrees)
        if positionDelta.Magnitude <= positionTolerance and degrees <= rotationTolerance then return end
        local finding = {
            code = if path then "ATTACHMENT_CHANGED" else "PIVOT_CHANGED",
            attachment = path, positionDelta = xyz(positionDelta), distance = positionDelta.Magnitude,
            angleDegrees = degrees,
        }
        if path then
            finding.beforePivotPosition = xyz(previousPivot:PointToObjectSpace(before.Position))
            finding.afterPivotPosition = xyz(current.pivot:PointToObjectSpace(after.Position))
        end
        table.insert(findings, {report = finding, position = after.Position})
    end
    local before = {}
    for _, port in baseline.attachments do before[http:JSONEncode(port.path)] = port end
    for _, port in current.ports do
        local previous = before[port.key]
        if previous then
            compareFrame(CFrame.new(table.unpack(previous.frame)), port.frame, port.path)
            before[port.key] = nil
        else
            table.insert(findings, {
                report = {code = "ATTACHMENT_ADDED", attachment = port.path,
                    afterPivotPosition = xyz(current.pivot:PointToObjectSpace(port.frame.Position))},
                position = port.frame.Position,
            })
        end
    end
    for _, port in baseline.attachments do
        if before[http:JSONEncode(port.path)] then
            local frame = CFrame.new(table.unpack(port.frame))
            table.insert(findings, {
                report = {code = "ATTACHMENT_REMOVED", attachment = port.path,
                    beforePivotPosition = xyz(previousPivot:PointToObjectSpace(frame.Position))},
                position = frame.Position,
            })
        end
    end
    compareFrame(previousPivot, current.pivot)
    local sizeDelta = current.size - Vector3.new(table.unpack(baseline.dimensions))
    if math.max(math.abs(sizeDelta.X), math.abs(sizeDelta.Y), math.abs(sizeDelta.Z)) > positionTolerance then
        table.insert(findings, {
            report = {code = "DIMENSIONS_CHANGED", before = baseline.dimensions, after = xyz(current.size),
                delta = xyz(sizeDelta)},
            position = current.center,
        })
    end
    return findings
end

local function show(model, current, chosen)
    local core = game:GetService("CoreGui")
    local old = core:FindFirstChild(markerName)
    if old and old:GetAttribute(markerName) == true then
        old:Destroy()
        old = nil
    end
    local camera = workspace.CurrentCamera
    if not chosen or not camera or not model:IsDescendantOf(workspace) then return false end

    local target = current.anchor.CFrame:PointToWorldSpace(chosen.position)
    local distance = if chosen.report.attachment then 6 else math.max(6, current.size.Magnitude)
    local offset = Vector3.new(3, 2, 4).Unit * distance
    camera.CFrame = CFrame.lookAt(target + offset, target)
    camera.Focus = CFrame.new(target)
    if not old then
        local marker = Instance.new("SphereHandleAdornment")
        marker.Name = markerName
        marker:SetAttribute(markerName, true)
        marker.Archivable = false
        marker.Adornee = current.anchor
        marker.CFrame = CFrame.new(chosen.position)
        marker.Radius = 0.22
        marker.Color3 = Color3.fromRGB(251, 59, 61)
        marker.AlwaysOnTop = true
        marker.ZIndex = 6
        marker.Parent = core
    end
    return true
end

return function(options)
    if not game:GetService("RunService"):IsEdit() then return invalid("Run in Studio Edit Mode.") end
    local selected = game:GetService("Selection"):Get()
    local model = selected[1]
    if #selected ~= 1 or not (model:IsA("Model") or model:IsA("BasePart")) then
        return invalid("Select one asset Model or BasePart in Studio.")
    end
    local baseline = options.baseline
    local current, reason = measure(model, baseline)
    if not current then return invalid(reason) end
    if not baseline then return {status = "MEASURED", baseline = snapshot(model, current)} end

    local changes = compare(current, baseline)
    local chosen = changes[1]
    if options.focusAttachment then
        local key = http:JSONEncode(options.focusAttachment)
        chosen = nil
        for _, change in changes do
            if change.report.attachment and http:JSONEncode(change.report.attachment) == key then
                chosen = change
                break
            end
        end
        if not chosen then return invalid("The requested attachment has no change in the current comparison.") end
    end
    local findings = {}
    for index = 1, math.min(#changes, 80) do findings[index] = changes[index].report end
    local focused = show(model, current, chosen)
    return {
        status = if #changes == 0 then "MATCH" else "CHANGED",
        model = model:GetFullName(), baselineModel = baseline.model, referencePart = current.referencePart,
        dimensions = xyz(current.size), attachmentCount = #current.ports,
        findings = findings, omittedFindings = #changes - #findings,
        focused = focused, focusedFinding = if focused then chosen.report else nil,
        tolerances = {studs = positionTolerance, degrees = rotationTolerance},
    }
end
