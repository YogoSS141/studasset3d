-- Keep a verified wall restore linked to the measured Model, outside the asset package.
local http = game:GetService("HttpService")
local run = game:GetService("RunService")
local storage = game:GetService("ServerStorage")
local packageModule = loadAssetPackage()
local glbImport = loadGlbImport()
local registryName = "StudAsset3DWallRestoreResults"
local versionAttribute = "StudAsset3DWallRestoreResultVersion"
local maxBytes = 256 * 1024

local function outcome(status, reason)
    return {status = status, reason = reason}
end

local function registry()
    local folder
    for _, item in storage:GetChildren() do
        if item.Name == registryName then
            if folder or not item:IsA("Folder") or item:GetAttribute(versionAttribute) ~= 1 then
                return nil, "The wall restore results folder is inconsistent or its name is already in use."
            end
            folder = item
        end
    end
    return folder
end

local function modelRecord(folder, model)
    local record
    if folder then
        for _, item in folder:GetChildren() do
            if item:IsA("ObjectValue") and item.Value == model then
                if record then return nil, "This Model has multiple wall restore results." end
                record = item
            end
        end
    end
    return record
end

local function measure(model)
    local snapshot, root, meshes = wallKit.restoreSnapshot(model)
    if not root then return snapshot end
    local content = {}
    for name, mesh in meshes do
        content[name] = packageModule.visualRevision(mesh) or false
    end
    local portability = packageModule.inspect(root, {allowHosted = true}).portability
    snapshot.glbImport = glbImport.read(root, portability)
    return snapshot, root, meshes, content
end

local function signature(snapshot, content)
    local names, rows = {}, {}
    for name in snapshot.modules do table.insert(names, name) end
    table.sort(names)
    for _, name in names do
        local module = snapshot.modules[name]
        table.insert(rows, {name, module.center or false, module.size or false, module.front or false,
            module.up or false, module.reason or false, content[name] or false})
    end
    local seams = {}
    for _, seam in snapshot.wallCheck.seams or {} do
        table.insert(seams, {seam.left, seam.right, seam.status})
    end
    local raw = snapshot.glbImport
    local session = raw.session or raw
    return http:JSONEncode({snapshot.model, rows, snapshot.wallCheck.status, seams,
        {raw.status, raw.historyId or false, raw.meshMatches or false, raw.revision or false,
            session.status, session.sha256 or false, session.recordedAt or false}})
end

local function capture(options)
    if not run:IsStudio() or not run:IsEdit() then return outcome("BLOCKED", "Use Studio Edit Mode.") end
    local snapshot, model, meshes, content = measure()
    local id = options and options.id
    if not model or not id then return snapshot end
    local pending = {id = id, model = model, meshes = meshes, signature = signature(snapshot, content),
        expires = os.clock() + 60}
    _G.StudAsset3DWallRestoreCapture = pending
    task.delay(60, function()
        if _G.StudAsset3DWallRestoreCapture == pending then _G.StudAsset3DWallRestoreCapture = nil end
    end)
    return snapshot
end

local function record(options)
    if not run:IsStudio() or not run:IsEdit() then return outcome("BLOCKED", "Use Studio Edit Mode.") end
    local pending = _G.StudAsset3DWallRestoreCapture
    if not pending or pending.id ~= options.id or pending.expires <= os.clock() then
        return outcome("BLOCKED", "The wall restore capture expired or was replaced.")
    end
    _G.StudAsset3DWallRestoreCapture = nil
    local snapshot, model, meshes, content = measure()
    if model ~= pending.model or signature(snapshot, content) ~= pending.signature then
        return outcome("BLOCKED", "The selection, layout, or content changed before the result could be recorded.")
    end
    for name, mesh in meshes do
        if pending.meshes[name] ~= mesh or not content[name] then
            return outcome("BLOCKED", "Studio could not verify the recorded mesh for " .. name .. ".")
        end
    end
    local folder, reason = registry()
    if reason then return outcome("BLOCKED", reason) end
    local previous, duplicate = modelRecord(folder, model)
    if duplicate then return outcome("BLOCKED", duplicate) end
    local data = http:JSONEncode({version = 1, source = options.source, content = content,
        sha256 = options.sha256, sourceKind = options.sourceKind, recordedAt = os.time()})
    if #data > maxBytes then return outcome("BLOCKED", "The wall restore result is too large to record.") end

    local result = Instance.new("ObjectValue")
    result.Name = options.id
    result.Value = model
    local measurements = Instance.new("StringValue")
    measurements.Name = "Measurements"
    measurements.Value = data
    measurements.Parent = result
    local references = Instance.new("Folder")
    references.Name = "Meshes"
    references.Parent = result
    for name, mesh in meshes do
        local reference = Instance.new("ObjectValue")
        reference.Name = name
        reference.Value = mesh
        reference.Parent = references
    end
    if not folder then
        folder = Instance.new("Folder")
        folder.Name = registryName
        folder:SetAttribute(versionAttribute, 1)
        folder.Parent = storage
    end
    result.Parent = folder
    if previous then previous:Destroy() end
    return {status = "RECORDED", model = snapshot.model, storage = "place"}
end

local function read(model)
    local folder = registry()
    local result, reason = modelRecord(folder, model)
    if reason then return outcome("UNVERIFIED", reason) end
    if not result then return nil end
    local measurements = result:FindFirstChild("Measurements")
    local references = result:FindFirstChild("Meshes")
    if not measurements or not measurements:IsA("StringValue") or #measurements.Value > maxBytes
        or not references or not references:IsA("Folder") then
        return outcome("UNVERIFIED", "The saved wall restore result is incomplete.")
    end
    local ok, data = pcall(http.JSONDecode, http, measurements.Value)
    if not ok or type(data) ~= "table" or data.version ~= 1 or type(data.content) ~= "table"
        or type(data.source) ~= "table" or type(data.source.modules) ~= "table" then
        return outcome("UNVERIFIED", "The saved wall restore result could not be read.")
    end
    local measured, snapshot, root, meshes, content = pcall(measure, model)
    if not measured or not root then
        return outcome("UNVERIFIED", "Studio could not remeasure the restored wall kit.")
    end
    local changes = {}
    for name in data.source.modules do
        local expected = data.content[name]
        if type(expected) ~= "string" or #expected ~= 64 or not string.match(expected, "^[0-9a-f]+$") then
            return outcome("UNVERIFIED", "The saved wall module content fingerprint could not be read.")
        end
        local reference = references:FindFirstChild(name)
        if meshes[name] and (not reference or not reference:IsA("ObjectValue") or reference.Value ~= meshes[name]) then
            table.insert(changes, {module = name, code = "MESH_REPLACED"})
        elseif meshes[name] and content[name] ~= expected then
            table.insert(changes, {module = name, code = if content[name] then "CONTENT_CHANGED" else "CONTENT_UNVERIFIED"})
        end
    end
    table.sort(changes, function(a, b) return a.module < b.module end)
    return {status = "MEASURED", original = data.source, current = snapshot, sha256 = data.sha256,
        sourceKind = data.sourceKind, recordedAt = data.recordedAt, contentChanges = changes}
end

return {capture = capture, record = record, read = read}
