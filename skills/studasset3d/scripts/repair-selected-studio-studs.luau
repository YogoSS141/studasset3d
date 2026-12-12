-- Called in Edit Mode by inspect-studio-mcp.py for a selected Workspace model.
local function repairSelected(checker, model, focus, previewId)
    local coreGui = game:GetService("CoreGui")
    local name = "StudAsset3DMCPRepairPreview"
    local owner = "StudAsset3DRepairPreview"
    local overlay = coreGui:FindFirstChild(name)
    local path = model:GetFullName()
    local stale = "The repair changed. Preview it again before applying."

    local function refuse(reason)
        return {status = "BLOCKED", model = path, reason = reason}
    end

    local function link(parent, key, value)
        local reference = Instance.new("ObjectValue")
        reference.Name = key
        reference.Value = value
        reference.Parent = parent
    end

    local function linked(parent, key)
        local reference = parent:FindFirstChild(key)
        return if reference and reference:IsA("ObjectValue") then reference.Value else nil
    end

    local function slot(operation)
        return string.format("%s/%d/%d", operation.face, operation.column, operation.row)
    end

    if overlay and (not overlay:IsA("Folder") or overlay:GetAttribute(owner) ~= true) then
        return refuse("Studio already has an editor object with the repair preview name.")
    end

    if previewId then
        if not overlay or overlay:GetAttribute("PreviewId") ~= previewId then
            return refuse("This preview is no longer active. Preview the selected model again.")
        end
        if linked(overlay, "Model") ~= model then
            overlay:Destroy()
            return refuse("The selected model changed. Preview it again before applying.")
        end

        local plan = checker.planRepair(model)
        if plan.blocked or #plan.operations == 0 then
            overlay:Destroy()
            return refuse(plan.reason)
        end

        local slots = {}
        local displayed = 0
        for _, marker in overlay:GetChildren() do
            if marker:IsA("BoxHandleAdornment") and marker.Adornee then
                local key = marker:GetAttribute("Slot")
                if type(key) == "string" then
                    slots[marker.Adornee] = slots[marker.Adornee] or {}
                    slots[marker.Adornee][key] = marker
                    displayed += 1
                end
            end
        end
        if displayed ~= #plan.operations then
            overlay:Destroy()
            return refuse(stale)
        end
        for _, operation in plan.operations do
            local byHost = slots[operation.host]
            local marker = byHost and byHost[slot(operation)]
            if not marker or linked(marker, "Source") ~= operation.source
                or linked(marker, "Target") ~= operation.part
                or marker:GetAttribute("Snapshot") ~= checker.repairSnapshot(operation) then
                overlay:Destroy()
                return refuse(stale)
            end
        end

        overlay:Destroy()
        local applied, result = checker.applyRepair(plan, true)
        if not applied then return refuse(result) end
        return {
            status = "APPLIED", model = path, repaired = #plan.operations,
            studs = {status = result.status, faces = result.faces, issues = result.issues, reviews = result.reviews},
        }
    end

    if overlay then overlay:Destroy() end
    local plan = checker.planRepair(model)
    if plan.blocked then return refuse(plan.reason) end
    if #plan.operations == 0 then
        return {status = "NO_CHANGES", model = path, reason = plan.reason}
    end

    local id = game:GetService("HttpService"):GenerateGUID(false):lower()
    local preview = Instance.new("Folder")
    preview.Name = name
    preview.Archivable = false
    preview:SetAttribute(owner, true)
    preview:SetAttribute("PreviewId", id)
    link(preview, "Model", model)

    local added, adjusted = 0, 0
    local details = {}
    for _, operation in plan.operations do
        local marker = Instance.new("BoxHandleAdornment")
        marker.Name = operation.name
        marker.Archivable = false
        marker.Adornee = operation.host
        marker.CFrame = operation.host.CFrame:ToObjectSpace(operation.cframe)
        marker.Size = operation.size
        marker.Color3 = if operation.part then Color3.fromRGB(255, 169, 56) else Color3.fromRGB(65, 219, 168)
        marker.Transparency = 0.45
        marker.AlwaysOnTop = true
        marker.ZIndex = 2
        marker:SetAttribute("Slot", slot(operation))
        marker:SetAttribute("Snapshot", checker.repairSnapshot(operation))
        link(marker, "Source", operation.source)
        if operation.part then link(marker, "Target", operation.part) end
        marker.Parent = preview

        if operation.part then adjusted += 1 else added += 1 end
        if #details < 24 then
            local position = operation.cframe.Position
            local size = operation.size
            table.insert(details, {
                action = if operation.part then "adjust" else "add", path = operation.host:GetFullName(),
                face = operation.face, column = operation.column, row = operation.row,
                position = {position.X, position.Y, position.Z}, size = {size.X, size.Y, size.Z},
            })
        end
    end

    preview.Parent = coreGui
    pcall(checker.clearMarkers)
    local first = plan.operations[1]
    return {
        status = "PREVIEW", model = path, previewId = id, added = added, adjusted = adjusted, operations = details,
        omittedOperations = #plan.operations - #details, focused = focus(first.cframe.Position, first.normal),
    }
end
