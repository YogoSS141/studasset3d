-- Record observed wall-kit appearance independently of collision and traversal.
local http = game:GetService("HttpService")
local run = game:GetService("RunService")
local selection = game:GetService("Selection")

local reviews = _G.StudAsset3DWallVisualReviews
if not reviews then
    reviews = setmetatable({}, {__mode = "k"})
    _G.StudAsset3DWallVisualReviews = reviews
end

local views = {
    upper = {offset = Vector3.new(1, 0.8, 1), check = "Review top surfaces, exposed wall faces, colors, and seams."},
    opposite = {offset = Vector3.new(-1, 0.8, -1), check = "Review the opposite wall faces and stud rows across the seams."},
    underside = {offset = Vector3.new(0.55, -1, 0.65), check = "Review the underside wherever it is visible. Leave the review pending if the ground blocks this view."},
}

local function matchingPath(model)
    if not model or not model:IsA("Model") or not wallKit.isWallKit(model) then return nil end
    return traversalEvidence.workspacePath(model)
end

local function coordinates(values)
    for index, value in ipairs(values) do values[index] = math.round(value * 100000) end
    return values
end

local function capture(model)
    local path = matchingPath(model)
    if not path then return nil, "Use a single Slate wall kit at a unique Workspace path." end
    local modules, reason = wallKit.visualModules(model)
    if not modules then return nil, reason end
    local packageModule = loadAssetPackage()
    local rows = {"wall_visual_v1"}
    for _, module in ipairs(modules) do
        local mesh = module.mesh
        local appearance, problem = packageModule.visualRevision(mesh)
        if not appearance then return nil, module.model.Name .. ": " .. problem end
        table.insert(rows, {module.model.Name, module.kind, appearance, mesh.CastShadow, mesh.LocalTransparencyModifier,
            coordinates({mesh.Size.X, mesh.Size.Y, mesh.Size.Z}), coordinates({mesh.CFrame:GetComponents()}),
            coordinates({module.entry:GetComponents()}), coordinates({module.exit:GetComponents()})})
    end
    local hash = game:GetService("EncodingService"):ComputeStringHash(http:JSONEncode(rows), Enum.HashAlgorithm.Sha256)
    local digest = string.gsub(hash, ".", function(byte) return string.format("%02x", string.byte(byte)) end)
    return {path = path, modelRevision = digest}
end

local function read(model)
    local ok, revision, reason = pcall(capture, model)
    if not ok or not revision then
        return {unverified = true, reason = if ok then reason else "Studio could not verify the wall kit's appearance."}
    end
    local entry = reviews[model]
    if entry and http:JSONEncode(entry.revision.path) ~= http:JSONEncode(revision.path) then entry = nil end
    return {revision = revision, session = entry}
end

local function blocked(reason)
    return {status = "BLOCKED", reason = reason}
end

local function selectedModel()
    if not run:IsStudio() or not run:IsEdit() then return nil end
    local selected = selection:Get()
    if #selected == 1 then return selected[1] end
end

local function focus(viewName)
    _G.StudAsset3DWallVisualTarget = nil
    local model = selectedModel()
    local view = views[viewName]
    if not view then return blocked("Choose upper, opposite, or underside.") end
    local ok, revision, reason = pcall(capture, model)
    if not revision or not ok then
        return blocked(if ok then reason else "Studio could not verify the wall kit's appearance.")
    end
    local camera = workspace.CurrentCamera
    if not camera or camera.ViewportSize.X <= 0 or camera.ViewportSize.Y <= 0 then
        return blocked("Open the Studio viewport before focusing the wall kit.")
    end
    local center, size = model:GetBoundingBox()
    local halfVertical = math.rad(camera.FieldOfView) / 2
    local halfHorizontal = math.atan(math.tan(halfVertical) * camera.ViewportSize.X / camera.ViewportSize.Y)
    local distance = size.Magnitude * 0.55 / math.sin(math.min(halfVertical, halfHorizontal))
    camera.CFrame = CFrame.lookAt(center.Position + view.offset.Unit * distance, center.Position)
    camera.Focus = CFrame.new(center.Position)
    local id = http:GenerateGUID(false):lower()
    _G.StudAsset3DWallVisualTarget = {id = id, model = model, revision = revision, expires = os.clock() + 600}
    return {status = "REVIEW", model = model:GetFullName(), view = viewName, reviewId = id, manualCheck = view.check}
end

local function record(options)
    local model = selectedModel()
    local target = _G.StudAsset3DWallVisualTarget
    if not target or target.id ~= options.reviewId or target.model ~= model or target.expires <= os.clock() then
        return blocked("Focus the same Slate wall kit again in Edit Mode before recording its visual result.")
    end
    local verdict = options.verdict
    local defaults = {pass = "All required visual checks passed.", pending = "Complete the remaining visual checks."}
    if not defaults[verdict] and verdict ~= "fail" then return blocked("Choose pass, fail, or pending.") end
    local reason = string.match(options.reason or "", "^%s*(.-)%s*$")
    if (utf8.len(reason) or math.huge) > 200 then return blocked("Use a reason with at most 200 characters.") end
    if verdict == "fail" and reason == "" then return blocked("Describe the observed visual defect.") end

    local ok, revision = pcall(capture, model)
    if not ok or not revision or revision.modelRevision ~= target.revision.modelRevision
        or http:JSONEncode(revision.path) ~= http:JSONEncode(target.revision.path) then
        _G.StudAsset3DWallVisualTarget = nil
        return blocked("The wall kit changed after focusing. Inspect the current appearance before recording.")
    end
    local evidence = {mode = "wall_visual", status = string.upper(verdict),
        reason = if reason == "" then defaults[verdict] else reason, recordedAt = DateTime.now().UnixTimestampMillis}
    local entry = {revision = revision, evidence = evidence}
    reviews[model] = entry
    _G.StudAsset3DWallVisualTarget = nil
    return {status = "RECORDED", model = model:GetFullName(), wallVisualReview = evidence, historyEntry = entry}
end

return {focus = focus, record = record, read = read}
