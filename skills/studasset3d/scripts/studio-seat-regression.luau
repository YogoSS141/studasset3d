-- Owns the temporary Edit Mode objects and the Undo entry for the placement regression.
local selection = game:GetService("Selection")
local history = game:GetService("ChangeHistoryService")
local run = game:GetService("RunService")
local lifetime = 120
local fitTolerance = 0.002

local function outcome(status, reason)
    return {status = status, reason = reason}
end

local function cleanup(state)
    local folder = state.folder
    local preview = _G.StudAsset3DSeatImportPreview
    if preview and preview.target and preview.target.model:IsDescendantOf(folder) then
        _G.StudAsset3DSeatImportPreview = nil
    end
    local refresh = _G.StudAsset3DSeatReleaseRefresh
    if refresh and refresh.source.folder == folder then _G.StudAsset3DSeatReleaseRefresh = nil end
    local scan = _G.StudAsset3DFolderScan
    if scan and scan.folder == folder then _G.StudAsset3DFolderScan = state.previousScan end
    local marker = _G.StudAsset3DSeatImportViewport
    if marker then
        local outline = marker:FindFirstChild("Support Outline") or marker:FindFirstChild("Blocking Obstacle")
        if marker == state.blockerMarker or (outline and outline.Adornee and outline.Adornee:IsDescendantOf(folder)) then
            _G.StudAsset3DSeatImportViewport = nil
            marker:Destroy()
        end
    end
    if state.camera and workspace.CurrentCamera == state.camera and state.camera.CFrame == state.qaCameraFrame then
        state.camera.CFrame, state.camera.Focus = state.cameraFrame, state.cameraFocus
    end
    local selected = selection:Get()
    if #selected == 1 and (selected[1] == folder or selected[1]:IsDescendantOf(folder)) then
        local previous = if state.source:IsDescendantOf(workspace) then {state.source} else {}
        selection:Set(previous)
    end
    folder:Destroy()
    _G.StudAsset3DSeatRegression = nil
    return {status = "CLEANED", sourceUnchanged = state.source:IsDescendantOf(workspace)
        and state.source:GetPivot() == state.sourcePivot and state.sourceMesh.CFrame == state.sourceFrame}
end

local function sourceMesh(model)
    if not model or not model:IsA("Model") or not model:IsDescendantOf(workspace) then return nil end
    local mesh
    for _, item in model:GetDescendants() do
        if item:IsA("BasePart") then
            if mesh or not item:IsA("MeshPart") or not item.Anchored or item.Transparency >= 1
                or item.HasSkinnedMesh or (item.CFrame.UpVector - Vector3.yAxis).Magnitude > 0.00001 then
                return nil
            end
            mesh = item
        elseif item:IsA("Bone") or item:IsA("BaseWrap") or item:IsA("WrapDeformer") then
            return nil
        end
    end
    return mesh
end

local function makeFixture(state, label, center, gap)
    local model = Instance.new("Model")
    model.Name = label
    model:SetAttribute("StudAsset3DKind", state.source:GetAttribute("StudAsset3DKind") or "inanimate")
    model.Parent = state.folder
    local mesh = assert(state.sourceMesh:Clone(), "The selected mesh could not be copied for the test.")
    for _, child in mesh:GetChildren() do
        if not child:IsA("SurfaceAppearance") then
            child:Destroy()
        else
            child:ClearAllChildren()
        end
    end
    mesh.CollisionGroup = "Default"
    mesh.CFrame = state.sourceFrame.Rotation + center
    mesh.Parent = model
    if state.source.PrimaryPart == state.sourceMesh then
        model.PrimaryPart = mesh
    else
        model.WorldPivot = state.sourcePivot + (center - state.sourceFrame.Position)
    end
    local support = Instance.new("Part")
    support.Name = label .. " support"
    support.Anchored = true
    support.Size = Vector3.new(mesh.Size.X + 1, 1, mesh.Size.Z + 1)
    support.CFrame = mesh.CFrame - Vector3.yAxis * (mesh.Size.Y / 2 + gap + 0.5)
    support.Parent = state.folder
    return {model = model, mesh = mesh, support = support, raised = model:GetPivot()}
