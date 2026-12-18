-- Preview or apply one vertical placement using the actual sampled mesh underside.
local selection = game:GetService("Selection")
local history = game:GetService("ChangeHistoryService")
local runService = game:GetService("RunService")
local tolerance = 0.002
local previewLifetime = 600

local function blocked(reason, details)
    local report = details or {}
    report.status, report.reason = "BLOCKED", reason
    return report
end

local function meshFor(model)
    if not model or not model:IsA("Model") or not model:IsDescendantOf(workspace) then
        return nil
    end
    local mesh
    for _, item in model:GetDescendants() do
        if item:IsA("BasePart") then
            if mesh or not item:IsA("MeshPart") or not item.Anchored or item.Transparency >= 1
                or (item.CFrame.UpVector - Vector3.yAxis).Magnitude > 0.00001 then
                return nil
            end
            mesh = item
        elseif item:IsA("Constraint") or item:IsA("JointInstance") or item:IsA("WeldConstraint")
            or (item:IsA("Attachment") and #item:GetConstraints() > 0) then
            return nil
        end
    end
    if not mesh then return nil end
    for _, connected in mesh:GetConnectedParts(true) do
        if connected ~= mesh then return nil end
    end
    return model, mesh
end

local function selectedMesh()
    local selected = selection:Get()
    return meshFor(if #selected == 1 then selected[1] else nil)
end

local function sameSeatRevision(before, after)
    if not after then return false end
    for key, value in before do
        if after[key] ~= value then return false end
    end
    return true
end

local function staleFinding()
    return blocked("The scanned asset or support changed. Check the folder again before previewing.")
end

local function pivotPosition(pivot)
    return {pivot.X, pivot.Y, pivot.Z}
end

local function supportCoversBounds(mesh, support, gap)
    local frame, half = mesh.CFrame, mesh.Size / 2
    for _, x in {-half.X, half.X} do
        for _, z in {-half.Z, half.Z} do
            local corner = frame:PointToWorldSpace(Vector3.new(x, -half.Y, z)) - Vector3.yAxis * gap
            local point = support.CFrame:PointToObjectSpace(corner)
            if math.abs(point.X) > support.Size.X / 2 + tolerance
                or math.abs(point.Z) > support.Size.Z / 2 + tolerance then
                return false
            end
        end
    end

    return true
end

local function clearance(model, mesh, support, gap)
    local frame, size = mesh.CFrame, mesh.Size
    local overlap = OverlapParams.new()
    overlap.FilterType = Enum.RaycastFilterType.Exclude
    overlap.FilterDescendantsInstances = {model, support}
    overlap.RespectCanCollide = true
    overlap.CollisionGroup = mesh.CollisionGroup
    overlap.MaxParts = 1
    -- The upright mesh's bounds swept downwards also catch parts intersecting its starting position.
    local displacement = -Vector3.yAxis * gap
    local parts = workspace:GetPartBoundsInBox(frame + displacement / 2, size - displacement, overlap)
    local obstacle = parts[1]
    if not obstacle then
        -- Include terrain in the sweep.
        local cast = RaycastParams.new()
        cast.FilterType = overlap.FilterType
        cast.FilterDescendantsInstances = {model, support}
        cast.RespectCanCollide = true
        cast.CollisionGroup = mesh.CollisionGroup
        cast.IgnoreWater = true
        local hit = workspace:Blockcast(frame, size, displacement, cast)
        obstacle = hit and hit.Instance
    end
    if obstacle then
        return false, blocked("A collidable obstacle intersects the vertical move.", {
            target = model:GetFullName(), support = support:GetFullName(), blocker = obstacle:GetFullName(),
        }), obstacle
    end
    return true
end

local function measure(inspect, finding)
    local function targetMesh()
        if finding then return meshFor(finding.model) end
        return selectedMesh()
    end

    local model, mesh = targetMesh()
    if not model then
        if finding then return nil, staleFinding() end
        return nil, blocked("Select a Workspace Model containing one upright, anchored, unjointed MeshPart.")
    end
    local pivot, frame, size, content = model:GetPivot(), mesh.CFrame, mesh.Size, mesh.MeshContent
    local structure, proof = inspect(model, true)
    local currentModel, currentMesh = targetMesh()
    if not runService:IsEdit() or currentModel ~= model or currentMesh ~= mesh or model:GetPivot() ~= pivot
        or mesh.CFrame ~= frame or mesh.Size ~= size or mesh.MeshContent ~= content then
        if finding then return nil, staleFinding() end
        return nil, blocked("The selection or mesh changed during the check. Preview it again.")
    end
    if finding and (not finding.isCurrent() or not sameSeatRevision(finding.revision, proof and proof.revision)) then
        return nil, staleFinding()
    end
    local reading = structure.support[1]
    if not reading or not proof then
        local reason = if reading and reading.reason == "partial_mesh_footprint_support"
            then "The support does not cover the full mesh base."
            else "A flat mesh underside and one level, anchored support could not be verified."
        return nil, blocked(reason, {contact = reading})
    end
    local support = proof.support
    local result = {target = model:GetFullName(), base = mesh:GetFullName(), support = support:GetFullName(),
        minGap = reading.minGap, maxGap = reading.maxGap, pivotBefore = pivotPosition(pivot),
        samples = reading.samples, samplePattern = reading.samplePattern or "bounding_face"}
    if reading.reason == "contact_at_sampled_points" then
        result.status = "ALREADY_SEATED"
        return nil, result
    end
    local gap = reading.minGap
    if reading.maxGap - gap > tolerance or gap > 12 or not proof.contactAfter(-Vector3.yAxis * gap, tolerance) then
        return nil, blocked("The proposed move cannot seat the full mesh base on the support.", result)
    end
    if reading.samplePattern ~= "mesh_footprint" and not supportCoversBounds(mesh, support, gap) then
        return nil, blocked("The support does not cover the mesh footprint.", result)
    end
    local checked, clear, problem, obstacle = pcall(clearance, model, mesh, support, gap)
    if not checked then return nil, blocked("Studio could not verify clearance for this move.", result) end
    if not clear then return nil, problem, obstacle end
    result.moveDown = gap
    local destination = pivot - Vector3.yAxis * gap
    result.pivotAfter = pivotPosition(destination)
    return {
        model = model, mesh = mesh, pivot = pivot, frame = frame, size = size, content = content,
        meshSize = mesh.MeshSize, points = proof.points,
        group = mesh.CollisionGroup, support = support, supportFrame = support.CFrame, supportSize = support.Size,
        supportGroup = support.CollisionGroup, contactAfter = proof.contactAfter,
    }, result
end

local function closeFrame(actual, expected)
    return (actual.Position - expected.Position).Magnitude <= tolerance
        and (actual.UpVector - expected.UpVector).Magnitude <= 0.00001
        and (actual.LookVector - expected.LookVector).Magnitude <= 0.00001
end

local function showBlocker(viewport, result, obstacle)
    if not obstacle then return end
    result.viewport = viewport.show(nil, nil, obstacle, function()
        return runService:IsEdit() and obstacle:IsDescendantOf(workspace)
    end, previewLifetime)
end

local function apply(inspect, approvedId, viewport, testRecording)
    local pending = _G.StudAsset3DSeatImportPreview
    if not pending or pending.id ~= approvedId or not pending.target or pending.applying or pending.expires <= os.clock() then
        return blocked("This placement preview is no longer active. Preview the import again.")
    end
    pending.applying = true
    viewport.clear()
    local measured, target, result, obstacle = pcall(measure, inspect)
    _G.StudAsset3DSeatImportPreview = nil
    if not measured then return blocked("Studio could not recheck the approved placement.") end
    if not target then
        if result.status == "ALREADY_SEATED" then
            return blocked("The placement changed since preview. The mesh already meets the support.", result)
        end
        showBlocker(viewport, result, obstacle)
        return result
    end
    local previous, approved = pending.target, pending.report
    for _, key in {"model", "mesh", "pivot", "frame", "size", "meshSize", "content", "group",
        "support", "supportFrame", "supportSize", "supportGroup"} do
        if target[key] ~= previous[key] then
            return blocked("The asset or support changed since preview. Preview the current placement again.", result)
        end
    end
    if result.target ~= approved.target or result.base ~= approved.base or result.support ~= approved.support
        or result.samplePattern ~= approved.samplePattern or result.samples ~= approved.samples
        or math.abs(result.moveDown - approved.moveDown) > tolerance then
        return blocked("The asset or support changed since preview. Preview the current placement again.", result)
    end

    local recordingName = testRecording or "StudAsset3DSeatImport"
    local recordingLabel = testRecording or "Lower Imported Asset onto Support"
    local started, recording = pcall(history.TryBeginRecording, history, recordingName, recordingLabel)
    local ownsRecording = started and recording ~= nil
    -- Studio MCP may already own the recording for this call.
    if not ownsRecording and (testRecording or not history:IsRecordingInProgress()) then
        return blocked("Studio could not start an Undo action.", result)
    end

    local displacement = -Vector3.yAxis * approved.moveDown
    local destination = target.pivot + displacement
    local ok, reason = pcall(function()
        target.model:PivotTo(destination)
        assert(closeFrame(target.model:GetPivot(), destination)
            and closeFrame(target.mesh.CFrame, target.frame + displacement)
            and target.mesh.Size == target.size, "The mesh or model pose did not match the approved move.")
        local actualDisplacement = target.mesh.Position - target.frame.Position
        result.minGapAfter, result.maxGapAfter = target.contactAfter(actualDisplacement, tolerance)
        assert(result.minGapAfter, "The mesh did not reach the approved support.")
        if ownsRecording then history:FinishRecording(recording, Enum.FinishRecordingOperation.Commit) end
    end)
    if not ok then
        if ownsRecording then pcall(history.FinishRecording, history, recording, Enum.FinishRecordingOperation.Cancel) end
        if target.model:GetPivot() ~= target.pivot then target.model:PivotTo(target.pivot) end
        return blocked(tostring(reason), result)
    end

    result.status = "APPLIED"
    result.moveDown = approved.moveDown
    result.pivotAfter = pivotPosition(target.model:GetPivot())
    if pending.releaseSource then
        -- Bind the next read-only scan to the exact folder from the approved placement preview.
        local refresh = {id = approvedId, source = pending.releaseSource, expires = os.clock() + 60}
        _G.StudAsset3DSeatReleaseRefresh = refresh
        result.releaseRefreshId = refresh.id
        task.delay(60, function()
            if _G.StudAsset3DSeatReleaseRefresh == refresh then _G.StudAsset3DSeatReleaseRefresh = nil end
        end)
    end
    return result
end

local function sameSelection(previous)
    local current = selection:Get()
    if #current ~= #previous then return false end
    for index, item in previous do
        if current[index] ~= item then return false end
    end
    return true
end

return function(inspect, approvedId, viewport, finding, testRecording)
    if not runService:IsStudio() or not runService:IsEdit() then return blocked("Run in Studio Edit Mode.") end
    if approvedId then return apply(inspect, approvedId, viewport, testRecording) end
    local current = _G.StudAsset3DSeatImportPreview
    if current and current.applying then return blocked("Studio is applying the current placement preview.") end
    viewport.clear()
    local pending = {id = game:GetService("HttpService"):GenerateGUID(false):lower()}
    _G.StudAsset3DSeatImportPreview = pending
    local previousSelection = if finding then selection:Get() else nil
    local target, report, obstacle = measure(inspect, finding)
    if _G.StudAsset3DSeatImportPreview ~= pending then
        return blocked("A newer placement preview replaced this check.")
    end
    if not target then
        _G.StudAsset3DSeatImportPreview = nil
        showBlocker(viewport, report, obstacle)
        return report
    end
    if finding then
        if not sameSelection(previousSelection) then
            _G.StudAsset3DSeatImportPreview = nil
            return blocked("The Studio selection changed during the check. Open the finding again.")
        end
        selection:Set({target.model})
    end

    local function isCurrent()
        local model, mesh = selectedMesh()
        local support = target.support
        return _G.StudAsset3DSeatImportPreview == pending and runService:IsEdit()
            and model == target.model and mesh == target.mesh and model:GetPivot() == target.pivot
            and mesh.CFrame == target.frame and mesh.Size == target.size and mesh.MeshSize == target.meshSize
            and mesh.MeshContent == target.content and mesh.CollisionGroup == target.group
            and support:IsDescendantOf(workspace) and support:GetFullName() == report.support
            and support.CFrame == target.supportFrame and support.Size == target.supportSize
            and support.CollisionGroup == target.supportGroup and support.Anchored and support.CanCollide
            and support.Shape == Enum.PartType.Block and (not finding or finding.isCurrent())
    end

    report.viewport = viewport.show(target, report.moveDown, nil, isCurrent, previewLifetime)
    if not isCurrent() then
        if _G.StudAsset3DSeatImportPreview == pending then
            _G.StudAsset3DSeatImportPreview = nil
            if finding and sameSelection({target.model}) then selection:Set(previousSelection) end
        end
        if finding then return staleFinding() end
        return blocked("The placement changed while drawing the preview. Preview it again.")
    end
    report.status, report.previewId = "PREVIEW", pending.id
    pending.target, pending.report, pending.expires = target, report, os.clock() + previewLifetime
    pending.releaseSource = finding and finding.releaseSource
    return report
end
