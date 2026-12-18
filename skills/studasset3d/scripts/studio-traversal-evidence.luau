local http = game:GetService("HttpService")
local run = game:GetService("RunService")
local gateRoles = {"primary", "alternate"}
local fixtureAttributes = {
    LandingKind = true,
    LandingCount = true,
    RunCount = true,
    SectionCount = true,
    PartCount = true,
    DeckPartCount = true,
    GuardrailCount = true,
    StudAsset3DGradedPath = true,
}
local captureLifetime = 600
local maxPendingCaptures = 16

local function inEditMode()
    return run:IsStudio() and run:IsEdit()
end

local function session()
    local state = _G.StudAsset3DTraversalEvidence
    if not state then
        state = {models = setmetatable({}, {__mode = "k"}), pending = {}, sequence = 0}
        _G.StudAsset3DTraversalEvidence = state
    end
    return state
end

local function locate(path)
    local parent = workspace
    for _, name in path do
        local match
        for _, child in parent:GetChildren() do
            if child.Name ~= name then continue end
            if match then return nil end
            match = child
        end
        if not match then return nil end
        parent = match
    end
    return parent
end

local function workspacePath(model)
    local path, current = {}, model
    while current and current ~= workspace do
        table.insert(path, 1, current.Name)
        current = current.Parent
    end
    if current == workspace and locate(path) == model then return path end
    return nil
end

local function modelRevision(model, mode)
    if mode == "wall_kit" then
        return wallKit.traversalLayout(model).signature
    end
    local values = {}
    local function appendAttributes(instance, path)
        for name, value in instance:GetAttributes() do
            if fixtureAttributes[name] or name:sub(1, 4) == "Path" then
                local kind = typeof(value)
                local encoded = if kind == "number" then string.format("%.17g", value) else tostring(value)
                table.insert(values, http:JSONEncode({path, name, kind, encoded}))
            end
        end
    end
    appendAttributes(model, {})
    for _, child in model:GetDescendants() do
        if not child:IsA("BasePart") and not child:IsA("Model") then continue end
        local path, current = {}, child
        while current ~= model do
            table.insert(path, 1, current.Name)
            current = current.Parent
        end
        appendAttributes(child, path)
    end
    table.sort(values)
    return http:JSONEncode({
        fingerprintPathModule(model), {model:GetPivot():GetComponents()}, values,
    })
end

local function gateRevision(snapshots)
    local gates, reason = gateScenarios.resolve(snapshots)
    if not gates then return nil, reason end
    local revisions = {}
    for _, role in gateRoles do
        local part = gates[role].part
        revisions[role] = {part = part, fingerprint = fingerprintPathModule(part)}
    end
    return revisions
end

local function staleReason(model, revision, mode)
    local target = if mode == "wall_kit" then "wall kit" else "walkway"
    if locate(revision.path) ~= model then return "The tested " .. target .. " was moved, renamed, or replaced." end
    if modelRevision(model, mode) ~= revision.modelRevision then
        return "The " .. target .. " geometry, collision settings, or authored route changed."
    end
    if revision.gateSnapshots then
        local current, reason = gateRevision(revision.gateSnapshots)
        if not current then return reason end
        for _, role in gateRoles do
            local savedGate = revision.gates[role]
            if (savedGate.part and current[role].part ~= savedGate.part)
                or current[role].fingerprint ~= savedGate.fingerprint then
                return "The " .. role .. " gate was replaced or its collision geometry changed: "
                    .. table.concat(revision.gateSnapshots[role].path, " / ")
            end
        end
    end
    return nil
end

local function snapshot(model, prepared)
    if not model or not model:IsA("Model") or locate(prepared.path) ~= model then
        return nil, "The walkway needs a unique Workspace path before testing."
    end
    local gates
    if prepared.gates then
        local reason
        gates, reason = gateRevision(prepared.gates)
        if not gates then return nil, reason end
    end
    local mode = if prepared.mode == "wall_kit" then "wall_kit" elseif gates then "gate_scenarios" else "graded_walkway"
    local signature = modelRevision(model, mode)
    if not signature or (mode == "wall_kit" and signature ~= prepared.signature) then
        return nil, "The wall layout changed before recording its test revision."
    end
    return {
        model = model, path = prepared.path, modelRevision = signature, mode = mode,
        gateSnapshots = prepared.gates, gates = gates,
    }
end

local function capture(prepared)
    if not inEditMode() then return {status = "INVALID", reason = "Capture traversal evidence in Studio Edit Mode."} end
    local revision, reason = snapshot(locate(prepared.path), prepared)
    if not revision then return {status = "INVALID", reason = reason} end

    local state = session()
    local now = os.clock()
    local count, oldestKey, oldestTime = 0, nil, math.huge
    for key, prior in state.pending do
        if prior.expires <= now then
            state.pending[key] = nil
        else
            count += 1
            if prior.expires < oldestTime then oldestKey, oldestTime = key, prior.expires end
        end
    end
    if count >= maxPendingCaptures then state.pending[oldestKey] = nil end

    local key = http:GenerateGUID(false)
    revision.expires = now + captureLifetime
    state.pending[key] = revision
    return {status = "READY", revision = key}