end

local function setup(id)
    local preview = _G.StudAsset3DSeatImportPreview
    if _G.StudAsset3DSeatRegression or _G.StudAsset3DSeatImportViewport
        or (preview and (preview.applying or not preview.expires or preview.expires > os.clock())) then
        return outcome("BLOCKED", "Finish the active placement preview or test first.")
    end
    local selected = selection:Get()
    local source = if #selected == 1 then selected[1] else nil
    local mesh = sourceMesh(source)
    if not mesh then return outcome("INVALID", "Select an upright, anchored, rigid imported mesh Model for the test.") end

    local folder = Instance.new("Folder")
    folder.Name = "StudAsset3D Placement QA " .. id
    local state = {
        id = id, folder = folder, source = source, sourceMesh = mesh, sourceFrame = mesh.CFrame,
        sourcePivot = source:GetPivot(), previousScan = _G.StudAsset3DFolderScan, recording = "StudSeatQA-" .. id:sub(1, 18),
    }
    _G.StudAsset3DSeatRegression = state
    folder.Parent = workspace
    task.delay(lifetime, function()
        if _G.StudAsset3DSeatRegression == state then cleanup(state) end
    end)
    local ok, reason = pcall(function()
        local span = math.max(mesh.Size.X, mesh.Size.Y, mesh.Size.Z)
        local center = mesh.Position + Vector3.yAxis * (span + 64)
        state.first = makeFixture(state, "A placement test", center, 0.25)
        state.other = makeFixture(state, "B gap control", center + Vector3.xAxis * (span * 2 + 8), 0.5)
        selection:Set({folder})
        local camera = workspace.CurrentCamera
        if camera then
            state.camera, state.cameraFrame, state.cameraFocus = camera, camera.CFrame, camera.Focus
            state.qaCameraFrame = CFrame.lookAt(center + Vector3.new(1.3, 0.8, 1.5) * math.max(span, 3), center)
            camera.CFrame, camera.Focus = state.qaCameraFrame, CFrame.new(center)
        end
    end)
    if not ok then
        cleanup(state)
        return outcome("BLOCKED", tostring(reason))
    end
    return {status = "READY", folder = folder:GetFullName(), first = state.first.model:GetFullName(),
        other = state.other.model:GetFullName(), support = state.first.support:GetFullName()}
end

local function ownsPreview(state, id)
    local preview = _G.StudAsset3DSeatImportPreview
    local selected = selection:Get()
    return preview and preview.id == id and preview.target and preview.target.model == state.first.model
        and #selected == 1 and selected[1] == state.first.model and preview
end

local function obstruct(state, previewId)
    local preview = ownsPreview(state, previewId)
    if not preview or state.blocker then return outcome("INVALID", "The test placement preview changed.") end
    local mesh = state.first.mesh
    local half = mesh.Size / 2
    local low, high = math.huge, -math.huge
    for _, point in preview.target.points do
        local x = mesh.CFrame:PointToObjectSpace(point).X
        low, high = math.min(low, x), math.max(high, x)
    end
    -- Clip a side of the swept bounds without interrupting the rays that identify the support.
    local leftMargin, rightMargin = low + half.X, half.X - high
    local direction = if leftMargin > rightMargin then -1 else 1
    local inset = math.min(0.05, math.max(leftMargin, rightMargin) / 2)
    if inset < fitTolerance then return outcome("BLOCKED", "The mesh is too narrow for the test obstruction.") end

    local part = Instance.new("Part")
    part.Name, part.Anchored = "QA drop-path obstacle", true
    part.Size = Vector3.new(0.2, 0.1, math.min(mesh.Size.Z, 0.4))
    part.CFrame = mesh.CFrame * CFrame.new(direction * (half.X + part.Size.X / 2 - inset), -half.Y - 0.125, 0)
    part.Parent = state.folder
    state.blocker = part
    return {status = "READY", blocker = part:GetFullName()}
