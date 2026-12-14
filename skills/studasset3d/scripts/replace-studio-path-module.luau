local selection = game:GetService("Selection")
local core = game:GetService("CoreGui")
local history = game:GetService("ChangeHistoryService")
local http = game:GetService("HttpService")
local overlayName = "StudAsset3DModuleReplacement"
local red = Color3.fromRGB(255, 52, 52)

local function blocked(reason)
    return {status = "BLOCKED", reason = reason}
end

local function placedModule(item)
    local path = item.Parent
    return typeof(item:GetAttribute("PathModule")) == "number" and path and path:IsA("Model")
        and path:GetAttribute("ModuleCount") ~= nil and path:IsDescendantOf(workspace)
end

local function selectedPair()
    local selected = selection:Get()
    if #selected ~= 2 then return nil end
    local first, second = selected[1], selected[2]
    if placedModule(first) and not placedModule(second) then return first, second end
    if placedModule(second) and not placedModule(first) then return second, first end
end

local function baseParts(root)
    if root:IsA("BasePart") then return {root} end
    local parts = {}
    for _, item in root:GetDescendants() do
        if item:IsA("BasePart") then table.insert(parts, item) end
    end
    return parts
end

local function attachments(root)
    local byName, ordered = {}, {}
    for _, item in root:GetDescendants() do
        if item:IsA("Attachment") and not item:IsA("Bone") then
            if byName[item.Name] then return nil, "Duplicate attachment name in " .. root.Name .. ": " .. item.Name end
            byName[item.Name] = item
            table.insert(ordered, item)
        end
    end
    table.sort(ordered, function(a, b) return a.Name < b.Name end)
    return byName, ordered
end

local function isWithin(item, root)
    return item and (item == root or item:IsDescendantOf(root))
end

local function externalReference(old, clone)
    local function references(item)
        if isWithin(item, old) then return false end
        if item:IsA("ObjectValue") then return isWithin(item.Value, old) end
        if item:IsA("Model") then return isWithin(item.PrimaryPart, old) end
        if item:IsA("JointInstance") or item:IsA("WeldConstraint") or item:IsA("NoCollisionConstraint") then
            return isWithin(item.Part0, old) or isWithin(item.Part1, old)
        end
        if item:IsA("Constraint") or item:IsA("Beam") or item:IsA("Trail") then
            return isWithin(item.Attachment0, old) or isWithin(item.Attachment1, old)
        end
        return false
    end
    for _, item in game:GetDescendants() do
        if not item:IsDescendantOf(core) and references(item) then return item:GetFullName() end
    end
    for _, item in clone:GetDescendants() do
        if references(item) then return "replacement template: " .. item.Name end
    end
end

local function discard(state, keepClone)
    if not state then return end
    if _G.StudAsset3DModulePreview == state then _G.StudAsset3DModulePreview = nil end
    for _, connection in state.connections do connection:Disconnect() end
    if state.overlay then state.overlay:Destroy() end
    if state.clone and not keepClone then state.clone:Destroy() end
end

local function watch(state, root)
    local function dirty() state.dirty = true end
    local function bind(item)
        table.insert(state.connections, item.Changed:Connect(dirty))
        table.insert(state.connections, item.AttributeChanged:Connect(dirty))
    end
    bind(root)
    for _, item in root:GetDescendants() do bind(item) end
    table.insert(state.connections, root.DescendantAdded:Connect(dirty))
    table.insert(state.connections, root.DescendantRemoving:Connect(dirty))
end

