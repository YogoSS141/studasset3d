-- Store a passing restore comparison against the restored model, independently of the source model.
local run = game:GetService("RunService")
local selection = game:GetService("Selection")
local storage = game:GetService("ServerStorage")
local http = game:GetService("HttpService")
local version = 1
local registryName = "StudAsset3DGlbRestoreBaselines"
local registryTag = "StudAsset3DGlbRestoreBaselineVersion"
local captureLifetime = 60
local reviewLifetime = 15 * 60
local maxRecordBytes = 8192
local horizontal = {["+X"] = true, ["-X"] = true, ["+Z"] = true, ["-Z"] = true}
local verdicts = {PASS = true, FAIL = true, PENDING = true}

local function outcome(status, reason)
    return {status = status, reason = reason}
end

local function registry()
    local folder
    for _, child in storage:GetChildren() do
        if child.Name == registryName then
            if folder or not child:IsA("Folder") or child:GetAttribute(registryTag) ~= version then
                return nil, "The GLB restore baseline folder is inconsistent or its name is already in use."
            end
            folder = child
        end
    end
    return folder
end

local function modelRecord(folder, model)
    local record
    if folder then
        for _, item in folder:GetChildren() do
            if item:IsA("ObjectValue") and item.Value == model then
                if record then return nil, "This Model has multiple GLB restore baselines." end
                record = item
            end
        end
    end
    return record
end

local function meshUri(mesh)
    local ok, content = pcall(function() return mesh.MeshContent end)
    if ok then
        if content.SourceType == Enum.ContentSourceType.Uri and content.Uri ~= "" then return content.Uri end
        return nil
    end
    local uri = mesh.MeshId
    return if uri ~= "" then uri else nil
end

local function vectorMatches(left, right)
    if not left or not right then return left == right end
    return left[1] == right[1] and left[2] == right[2] and left[3] == right[3]
end

local function sameMeasurement(previous, current)
    return previous.frontAxis == current.frontAxis and previous.upAxis == current.upAxis
        and vectorMatches(previous.size, current.size) and vectorMatches(previous.pivotLocal, current.pivotLocal)
        and vectorMatches(previous.frontWorld, current.frontWorld)
end

local function capture(studioImport, options)
    local report, source, restored, sourceMesh, restoredMesh = studioImport.measureRestorePair(options)
    if report.status ~= "MEASURED" then return report end
    local sourceUri, restoredUri = meshUri(sourceMesh), meshUri(restoredMesh)
    if not sourceUri or not restoredUri then
        return outcome("REVIEW", "Both meshes need stable geometry references before saving a GLB restore baseline.")
    end
    local pending = {
        options = options, report = report, source = source, restored = restored,
        sourceMesh = sourceMesh, restoredMesh = restoredMesh, sourceUri = sourceUri, restoredUri = restoredUri,
        expires = os.clock() + captureLifetime,
    }
    _G.StudAsset3DGlbRestoreBaselineCapture = pending
    task.delay(captureLifetime, function()
        if _G.StudAsset3DGlbRestoreBaselineCapture == pending then _G.StudAsset3DGlbRestoreBaselineCapture = nil end
    end)
    return report
end

local function validVector(value, positive)
    if type(value) ~= "table" or #value ~= 3 then return false end
    for i = 1, 3 do
        local component = value[i]
        if type(component) ~= "number" or component ~= component or math.abs(component) == math.huge
            or (positive and component <= 0) then return false end
    end
    return true
end

local function readData(record)
    local value = record:GetAttribute("Measurements")
    if type(value) ~= "string" or #value > maxRecordBytes then return nil end
    local ok, data = pcall(http.JSONDecode, http, value)
    if not ok or type(data) ~= "table" or data.version ~= version then return nil end
    local source = data.source
    if type(source) ~= "table" or not validVector(source.size, true) or not validVector(source.pivotLocal, false)
        or not horizontal[source.frontAxis] or source.upAxis ~= "+Y" or type(source.pivotTarget) ~= "string"
        or not horizontal[data.restoredFront] or not horizontal[data.expectedFront]
        or type(data.meshUri) ~= "string" or data.meshUri == "" then return nil end
    return data
end

local function recordMesh(record)
    local children = record:GetChildren()
    local reference = children[1]
    if #children == 1 and reference.Name == "Mesh" and reference:IsA("ObjectValue")
        and (not reference.Value or reference.Value:IsA("MeshPart")) then
        return reference
    end
    return nil
end

