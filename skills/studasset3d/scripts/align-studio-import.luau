-- Preview and apply a world-Y correction to a previously paired rigid import.
local http = game:GetService("HttpService")
local selection = game:GetService("Selection")
local history = game:GetService("ChangeHistoryService")
local minimumAlignment = math.cos(math.rad(2))

local function blocked(reason)
    return {status = "BLOCKED", reason = reason}
end

local function studioDirection(axis)
    return Vector3.new(axis[1], axis[3], -axis[2])
end

local function selectedImport(importer)
    local selected = selection:Get()
    local root = if #selected == 1 then selected[1] else nil
    local pairs = _G.StudAsset3DImportPairs
    local pair = root and pairs and pairs[root]
    if not pair then
        return nil, blocked("Keep the same object selected and run the paired Blender import check first.")
    end

    local report, mesh = importer.measure(root, pair.options)
    if report.status ~= "MEASURED" or mesh ~= pair.mesh then
        return nil, blocked(report.reason or "The paired MeshPart changed. Run the paired check again.")
    end
    for _, connected in mesh:GetConnectedParts(true) do
        if connected ~= mesh then
            return nil, blocked("The imported mesh is joined to another part.")
        end
    end
    return {root = root, mesh = mesh, pair = pair, report = report}
end

local function preview(importer)
    _G.StudAsset3DImportRotationPreview = nil
    local target, problem = selectedImport(importer)
    if not target then return problem end
    local source = target.pair.options.source.objects[1]
    local measured = target.report.object
    if not source.frontWorld or not measured.frontWorld or not source.worldAxes or not source.worldAxes.Z then
        return blocked("Verify the Blender and Studio front axes in the paired check first.")
    end

    local expectedUp = studioDirection(source.worldAxes.Z)
    local currentUp = Vector3.new(table.unpack(measured.upWorld))
    local expected = studioDirection(source.frontWorld)
    local current = Vector3.new(table.unpack(measured.frontWorld))
    if expectedUp:Dot(Vector3.yAxis) < minimumAlignment or currentUp:Dot(expectedUp) < minimumAlignment
        or currentUp:Dot(Vector3.yAxis) < minimumAlignment then
        return blocked("Check the up direction first. This correction only rotates upright imports around world Y.")
    end

    local pivot = target.root:GetPivot()
    local position = pivot.Position
    local result = {
        target = measured.pivotTarget,
        currentFront = measured.frontWorld,
        expectedFront = {expected.X, expected.Y, expected.Z},
        pivotPosition = {position.X, position.Y, position.Z},
    }
    if current:Dot(expected) >= minimumAlignment then
        result.status = "ALIGNED"
        return result
    end

    local flatCurrent = Vector3.new(current.X, 0, current.Z).Unit
    local flatExpected = Vector3.new(expected.X, 0, expected.Z).Unit
    local yaw = math.atan2(flatCurrent:Cross(flatExpected).Y, flatCurrent:Dot(flatExpected))
    if math.abs(yaw + math.pi) < 1e-6 then yaw = math.pi end
    local rotation = CFrame.Angles(0, yaw, 0)
    if rotation:VectorToWorldSpace(current):Dot(expected) < minimumAlignment
        or rotation:VectorToWorldSpace(currentUp):Dot(expectedUp) < minimumAlignment then
        return blocked("A turn around world Y would leave the front or up direction outside tolerance.")
    end

    local id = http:GenerateGUID(false):lower()
    local yawDegrees = math.round(math.deg(yaw) * 100) / 100
    _G.StudAsset3DImportRotationPreview = {
        id = id, root = target.root, mesh = target.mesh, pair = target.pair,
        path = measured.path, rootPath = measured.pivotTarget,
        pivot = pivot, meshFrame = target.mesh.CFrame, meshSize = target.mesh.Size, meshId = target.mesh.MeshId,
        frontAxis = measured.frontAxis, upAxis = measured.upAxis, expected = expected, expectedUp = expectedUp,
        destination = CFrame.new(pivot.Position) * rotation * pivot.Rotation,
        yawDegrees = yawDegrees,
    }
    result.status = "PREVIEW"
    result.previewId = id
    result.yawDegrees = yawDegrees
    return result
end

local function apply(importer, approvedId)
    local pending = _G.StudAsset3DImportRotationPreview
    if not pending or pending.id ~= approvedId then
        return blocked("This rotation preview is no longer active. Preview the import again.")
    end
    _G.StudAsset3DImportRotationPreview = nil
    local target, problem = selectedImport(importer)
    if not target then return problem end
    local root, mesh, before = target.root, target.mesh, target.report.object
    if root ~= pending.root or mesh ~= pending.mesh or target.pair ~= pending.pair
        or before.path ~= pending.path or before.pivotTarget ~= pending.rootPath
        or root:GetPivot() ~= pending.pivot or mesh.CFrame ~= pending.meshFrame
        or mesh.Size ~= pending.meshSize or mesh.MeshId ~= pending.meshId
        or before.frontAxis ~= pending.frontAxis or before.upAxis ~= pending.upAxis then
        return blocked("The import, pairing, or pose changed. Preview the current import again.")
    end

    local started, recording = pcall(history.TryBeginRecording, history,
        "StudAsset3DAlignImport", "Align Imported Asset")
    local ownsRecording = started and recording ~= nil
    -- Studio MCP may already own the recording for the call.
    if not ownsRecording and not history:IsRecordingInProgress() then
        return blocked("Studio could not start an Undo action.")
    end

    local after
    local committed, reason = pcall(function()
        root:PivotTo(pending.destination)
        after = importer.measure(root, target.pair.options)
        assert(after.status == "MEASURED", after.reason)
        local measured = after.object
        assert(Vector3.new(table.unpack(measured.frontWorld)):Dot(pending.expected) >= minimumAlignment
            and Vector3.new(table.unpack(measured.upWorld)):Dot(pending.expectedUp) >= minimumAlignment,
            "The corrected direction could not be verified.")
        assert(mesh.Size == pending.meshSize and (root:GetPivot().Position - pending.pivot.Position).Magnitude <= 0.002
            and (Vector3.new(table.unpack(before.pivotLocal)) - Vector3.new(table.unpack(measured.pivotLocal))).Magnitude <= 0.002,
            "The mesh size or pivot changed.")
        if ownsRecording then history:FinishRecording(recording, Enum.FinishRecordingOperation.Commit) end
    end)
    if not committed then
        if ownsRecording then pcall(history.FinishRecording, history, recording, Enum.FinishRecordingOperation.Cancel) end
        if root:GetPivot() ~= pending.pivot then root:PivotTo(pending.pivot) end
        return blocked(tostring(reason))
    end

    return {
        status = "APPLIED", target = before.pivotTarget, yawDegrees = pending.yawDegrees,
        source = target.pair.options.source, measurement = after, studsPerUnit = target.pair.options.studsPerUnit,
    }
end

return function(importer, approvedId)
    if not game:GetService("RunService"):IsEdit() then return blocked("Run in Studio Edit Mode.") end
    if approvedId then return apply(importer, approvedId) end
    return preview(importer)
end