local function measure(pathGrid, state, mark)
    local ref = externalReference(state.old, state.clone)
    if ref then return blocked("An external object references the installed module: " .. ref) end
    local candidate, reason = attachments(state.clone)
    if not candidate then return blocked(reason) end
    local original, ordered = attachments(state.old)
    if not original then return blocked(ordered) end

    local report = pathGrid({
        path = state.path, old = state.old, clone = state.clone, index = state.index, mark = mark,
    }, "inspectReplacement", state.clearance)
    if report.status == "INVALID" then return report end
    for _, oldPort in ordered do
        local newPort = candidate[oldPort.Name]
        local at = newPort and newPort.WorldPosition or oldPort.WorldPosition
        local distance = newPort and (at - oldPort.WorldPosition).Magnitude
        local degrees
        if newPort then
            local _, angle = oldPort.WorldCFrame:ToObjectSpace(newPort.WorldCFrame):ToAxisAngle()
            degrees = math.deg(math.abs(angle))
            degrees = math.min(degrees, 360 - degrees)
        end
        if not newPort or distance > 0.01 or degrees > 1 then
            local code = if newPort then "attachment_changed" else "attachment_missing"
            table.insert(report.findings, {code = code, attachment = oldPort.Name, module = state.index,
                position = {at.X, at.Y, at.Z}, distance = distance, angleDegrees = degrees})
            if mark then mark(oldPort.Name .. " " .. code, CFrame.new(at), Vector3.new(0.45, 0.45, 0.45), red) end
        end
    end
    report.oldModule = state.old:GetFullName()
    report.replacement = state.source:GetFullName()
    report.moduleIndex = state.index
    report.status = if #report.findings > 0 then "ISSUE" else "PASS"
    return report
end

local function preview(pathGrid, clearance)
    discard(_G.StudAsset3DModulePreview)
    if core:FindFirstChild(overlayName) then return blocked("The editor preview name is already in use.") end
    local old, source = selectedPair()
    if not old then return blocked("Select one installed flat-path module and one separate replacement template.") end
    local path = old.Parent
    if isWithin(source, path) or isWithin(path, source) then
        return blocked("Select a replacement template outside the assembled path.")
    end
    for _, object in {old, source} do
        local valid, reason = pcall(pathGrid, object, "validateReplacement")
        if not valid then return blocked(tostring(reason)) end
    end

    local overlay = Instance.new("Folder")
    overlay.Name = overlayName
    overlay.Archivable = false
    local clone = source:Clone()
    clone.Name = old.Name
    for _, attribute in {"PathModule", "PathCell", "PathKind"} do
        clone:SetAttribute(attribute, old:GetAttribute(attribute))
    end
    local pivot = old:GetPivot()
    clone:PivotTo(pivot)
    local state = {
        old = old, source = source, clone = clone, path = path, pathParent = path.Parent, sourceParent = source.Parent,
        index = old:GetAttribute("PathModule"), pivot = pivot, clearance = clearance,
        overlay = overlay, connections = {}, expires = os.clock() + 300,
    }
    local oldSurface = if old:IsA("BasePart") then old else old:FindFirstChild("WalkSurface")
    local function mark(label, frame, size, color, transparency)
        local box = Instance.new("BoxHandleAdornment")
        box.Name = label
        box.Adornee = oldSurface
        box.CFrame = oldSurface.CFrame:ToObjectSpace(frame)
        box.Size = size
        box.Color3 = color
        box.Transparency = transparency or 0.25
        box.AlwaysOnTop = true
        box.ZIndex = if color == red then 5 else 3
        box.Archivable = false
        box.Parent = overlay
    end
    for _, part in baseParts(clone) do
        if part.Transparency < 1 then mark("Proposed " .. part.Name, part.CFrame, part.Size, part.Color, 0.68) end
    end
    local ok, report = pcall(measure, pathGrid, state, mark)
    if not ok or (report.status ~= "PASS" and report.status ~= "ISSUE") then
        discard(state)
        return if ok then report else blocked(tostring(report))
    end

    report.canApply = report.status == "PASS"
    if report.canApply then
        state.id = http:GenerateGUID(false):lower()
        report.previewId = state.id
        watch(state, old)
        watch(state, source)
    else
        clone:Destroy()
        state.clone = nil
    end
    overlay.Parent = core
    _G.StudAsset3DModulePreview = state
    task.delay(300, function()
        if _G.StudAsset3DModulePreview == state then discard(state) end
    end)
    local camera = workspace.CurrentCamera
    if camera then
        local first = report.findings[1]
        local target = if first then Vector3.new(table.unpack(first.position)) else oldSurface.Position
        camera.CFrame = CFrame.lookAt(target + Vector3.new(5, 4, 7), target)
        camera.Focus = CFrame.new(target)
        report.focused = true
    end
    report.markers = #overlay:GetChildren()
    report.status = if report.canApply then "PREVIEW" else "ISSUE"
    return report