local function storeRecord(folder, existing, existingMesh, pending, expectedFront)
    local source = pending.report.source
    local data = http:JSONEncode({
        version = version,
        source = {
            size = source.size, pivotLocal = source.pivotLocal, frontAxis = source.frontAxis,
            upAxis = source.upAxis, pivotTarget = source.pivotTarget,
        },
        restoredFront = pending.report.restored.frontAxis,
        expectedFront = expectedFront,
        meshUri = pending.restoredUri,
    })
    if #data > maxRecordBytes then return false end
    if existing then
        if existingMesh.Value ~= pending.restoredMesh or existing:GetAttribute("Measurements") ~= data then
            existing:SetAttribute("VisualReview", nil)
        end
        existingMesh.Value = pending.restoredMesh
        existing:SetAttribute("Measurements", data)
        return true
    end
    local record = Instance.new("ObjectValue")
    record.Name = pending.options.captureId
    record.Value = pending.restored
    record:SetAttribute("Measurements", data)
    local meshReference = Instance.new("ObjectValue")
    meshReference.Name = "Mesh"
    meshReference.Value = pending.restoredMesh
    meshReference.Parent = record
    if folder then
        record.Parent = folder
    else
        folder = Instance.new("Folder")
        folder.Name = registryName
        folder:SetAttribute(registryTag, version)
        record.Parent = folder
        folder.Parent = storage
    end
    return true
end

local function save(studioImport, options)
    local pending = _G.StudAsset3DGlbRestoreBaselineCapture
    if not pending or pending.options.captureId ~= options.captureId or pending.expires <= os.clock() then
        return outcome("BLOCKED", "The GLB restore comparison expired or was replaced. Compare the two Models again.")
    end
    _G.StudAsset3DGlbRestoreBaselineCapture = nil
    local current, source, restored, sourceMesh, restoredMesh = studioImport.measureRestorePair(pending.options)
    if current.status ~= "MEASURED" or source ~= pending.source or restored ~= pending.restored
        or sourceMesh ~= pending.sourceMesh or restoredMesh ~= pending.restoredMesh
        or meshUri(sourceMesh) ~= pending.sourceUri or meshUri(restoredMesh) ~= pending.restoredUri
        or not sameMeasurement(pending.report.source, current.source)
        or not sameMeasurement(pending.report.restored, current.restored) then
        return outcome("BLOCKED", "The selection or measurements changed. Compare the two Models again.")
    end
    if not horizontal[options.expectedFront] or not horizontal[current.source.frontAxis]
        or not horizontal[current.restored.frontAxis] then
        return outcome("BLOCKED", "Confirm the local and intended front directions before saving.")
    end
    local folder, reason = registry()
    if reason then return outcome("BLOCKED", reason) end
    local existing, recordReason = modelRecord(folder, restored)
    if recordReason then return outcome("BLOCKED", recordReason) end
    local existingMesh = existing and recordMesh(existing)
    if existing and (not existingMesh or not readData(existing)) then
        return outcome("BLOCKED", "The existing GLB restore baseline is invalid. It was left intact.")
    end
    if not existing and folder and folder:FindFirstChild(options.captureId) then
        return outcome("BLOCKED", "This GLB restore baseline ID is already in use.")
    end
    if not storeRecord(folder, existing, existingMesh, pending, options.expectedFront) then
        return outcome("BLOCKED", "The baseline data is too large. Use shorter model or folder names.")
    end
    return {status = "BASELINE_SAVED", model = restored:GetFullName(), schemaVersion = version,
        replaced = existing ~= nil}
end

local function measureSaved(studioImport, model, folder, reason)
    if reason then return outcome("REVIEW", reason) end
    local record, recordReason = modelRecord(folder, model)
    if recordReason then return outcome("REVIEW", recordReason) end
    if not record then return outcome("NO_BASELINE", "This Model has no saved GLB restore baseline.") end
    local data = readData(record)
    if not data then return outcome("REVIEW", "The saved GLB restore baseline could not be read.") end
    local result, mesh = studioImport.measure(model, {front = data.restoredFront})
    if result.status ~= "MEASURED" then return result end
    local meshReference = recordMesh(record)
    if not meshReference or meshReference.Value ~= mesh or meshUri(mesh) ~= data.meshUri then
        return outcome("REVIEW", "The restored mesh changed or was replaced. Compare it with its source again.")
    end
    return {status = "MEASURED", source = data.source, restored = result.object, expectedFront = data.expectedFront},
        model, mesh, record
end

local function recheck(studioImport)
    local selected = selection:Get()
    local model = selected[1]
    if #selected ~= 1 or not model:IsA("Model") or not model:IsDescendantOf(workspace) then
        return outcome("INVALID", "Select only the restored single-mesh Model in Workspace.")
    end
    local folder, reason = registry()
    return measureSaved(studioImport, model, folder, reason)
end

local function visualDigest(packageModule, mesh)
    local ok, digest, reason = pcall(packageModule.visualRevision, mesh)
    if ok then return digest, reason end
    return nil, "Studio could not verify the current appearance."
end

local function validReason(status, reason)
    return type(reason) == "string" and (utf8.len(reason) or math.huge) <= 200
        and (status ~= "FAIL" or reason:match("%S") ~= nil)
end

