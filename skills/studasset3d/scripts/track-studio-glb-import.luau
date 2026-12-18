-- Bind the file confirmed in Studio's Importer to one newly imported rigid model.
local run = game:GetService("RunService")
local selection = game:GetService("Selection")
local lifetime = 600
local registryName = "StudAsset3DGlbImportHistory"
local registryTag = "StudAsset3DGlbHistoryVersion"

local function registry()
    local storage = game:GetService("ServerStorage")
    local folder = storage:FindFirstChild(registryName)
    if not folder then return nil, storage end
    if not folder:IsA("Folder") or folder:GetAttribute(registryTag) ~= 1 then return nil, nil end
    return folder, storage
end

local function rigidMesh(model)
    if not model:IsA("Model") or not model:IsDescendantOf(workspace) then return nil end
    local mesh
    for _, item in ipairs(model:GetDescendants()) do
        if item:IsA("Bone") then return nil end
        if item:IsA("BasePart") then
            if mesh or not item:IsA("MeshPart") then return nil end
            mesh = item
        end
    end
    return mesh
end

local function contentRevision(portability)
    local rows, geometry = {}, false
    for _, entry in ipairs(portability.components) do
        if entry.class == "MeshPart" or entry.class == "SurfaceAppearance" then
            -- In-memory objects can be edited without changing a content reference.
            if entry.location == "PLACE_OR_IN_MEMORY" then return nil end
            local uri = entry.uri or ""
            if entry.component == "geometry" and uri ~= "" then geometry = true end
            table.insert(rows, entry.class .. "." .. entry.property .. "=" .. uri)
        end
    end
    table.sort(rows)
    if geometry then return game:GetService("HttpService"):JSONEncode(rows) end
    return nil
end

local function revisionDigest(revision)
    if not revision then return nil end
    local digest = game:GetService("EncodingService"):ComputeStringHash(revision, Enum.HashAlgorithm.Sha256)
    return (string.gsub(digest, ".", function(byte)
        return string.format("%02x", string.byte(byte))
    end))
end

local function blocked(reason)
    return {status = "BLOCKED", reason = reason}
end

local function begin(options)
    if not run:IsStudio() or not run:IsEdit() then return blocked("Use Studio Edit Mode.") end
    local existing = {}
    for _, item in ipairs(game:GetDescendants()) do
        if item:IsA("Model") or item:IsA("MeshPart") then existing[item] = true end
    end
    local pending = {
        id = options.importId, sha256 = options.sha256, fileKey = options.fileKey,
        existing = existing, expires = os.clock() + lifetime,
    }
    _G.StudAsset3DGlbImportPending = pending
    task.delay(lifetime, function()
        if _G.StudAsset3DGlbImportPending == pending then _G.StudAsset3DGlbImportPending = nil end
    end)
    return {status = "IMPORT_FILE_CAPTURED", importId = options.importId, expiresInSeconds = lifetime}
end

local function record(options)
    if not run:IsStudio() or not run:IsEdit() then return blocked("Use Studio Edit Mode.") end
    local pending = _G.StudAsset3DGlbImportPending
    if not pending or pending.id ~= options.importId or pending.expires <= os.clock() then
        return blocked("The import capture expired, was replaced, or was already recorded.")
    end
    if pending.sha256 ~= options.sha256 or pending.fileKey ~= options.fileKey then
        return blocked("Use the exact file captured before import. Its path or bytes changed.")
    end
    local selected = selection:Get()
    local model = selected[1]
    local mesh = #selected == 1 and rigidMesh(model)
    if not mesh or pending.existing[model] or pending.existing[mesh] then
        return blocked("Select the newly imported single-mesh Model in Workspace.")
    end
    local revision = contentRevision(loadAssetPackage().inspect(model, {allowHosted = true}).portability)
    if not revision then
        return blocked("Studio could not verify the imported mesh and texture references.")
    end
    local records = _G.StudAsset3DGlbImportSources
    if not records then
        records = setmetatable({}, {__mode = "k"})
        _G.StudAsset3DGlbImportSources = records
    end
    local entry = {mesh = mesh, sha256 = pending.sha256, revision = revision, recordedAt = os.time(),
        settings = options.settings}
    records[model] = entry
    _G.StudAsset3DGlbImportPending = nil
    local report = {status = "IMPORT_FILE_RECORDED", model = model:GetFullName(), recordedAt = entry.recordedAt,
        settings = entry.settings}
    if options.persist then
        local links = _G.StudAsset3DGlbPendingLinks or {}
        _G.StudAsset3DGlbPendingLinks = links
        local id = options.importId
        local link = {model = model, entry = entry}
        links[id] = link
        task.delay(60, function()
            if links[id] == link then links[id] = nil end
        end)
        report.historyEntry = {id = id, sha256 = entry.sha256, recordedAt = entry.recordedAt,
            revision = revisionDigest(revision), settings = entry.settings}
    end
    return report
