local selection = game:GetService("Selection")
local run = game:GetService("RunService")
local packageModule = loadAssetPackage()
local transfer = loadPackageTransfer()
local glbImport = loadGlbImport()
local state = transfer.state()
local lifetime = 600

local function blocked(reason, model)
    return {status = "BLOCKED", reason = reason, model = model}
end

local function folderIsSelected(folder, path)
    local selected = selection:Get()
    return run:IsStudio() and run:IsEdit() and #selected == 1 and selected[1] == folder
        and folder:IsDescendantOf(workspace) and folder:GetFullName() == path
end

local function modelMatches(job, folder)
    local model = job.model
    local parent = model.Parent
    while parent and parent ~= folder and parent:IsA("Folder") do parent = parent.Parent end
    return parent == folder and model:GetFullName() == job.path and model:GetPivot() == job.pivot
end

local function preview(options)
    local previous = state.releasePreview
    if previous and previous.owner and previous.expires > os.clock() then
        return blocked("A release export is already running for this Studio window.")
    end
    state.releasePreview = nil
    local scan = _G.StudAsset3DFolderScan
    if not scan or scan.id ~= options.scanId or scan.expires <= os.clock()
        or not folderIsSelected(scan.folder, scan.path) then
        return blocked("Select the same asset folder and preview the release export again.")
    end

    local pending = {id = options.previewId, folder = scan.folder, path = scan.path, directory = options.directory,
        jobs = {}, expires = os.clock() + lifetime}
    local packages, portability = {}, {}
    for index, model in ipairs(scan.models) do
        local checked = scan.assets[index]
        if not checked or model:GetFullName() ~= checked.path or not model:IsDescendantOf(scan.folder) then
            return blocked("The checked folder contents changed. Preview the release export again.")
        end
        local package = packageModule.inspect(model)
        packages[index] = package
        package.portability.glbImport = glbImport.read(model, package.portability)
        portability[index] = package.portability
    end
    local scheduled, skipped = {}, {}
    for _, candidate in ipairs(options.jobs) do
        local model = scan.models[candidate.index]
        if not model or model:GetFullName() ~= candidate.path or not model:IsDescendantOf(scan.folder) then
            return blocked("The checked folder contents changed. Preview the release export again.")
        end
        local package = packages[candidate.index]
        if package.ok then
            local summary = {model = candidate.path, filename = candidate.filename, counts = package.counts, assetIndex = candidate.index}
            table.insert(scheduled, summary)
            table.insert(pending.jobs, {model = model, path = candidate.path, file = candidate.filename,
                pivot = model:GetPivot(), digest = package.digest, allowHosted = false})
        else
            table.insert(skipped, {model = candidate.path, status = "PACKAGE_BLOCKED", assetIndex = candidate.index,
                reason = "Resolve the package portability findings before exporting.", issues = package.issues,
                hosted = package.hosted})
        end
    end
    if #scheduled == 0 then return {status = "NO_EXPORTS", skipped = skipped, jobs = scheduled, portability = portability} end
    state.releasePreview = pending
    return {status = "PREVIEW", previewId = pending.id, expiresInSeconds = lifetime,
        skipped = skipped, jobs = scheduled, portability = portability}
end

local function claim(options)
    local pending = state.releasePreview
    if not pending or pending.id ~= options.previewId or pending.owner or pending.expires <= os.clock() then
        return blocked("The release export preview expired, was replaced, or was already used.")
    end
    if pending.directory ~= options.directory or not folderIsSelected(pending.folder, pending.path) then
        return blocked("Use the same selected folder and output directory from the preview.")
    end
    local jobs = {}
    for index, job in ipairs(pending.jobs) do
        if not modelMatches(job, pending.folder) then
            return blocked("The approved model or its placement changed. Preview again.", job.path)
        end
        jobs[index] = {model = job.path, filename = job.file}
    end
    pending.owner = options.owner
    pending.expires = os.clock() + lifetime
    return {status = "CLAIMED", jobs = jobs, folder = pending.path}
end

local function active(options)
    local pending = state.releasePreview
    if pending and pending.owner == options.owner and pending.expires > os.clock()
        and folderIsSelected(pending.folder, pending.path) then
        return pending
    end
    return nil
end

local function stage(options)
    local pending = active(options)
    local job = pending and pending.jobs[options.index]
    local function isCurrent()
        return active(options) == pending and modelMatches(job, pending.folder)
    end
    if not job or not isCurrent() then
        return blocked("The approved folder or model changed. Preview again.", job and job.path)
    end
    pending.expires = os.clock() + lifetime
    local report = transfer.prepare(packageModule, job, options.transferId, isCurrent)
    report.contentsChanged = nil
    return report
end

local function verify(options)
    local pending = active(options)
    if not pending then return blocked("The export preview or selected folder changed.") end
    for _, job in ipairs(pending.jobs) do
        if not modelMatches(job, pending.folder) or packageModule.inspect(job.model).digest ~= job.digest then
            return blocked("An approved model changed during export. Preview again.", job.path)
        end
    end
    return {status = "VERIFIED"}
end

local function finish(options)
    local pending = state.releasePreview
    if pending and pending.owner == options.owner then state.releasePreview = nil end
    return {status = "CLOSED"}
end

return {preview = preview, claim = claim, stage = stage, verify = verify, finish = finish}