local function visualReview(saved, digest, reason)
    if not digest then
        return {status = "PENDING", reason = reason or "Studio could not verify the current appearance.",
            stale = saved ~= nil}
    end
    if saved == nil then
        return outcome("PENDING", "Review the current paint and visible studs in the Studio viewport.")
    end

    if type(saved) == "string" and #saved <= maxRecordBytes then
        local ok, entry = pcall(http.JSONDecode, http, saved)
        if ok and type(entry) == "table" and entry.digest == digest and verdicts[entry.status]
            and validReason(entry.status, entry.reason) and type(entry.recordedAt) == "number"
            and entry.recordedAt > 0 and entry.recordedAt < math.huge then
            return {status = entry.status, reason = entry.reason, recordedAt = entry.recordedAt}
        end
    end
    return {status = "PENDING", reason = "The reviewed appearance changed or could not be verified. Review it again.",
        stale = true}
end

local function reviewAppearance(packageModule, mesh, record)
    local digest, reason = visualDigest(packageModule, mesh)
    local saved = record:GetAttribute("VisualReview")
    return visualReview(saved, digest, reason), digest, saved
end

local function releaseReader(studioImport, packageModule)
    local folder, reason = registry()
    if not folder and not reason then return function() return nil end end

    return function(model)
        local report, _, mesh, record = measureSaved(studioImport, model, folder, reason)
        if report.status == "NO_BASELINE" then return nil end
        if record then report.visualReview = reviewAppearance(packageModule, mesh, record) end
        return report
    end
end

local function matchesReview(target, model, mesh, record, digest)
    return target and target.expires > os.clock() and target.model == model and target.mesh == mesh
        and target.record == record and target.digest == digest
        and target.measurements == record:GetAttribute("Measurements")
        and target.saved == record:GetAttribute("VisualReview")
end

local function recheckVisual(studioImport, packageModule)
    local report, model, mesh, record = recheck(studioImport)
    if not record then
        _G.StudAsset3DGlbRestoreVisualTarget = nil
        return report
    end
    local review, digest, saved = reviewAppearance(packageModule, mesh, record)
    report.visualReview = review
    if not digest then
        _G.StudAsset3DGlbRestoreVisualTarget = nil
        return report
    end

    local target = _G.StudAsset3DGlbRestoreVisualTarget
    if not matchesReview(target, model, mesh, record, digest) then
        target = {id = http:GenerateGUID(false):lower(), model = model, mesh = mesh, record = record,
            saved = saved, digest = digest, measurements = record:GetAttribute("Measurements"),
            expires = os.clock() + reviewLifetime}
        _G.StudAsset3DGlbRestoreVisualTarget = target
        task.delay(reviewLifetime, function()
            if _G.StudAsset3DGlbRestoreVisualTarget == target then
                _G.StudAsset3DGlbRestoreVisualTarget = nil
            end
        end)
    end
    report.reviewId = target.id
    return report
end

local function recordVisual(studioImport, options, packageModule)
    local target = _G.StudAsset3DGlbRestoreVisualTarget
    if not target or target.id ~= options.reviewId or target.expires <= os.clock() then
        return outcome("BLOCKED", "Recheck the restored Model to obtain a current visual review ID.")
    end
    if type(options.verdict) ~= "string" or not verdicts[string.upper(options.verdict)] then
        return outcome("BLOCKED", "Choose pass, fail, or pending.")
    end
    local status = string.upper(options.verdict)
    local reason = options.reason
    if reason == nil then reason = "" end
    if type(reason) == "string" then reason = reason:match("^%s*(.-)%s*$") end
    if not validReason(status, reason) then
        return outcome("BLOCKED", "Use a reason of at most 200 characters. A fail verdict needs the observed defect.")
    end

    local _, model, mesh, record = recheck(studioImport)
    local digest = model == target.model and visualDigest(packageModule, mesh)
    if not digest or not matchesReview(target, model, mesh, record, digest) then
        _G.StudAsset3DGlbRestoreVisualTarget = nil
        return outcome("BLOCKED", "The selection, saved baseline, or appearance changed. Recheck and review the Model again.")
    end
    if reason == "" then
        reason = if status == "PASS" then "The required paint and stud checks passed."
            else "Complete the remaining viewport checks."
    end
    local recordedAt = os.time()
    record:SetAttribute("VisualReview", http:JSONEncode({
        status = status, reason = reason, recordedAt = recordedAt, digest = digest,
    }))
    _G.StudAsset3DGlbRestoreVisualTarget = nil
    return {status = "RECORDED", model = model:GetFullName(),
        visualReview = {status = status, reason = reason, recordedAt = recordedAt}}
end

return function(studioImport, action, options, packageModule)
    if not run:IsStudio() or not run:IsEdit() then return outcome("INVALID", "Use Studio Edit Mode.") end
    if action == "capture" then return capture(studioImport, options) end
    if action == "save" then return save(studioImport, options) end
    if action == "recheck" then return recheckVisual(studioImport, packageModule) end
    if action == "recordVisual" then return recordVisual(studioImport, options, packageModule) end
    if action == "releaseReader" then return releaseReader(studioImport, packageModule) end
    return outcome("INVALID", "Unknown GLB restore baseline action.")
end