end

local function clearObstruction(state)
    local scan = _G.StudAsset3DFolderScan
    local marker = _G.StudAsset3DSeatImportViewport
    local outline = marker and marker:FindFirstChild("Blocking Obstacle")
    state.blockerMarker = if outline and outline.Adornee == state.blocker then marker else nil
    if state.blocker then state.blocker:Destroy() end
    state.blocker = nil
    return {status = "MEASURED", unmoved = state.first.model:GetPivot() == state.first.raised,
        scanId = scan and scan.id}
end

local function undoTestPlacement(state)
    local canUndo, label = history:GetCanUndo()
    local selected = selection:Get()
    if not canUndo or label ~= state.recording then
        return outcome("BLOCKED", "The isolated test placement is no longer the top Undo entry (" .. tostring(label) .. ").")
    end
    if #selected ~= 1 or selected[1] ~= state.first.model
        or math.abs(state.first.model:GetPivot().Y - state.first.raised.Y + 0.25) > fitTolerance
        or state.other.model:GetPivot() ~= state.other.raised then
        return outcome("BLOCKED", "The test selection or model pose changed before Undo.")
    end
    local ok, reason = pcall(history.Undo, history)
    if not ok then return outcome("ERROR", tostring(reason)) end
    task.wait()
    local first, other = state.first.model:GetPivot(), state.other.model:GetPivot()
    local firstDelta = (first.Position - state.first.raised.Position).Magnitude
    local otherDelta = (other.Position - state.other.raised.Position).Magnitude
    local firstRestored = firstDelta <= fitTolerance and (first.LookVector - state.first.raised.LookVector).Magnitude <= 0.00001
        and (first.UpVector - state.first.raised.UpVector).Magnitude <= 0.00001
    return {status = "UNDONE", firstRestored = firstRestored, otherUnchanged = other == state.other.raised,
        firstDelta = firstDelta, otherDelta = otherDelta}
end

local function applyLater(state, previewId, openSeat, readRelease)
    if not ownsPreview(state, previewId) or state.apply then return outcome("INVALID", "The test preview changed.") end
    task.delay(0.25, function()
        if _G.StudAsset3DSeatRegression ~= state then return end
        if not ownsPreview(state, previewId) then
            state.apply = outcome("INVALID", "The test preview changed before applying.")
            return
        end
        local ok, report = pcall(openSeat, previewId, nil, state.recording)
        if not ok or report.status ~= "APPLIED" then
            state.apply = if ok then report else outcome("ERROR", tostring(report))
            return
        end
        local release
        if report.releaseRefreshId == previewId then
            local scanned, result = pcall(readRelease)
            release = if scanned then result else outcome("ERROR", tostring(result))
        end
        task.wait()
        if _G.StudAsset3DSeatRegression ~= state then return end
        local undo = undoTestPlacement(state)
        state.apply = {status = "MEASURED", placement = report, release = release, undo = undo}
    end)
    return {status = "SCHEDULED"}
end

return function(action, options, openSeat, readRelease)
    if not run:IsStudio() or not run:IsEdit() then return outcome("INVALID", "Run the test in Studio Edit Mode.") end
    if action == "setup" then return setup(options.id) end
    local state = _G.StudAsset3DSeatRegression
    if not state or state.id ~= options.id then
        if action == "cleanup" then return {status = "CLEANED"} end
        return outcome("INVALID", "The temporary placement test is no longer active.")
    end
    if action == "obstruct" then return obstruct(state, options.previewId) end
    if action == "clearObstruction" then return clearObstruction(state) end
    if action == "apply" then return applyLater(state, options.previewId, openSeat, readRelease) end
    if action == "pollApply" then return state.apply or {status = "WAITING"} end
    if action == "cleanup" then return cleanup(state) end
    return outcome("INVALID", "Unknown placement test action.")
end