end

local function validatedPreview(pathGrid, previewId)
    local state = _G.StudAsset3DModulePreview
    if not state or not state.id or state.id ~= previewId then
        return nil, blocked("This replacement preview is no longer active.")
    end
    local old, source = selectedPair()
    if state.dirty or state.expires <= os.clock() or old ~= state.old or source ~= state.source
        or state.path.Parent ~= state.pathParent or old.Parent ~= state.path or source.Parent ~= state.sourceParent
        or old:GetPivot() ~= state.pivot or state.overlay.Parent ~= core then
        discard(state)
        return nil, blocked("The selected module or template changed. Preview the replacement again.")
    end
    local ok, report = pcall(measure, pathGrid, state)
    if not ok or report.status ~= "PASS" then
        discard(state)
        if not ok then return nil, blocked(tostring(report)) end
        report.reason = report.reason or "The path changed and the replacement no longer passes. Preview again."
        report.status = "BLOCKED"
        return nil, report
    end
    return state, report
end

local function workspacePath(item)
    local path = {}
    while item and item ~= workspace do
        local parent = item.Parent
        if not parent or not item.Archivable then return nil end
        for _, sibling in parent:GetChildren() do
            if sibling ~= item and sibling.Name == item.Name then return nil end
        end
        table.insert(path, 1, item.Name)
        item = parent
    end
    return if item == workspace and #path > 0 then path else nil
end

local function prepareTraversal(pathGrid, previewId)
    local state, report = validatedPreview(pathGrid, previewId)
    if not state then return report end
    if state.index <= 1 or state.index >= state.path:GetAttribute("ModuleCount") then
        return blocked("Select an interior module with a walking seam on both ends.")
    end
    local path, source = workspacePath(state.path), workspacePath(state.source)
    if not path or not source then
        return blocked("The path and template must have unique names among siblings and be copied into Play Mode under Workspace.")
    end
    return {
        status = "READY",
        path = path,
        source = source,
        moduleIndex = state.index,
        pivot = {state.pivot:GetComponents()},
        originalFingerprint = fingerprintPathModule(state.old),
        candidateFingerprint = fingerprintPathModule(state.clone),
    }
end

local function apply(pathGrid, previewId)
    local state, report = validatedPreview(pathGrid, previewId)
    if not state then return report end
    local started, recording = pcall(history.TryBeginRecording, history,
        "StudAsset3DReplacePathModule", "Replace Path Module")
    local ownsRecording = started and recording ~= nil
    -- Studio MCP can already be recording the whole call as a single Undo action.
    if not ownsRecording and not history:IsRecordingInProgress() then
        return blocked("Studio could not start an Undo action.")
    end

    local replacement = state.clone
    local committed, reason = pcall(function()
        old.Parent = nil
        replacement.Parent = state.path
        if ownsRecording then history:FinishRecording(recording, Enum.FinishRecordingOperation.Commit) end
    end)
    if not committed then
        if ownsRecording then pcall(history.FinishRecording, history, recording, Enum.FinishRecordingOperation.Cancel) end
        replacement.Parent = nil
        old.Parent = state.path
        discard(state)
        return blocked(tostring(reason))
    end
    discard(state, true)
    selection:Set({replacement})
    report.status = "APPLIED"
    report.installed = replacement:GetFullName()
    return report
end

return function(pathGrid, options)
    if not game:GetService("RunService"):IsEdit() then return blocked("Run in Studio Edit Mode.") end
    if options.prepareTraversalId then return prepareTraversal(pathGrid, options.prepareTraversalId) end
    if options.previewId then return apply(pathGrid, options.previewId) end
    return preview(pathGrid, options.clearance)
end