end

local function link(options)
    if not run:IsStudio() or not run:IsEdit() then return blocked("Use Studio Edit Mode.") end
    local links = _G.StudAsset3DGlbPendingLinks
    local target = links and links[options.importId]
    if not target then return blocked("The import history link expired.") end
    local model, entry = target.model, target.entry
    local records = _G.StudAsset3DGlbImportSources
    if not records or records[model] ~= entry or rigidMesh(model) ~= entry.mesh
        or contentRevision(loadAssetPackage().inspect(model, {allowHosted = true}).portability) ~= entry.revision then
        return blocked("The imported model changed before its persistent reference was saved.")
    end
    local folder, storage = registry()
    if not storage then return blocked("The import history folder name is already in use.") end
    if folder and folder:FindFirstChild(options.importId) then
        return blocked("This import history ID is already in use.")
    end

    local reference = Instance.new("ObjectValue")
    reference.Name = options.importId
    reference.Value = model
    local meshReference = Instance.new("ObjectValue")
    meshReference.Name = "Mesh"
    meshReference.Value = entry.mesh
    meshReference.Parent = reference
    if folder then
        reference.Parent = folder
    else
        folder = Instance.new("Folder")
        folder.Name = registryName
        folder:SetAttribute(registryTag, 1)
        reference.Parent = folder
        folder.Parent = storage
    end

    links[options.importId] = nil
    return {status = "LINKED"}
end

local references
local function modelReference(model)
    if not references then
        references = {}
        local folder = registry()
        local seen = {}
        if folder then
            for _, value in ipairs(folder:GetChildren()) do
                if value:IsA("ObjectValue") and value.Value then
                    local target = value.Value
                    -- Multiple links to a model or repeated IDs are ambiguous.
                    if references[target] ~= nil or seen[value.Name] then
                        references[target] = false
                        if seen[value.Name] then references[seen[value.Name]] = false end
                    else
                        references[target] = value
                    end
                    seen[value.Name] = target
                end
            end
        end
    end
    return references[model]
end

local function read(model, portability)
    local records = _G.StudAsset3DGlbImportSources
    local entry = records and records[model]
    local reference = modelReference(model)
    if not entry and not reference then return {status = "NO_RECORD"} end

    local mesh = rigidMesh(model)
    local revision = contentRevision(portability)
    local session
    if entry then
        session = {status = "STALE", recordedAt = entry.recordedAt, storage = "session"}
        if mesh == entry.mesh and revision == entry.revision then
            session.status, session.sha256 = "RECORDED", entry.sha256
            session.settings = entry.settings
        end
    end
    if not reference then return session end

    local meshReference = reference:FindFirstChild("Mesh")
    local meshMatches = mesh ~= nil and meshReference ~= nil and meshReference:IsA("ObjectValue")
        and meshReference.Value == mesh
    return {status = "LOOKUP", historyId = reference.Name, meshMatches = meshMatches,
        revision = revisionDigest(revision), session = session}
end

local function previewRestore()
    if not run:IsStudio() or not run:IsEdit() then return blocked("Use Studio Edit Mode.") end
    local selected = selection:Get()
    local model = selected[1]
    local mesh = #selected == 1 and rigidMesh(model)
    if not mesh then return blocked("Select one single-mesh Model under Workspace.") end

    local portability = loadAssetPackage().inspect(model, {allowHosted = true}).portability
    portability.glbImport = read(model, portability)
    local pivotOffset = mesh.CFrame:PointToObjectSpace(model:GetPivot().Position)
    return {
        status = "MEASURED", model = model:GetFullName(), portability = portability,
        meshSize = {mesh.Size.X, mesh.Size.Y, mesh.Size.Z},
        pivotOffsetFromMeshCenter = {pivotOffset.X, pivotOffset.Y, pivotOffset.Z},
    }
end

return {begin = begin, record = record, link = link, read = read, previewRestore = previewRestore}