end

local function record(prepared, evidence)
    if not inEditMode() then return {status = "INVALID", reason = "Record traversal evidence in Studio Edit Mode."} end
    local state = session()
    local key = prepared.revision
    local revision = state.pending[key]
    if not revision then return {status = "STALE", reason = "The walkway test capture is missing or expired."} end
    state.pending[key] = nil
    if revision.expires <= os.clock() then
        return {status = "STALE", reason = "The walkway test capture is missing or expired."}
    end
    local mode = revision.mode or (if revision.gates then "gate_scenarios" else "graded_walkway")
    if evidence.mode ~= mode or (evidence.status ~= "PASS" and evidence.status ~= "ISSUE"
        and evidence.status ~= "INCOMPLETE") then
        return {status = "INVALID", reason = "Expected a completed traversal report for the captured test mode."}
    end
    local model = revision.model
    if not prepared.path or locate(prepared.path) ~= model then
        local target = if mode == "wall_kit" then "wall kit" else "walkway"
        return {status = "STALE", reason = "The tested " .. target .. " was moved, renamed, or replaced."}
    end
    local reason = staleReason(model, revision, mode)
    if reason then return {status = "STALE", reason = reason} end
    revision.model, revision.expires = nil, nil
    state.sequence += 1
    local copy = table.clone(evidence)
    copy.testedAt = DateTime.now():ToIsoDate()
    local reports = state.models[model] or {}
    reports[mode] = {revision = revision, evidence = copy, sequence = state.sequence}
    state.models[model] = reports

    local historyRevision = {path = revision.path, modelRevision = revision.modelRevision}
    if revision.gateSnapshots then
        historyRevision.gateSnapshots = revision.gateSnapshots
        historyRevision.gates = {}
        for _, role in gateRoles do
            historyRevision.gates[role] = {fingerprint = revision.gates[role].fingerprint}
        end
    end
    return {status = "RECORDED", testedAt = copy.testedAt, historyEntry = {revision = historyRevision, evidence = copy}}
end

local function view(model, entry, source)
    if not entry then return nil end
    local reason = staleReason(model, entry.revision, entry.evidence.mode)
    local evidence = table.clone(entry.evidence)
    if reason then
        evidence = {status = "STALE", mode = evidence.mode, lastStatus = evidence.status,
            testedAt = evidence.testedAt, reason = reason}
    end
    evidence.source = source
    return evidence
end

local function latest(live, saved)
    if saved and (not live or saved.evidence.testedAt > live.evidence.testedAt) then return saved, "history" end
    return live, "session"
end

local function review(model, saved)
    if not inEditMode() then return {status = "NOT_RUN", reason = "Review traversal evidence in Studio Edit Mode."} end
    local state = _G.StudAsset3DTraversalEvidence
    local reports = state and state.models[model] or {}
    saved = saved or {}
    if wallKit.isWallKit(model) then
        local entry, source = latest(reports.wall_kit, saved.wall_kit)
        return view(model, entry, source) or {status = "NOT_RUN", mode = "wall_kit",
            reason = "Run an avatar traversal test for this wall kit."}, entry
    end
    local ordinaryEntry, ordinarySource = latest(reports.graded_walkway, saved.graded_walkway)
    local gateEntry, gateSource = latest(reports.gate_scenarios, saved.gate_scenarios)
    local ordinary = view(model, ordinaryEntry, ordinarySource)
    local gate = view(model, gateEntry, gateSource)
    if not gate then
        return ordinary or {status = "NOT_RUN", reason = "Run an avatar traversal test for this walkway."}, ordinaryEntry
    end
    local ordinaryIsNewer = ordinary and (if ordinarySource == "session" and gateSource == "session"
        then ordinaryEntry.sequence > gateEntry.sequence else ordinary.testedAt > gate.testedAt)
    if gate.status ~= "STALE" and ordinaryIsNewer and ordinary.status == "ISSUE" then
        ordinary.gateCheck = gate
        return ordinary, ordinaryEntry
    end
    gate.ordinaryCheck = ordinary
    return gate, gateEntry
end

local function reviewHistory(scanId, requests)
    local scan = _G.StudAsset3DFolderScan
    if not scan or scan.id ~= scanId or scan.expires <= os.clock() then return {} end
    local results = {}
    for _, request in requests do
        local model = scan.models[request.index]
        if model and locate(request.path) == model then
            local ok, evidence = pcall(review, model, request.entries)
            table.insert(results, {index = request.index, evidence = if ok then evidence else {status = "INCOMPLETE",
                reason = "Studio could not verify the saved traversal result for this asset."}})
        else
            table.insert(results, {index = request.index, evidence = {status = "STALE",
                reason = "The asset moved or was replaced during the release check."}})
        end
    end
    return results
end

return {capture = capture, record = record, review = review, workspacePath = workspacePath, reviewHistory = reviewHistory,
    snapshot = snapshot, staleReason = staleReason}
