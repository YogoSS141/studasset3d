local run = game:GetService("RunService")
local selection = game:GetService("Selection")
local lifetime = 600
local function stateKey(walls)
    return if walls then "StudAsset3DWallRetests" else "StudAsset3DWalkwayRetests"
end

local markerName = "StudAsset3DWalkwayRetestPreview"

local function clearMarker()
    local marker = game:GetService("CoreGui"):FindFirstChild(markerName)
    if marker and marker:GetAttribute(markerName) then marker:Destroy() end
end

local function show(model)
    local camera = workspace.CurrentCamera
    if not camera then return nil end
    local center, size = model:GetBoundingBox()
    local target = center.Position
    camera.CFrame = CFrame.lookAt(target + Vector3.new(1, 0.8, 1).Unit * math.max(10, size.Magnitude), target)
    camera.Focus = CFrame.new(target)
    local core = game:GetService("CoreGui")
    if not core:FindFirstChild(markerName) then
        local marker = Instance.new("Highlight")
        marker.Name = markerName
        marker:SetAttribute(markerName, true)
        marker.Archivable = false
        marker.Adornee = model
        marker.FillColor = Color3.fromRGB(251, 191, 36)
        marker.OutlineColor = Color3.fromRGB(250, 204, 21)
        marker.FillTransparency = 0.8
        marker.Parent = core
    end
    return {focusedModel = model:GetFullName()}
end

local function invalid(reason)
    return {status = "INVALID", reason = reason}
end

local function isSelectedFolder(folder)
    local selected = selection:Get()
    return run:IsStudio() and run:IsEdit() and #selected == 1 and selected[1] == folder
        and folder:IsDescendantOf(workspace)
end

local function prepare(model, entry, walls)
    if walls then
        local prepared = wallKit.traversalLayout(model)
        if prepared.status ~= "READY" then return prepared end
        if #prepared.targets == 0 then return invalid("The wall kit has no straight walls or doorways to test.") end
        prepared.mode = "wall_kit"
        return prepared
    end
    local checker = loadGraded()
    if entry.revision.gateSnapshots then
        return gateScenarios.prepareRetest(gradedTraversal, checker, model, entry.revision.gateSnapshots)
    end
    return gradedTraversal("prepare", model, checker)
end

local function preview(options)
    local walls = options.walls == true
    local key = stateKey(walls)
    _G[key] = nil
    clearMarker()
    local scan = _G.StudAsset3DFolderScan
    if not scan or scan.id ~= options.scanId or scan.expires <= os.clock() or not isSelectedFolder(scan.folder) then
        return invalid("Select the same Workspace folder and preview the retests again.")
    end
    local state = {id = options.previewId, folder = scan.folder, path = scan.path, jobs = {}, expires = os.clock() + lifetime}
    local report = {status = "NO_STALE_TESTS", folder = scan.path, jobs = {}, manual = {}}
    local route = if walls then "wall_kit" else "graded_path"
    local target = if walls then "wall kit" else "walkway"
    if walls then report.skipped = {} end
    for index, asset in ipairs(scan.assets) do
        if asset.route ~= route then continue end
        if walls and asset.status ~= "PASS" then
            local status = if asset.status == "ISSUE" then "NEEDS_FIX" else "NEEDS_REVIEW"
            table.insert(report.manual, {model = asset.path, status = status, findings = asset.findings,
                reason = asset.reason or "Resolve the current wall checks before retesting."})
            continue
        end
        local model = scan.models[index]
        local path = traversalEvidence.workspacePath(model)
        if not path then
            table.insert(report.manual, {model = asset.path, reason = "The " .. target .. " needs a unique Workspace path."})
            continue
        end
        local stored = options.history[tostring(index)]
        local ok, evidence, entry = pcall(traversalEvidence.review, model, stored)
        if not ok then
            table.insert(report.manual, {model = asset.path, reason = "Studio could not verify the previous traversal test."})
            continue
        end
        if evidence.status == "STALE" and entry then
            local preparedOk, prepared = pcall(prepare, model, entry, walls)
            local revision, reason
            if preparedOk then
                reason = prepared.reason
                if prepared.status == "READY" then revision, reason = traversalEvidence.snapshot(model, prepared) end
            end
            if not revision then
                table.insert(report.manual, {model = asset.path, mode = evidence.mode, reason = evidence.reason,
                    blocker = reason or "Studio could not prepare the current " .. target .. "."})
                continue
            end
            table.insert(state.jobs, {model = model, prepared = prepared, revision = revision, stored = stored,
                mode = evidence.mode})
            local job = {jobIndex = #state.jobs, model = asset.path, mode = evidence.mode, reason = evidence.reason}
            if prepared.gates then
                job.gates = {primary = table.concat(prepared.gates.primary.path, " / "),
                    alternate = table.concat(prepared.gates.alternate.path, " / ")}
            end
            table.insert(report.jobs, job)
        elseif evidence.status == "NOT_RUN" or evidence.status == "INCOMPLETE" then
            table.insert(report.manual, {model = asset.path, reason = evidence.reason or "The previous test was incomplete."})
        elseif walls then
            table.insert(report.skipped, {model = asset.path, status = evidence.status, testedAt = evidence.testedAt})
        end
    end
    if #state.jobs > 0 then
        _G[key] = state
        report.status, report.previewId, report.expiresInSeconds = "PREVIEW", state.id, lifetime
        report.viewport = show(state.jobs[1].model)
    elseif #report.manual > 0 then
        report.status = "NEEDS_REVIEW"
    end
    return report
end

local function take(options)
    local walls = options.walls == true
    local state = _G[stateKey(walls)]
    if not state or state.id ~= options.previewId or state.expires <= os.clock() then
        return invalid("The retest preview expired or was replaced. Preview the folder again.")
    end
    if not isSelectedFolder(state.folder) or state.folder:GetFullName() ~= state.path then
        return invalid("Select the folder used for this retest preview.")
    end
    local job = state.jobs[options.jobIndex]
    if not job or job.started then return invalid("Choose an unused job from the approved retest preview.") end
    local reason = traversalEvidence.staleReason(job.model, job.revision, job.mode)
    if reason then return {status = "STALE", reason = reason .. " Preview the folder again."} end
    local evidence = traversalEvidence.review(job.model, job.stored)
    if evidence.status ~= "STALE" or evidence.mode ~= job.mode then
        return {status = "STALE", reason = "The test history changed. Preview the folder again."}
    end
    if walls then
        local check = wallKit.inspectModel(job.model, true)
        if check.status ~= "PASS" then
            return {status = "BLOCKED", reason = check.reason or "The current wall checks need attention. Preview again.",
                check = check}
        end
    end
    local captured = traversalEvidence.capture(job.prepared)
    if captured.status ~= "READY" then return captured end
    job.started = true
    clearMarker()
    state.expires = os.clock() + lifetime
    job.prepared.revision = captured.revision
    return job.prepared
end

return {preview = preview, take = take}
