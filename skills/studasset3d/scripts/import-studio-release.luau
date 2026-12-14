local selection = game:GetService("Selection")
local run = game:GetService("RunService")
local history = game:GetService("ChangeHistoryService")
local encoding = game:GetService("EncodingService")
local serializer = game:GetService("SerializationService")
local lifetime = 600

local function blocked(reason)
    return {status = "BLOCKED", reason = reason}
end

local function discard(pending)
    if _G.StudAsset3DReleaseImport == pending then _G.StudAsset3DReleaseImport = nil end
    for _, job in pending.jobs do job.model:Destroy() end
    table.clear(pending.jobs)
    table.clear(pending.chunks)
end

local function selectedFolder()
    local current = selection:Get()
    local folder = current[1]
    if run:IsStudio() and run:IsEdit() and #current == 1 and folder:IsA("Folder")
        and folder:IsDescendantOf(workspace) then
        return folder
    end
end

local function active(options)
    local pending = _G.StudAsset3DReleaseImport
    if pending and pending.id == options.previewId and pending.expires > os.clock()
        and selectedFolder() == pending.folder and pending.folder:GetFullName() == pending.path then
        return pending
    end
end

local function begin(options)
    local folder = selectedFolder()
    if not folder then return blocked("Select exactly one destination Folder under Workspace in Studio Edit Mode.") end
    local previous = _G.StudAsset3DReleaseImport
    if previous then discard(previous) end
    local pending = {id = options.previewId, folder = folder, path = folder:GetFullName(),
        jobs = {}, chunks = {}, names = {}, expires = os.clock() + lifetime}
    _G.StudAsset3DReleaseImport = pending
    task.delay(lifetime, function()
        if _G.StudAsset3DReleaseImport == pending then discard(pending) end
    end)
    return {status = "READING"}
end

local function chunk(options)
    local pending = active(options)
    if not pending or pending.ready or #pending.chunks + 1 ~= options.index then
        return blocked("The import transfer or destination changed. Preview again.")
    end
    local bytes = encoding:Base64Decode(buffer.fromstring(options.data))
    table.insert(pending.chunks, buffer.tostring(bytes))
    return {status = "RECEIVED"}
end

local function occupied(folder)
    local names = {}
    for _, child in folder:GetChildren() do
        names[string.lower(child.Name)] = child:GetFullName()
    end
    return names
end

local function stage(options)
    local pending = active(options)
    if not pending or pending.ready then return blocked("The import transfer or destination changed. Preview again.") end
    local bytes = buffer.fromstring(table.concat(pending.chunks))
    table.clear(pending.chunks)
    local hash = buffer.tostring(encoding:ComputeBufferHash(bytes, Enum.HashAlgorithm.Sha256))
    local sha256 = string.gsub(hash, ".", function(byte) return string.format("%02x", string.byte(byte)) end)
    if buffer.len(bytes) ~= options.bytes or sha256 ~= options.sha256 then
        return blocked("The bytes received by Studio differ from the local package. Preview again.")
    end

    local row = {file = options.file, bytes = options.bytes, sha256 = sha256}
    local opened, roots = pcall(serializer.DeserializeInstancesAsync, serializer, bytes)
    local model, findings
    if opened then
        if #roots == 1 then
            local extracted, payload, report = pcall(loadAssetPackage().extract, roots[1])
            if extracted then model, findings = payload, report end
        end
        for _, root in roots do root:Destroy() end
    end
    if active(options) ~= pending then
        if model then model:Destroy() end
        return blocked("The import transfer or destination changed. Preview again.")
    end
    if not model then
        row.status = "INVALID_PACKAGE"
        row.reason = "Studio could not verify one StudAsset3D asset package in this file."
        row.issues = findings and findings.issues
        return row
    end

    row.name = model.Name
    row.counts = findings.counts
    row.hosted = findings.hosted
    local name = string.lower(model.Name)
    local existing = occupied(pending.folder)[name]
    local earlier = pending.names[name]
    if existing or earlier then
        model:Destroy()
        row.status = "NAME_CONFLICT"
        row.reason = if existing then "An item with this name already exists in the destination."
            else "An earlier package in this preview proposes the same name."
        row.conflictsWith = existing or earlier
        return row
    end
    row.status = "READY"
    pending.names[name] = options.file
    table.insert(pending.jobs, {model = model, key = name, row = row})
    return row
end

local function approvedJobs(pending)
    local names = occupied(pending.folder)
    local rows = {}
    for _, job in pending.jobs do
        local conflict = names[job.key]
        if conflict then
            return nil, {status = "BLOCKED", reason = "A name conflict appeared in the destination. Preview again.",
                file = job.row.file, name = job.row.name, conflictsWith = conflict}
        end
        table.insert(rows, job.row)
    end
    return rows
end

local function preview(options)
    local pending = active(options)
    if not pending or pending.ready then return blocked("The import preview or destination changed. Preview again.") end
    local rows, problem = approvedJobs(pending)
    if problem then return problem end
    if #rows == 0 then return {status = "NO_IMPORTS", folder = pending.path} end
    pending.ready = true
    return {status = "PREVIEW", previewId = pending.id, folder = pending.path, jobs = rows,
        expiresInSeconds = math.max(0, math.floor(pending.expires - os.clock()))}
end

local function review(options)
    local pending = active(options)
    if not pending or not pending.ready then
        return blocked("The import preview expired, was replaced, or needs its original destination selected.")
    end
    local rows, problem = approvedJobs(pending)
    if problem then return problem end
    return {status = "READY", jobs = rows}
end

local function importPackages(options)
    local report = review(options)
    if report.status ~= "READY" then return report end
    local pending = active(options)
    local started, recording = pcall(history.TryBeginRecording, history,
        "StudAsset3DImportRelease", "Import Release Packages")
    local ownsRecording = started and recording ~= nil
    -- Studio MCP may already own the recording for this call.
    if not ownsRecording and not history:IsRecordingInProgress() then
        return blocked("Studio could not start an Undo action for this import.")
    end

    local models = {}
    local committed, reason = pcall(function()
        for _, job in pending.jobs do
            job.model.Parent = pending.folder
            assert(job.model.Parent == pending.folder, "Studio could not place an approved model.")
            table.insert(models, job.model)
        end
        if ownsRecording then history:FinishRecording(recording, Enum.FinishRecordingOperation.Commit) end
    end)
    if not committed then
        if ownsRecording then pcall(history.FinishRecording, history, recording, Enum.FinishRecordingOperation.Cancel) end
        discard(pending)
        return blocked("Studio could not place the verified models: " .. tostring(reason))
    end

    _G.StudAsset3DReleaseImport = nil
    for index, row in report.jobs do
        row.status = "IMPORTED"
        row.model = models[index]:GetFullName()
    end
    report.status = "IMPORTED"
    report.folder = pending.path
    local shown = pcall(function()
        selection:Set(models)
        local camera = workspace.CurrentCamera
        if camera then
            local frame, size = models[1]:GetBoundingBox()
            local center = frame.Position
            local distance = math.max(size.Magnitude * 1.5, 6)
            camera.Focus = CFrame.new(center)
            camera.CFrame = CFrame.lookAt(center - camera.CFrame.LookVector * distance, center)
        end
    end)
    report.selectedInStudio = shown
    return report
end

local function cancel(options)
    local pending = _G.StudAsset3DReleaseImport
    if pending and pending.id == options.previewId then discard(pending) end
    return {status = "CLOSED"}
end

return {begin = begin, chunk = chunk, stage = stage, preview = preview, review = review,
    importPackages = importPackages, cancel = cancel}
