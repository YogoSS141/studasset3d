-- Read one rigid imported mesh and its appearance without editing the place.
local function invalid(reason)
    return {status = "INVALID", reason = reason}
end

local axes = {
    ["+X"] = Vector3.xAxis, ["-X"] = -Vector3.xAxis,
    ["+Y"] = Vector3.yAxis, ["-Y"] = -Vector3.yAxis,
    ["+Z"] = Vector3.zAxis, ["-Z"] = -Vector3.zAxis,
}
local function xyz(vector)
    return { vector.X, vector.Y, vector.Z }
end

local function hasContent(instance, modernProperty, legacyProperty)
    local modernOk, present = pcall(function()
        return instance[modernProperty].SourceType ~= Enum.ContentSourceType.None
    end)
    if modernOk then
        return present
    end
    local legacyOk, uri = pcall(function()
        return instance[legacyProperty]
    end)
    if legacyOk and type(uri) == "string" then
        return uri ~= ""
    end
    return nil
end

local function readMaterial(mesh)
    local material = {maps = {}, source = "MeshPart", unknownChannels = {}}
    local mapOwner = mesh:FindFirstChildOfClass("SurfaceAppearance")
    if mapOwner then
        material.source = "SurfaceAppearance"
    elseif mesh.MaterialVariant ~= "" then
        material.source = "MaterialVariant"
        mapOwner = game:GetService("MaterialService"):GetMaterialVariant(mesh.Material, mesh.MaterialVariant)
    end
    for _, channel in {
        {"color", "ColorMap"}, {"normal", "NormalMap"},
        {"roughness", "RoughnessMap"}, {"metalness", "MetalnessMap"},
    } do
        local present = false
        if mapOwner then
            present = hasContent(mapOwner, channel[2] .. "Content", channel[2])
        elseif material.source == "MaterialVariant" then
            present = nil
        elseif channel[1] == "color" then
            present = hasContent(mesh, "TextureContent", "TextureID")
        end
        if present then
            table.insert(material.maps, channel[1])
        elseif present == nil then
            table.insert(material.unknownChannels, channel[1])
        end
    end
    return material
end

local function measure(root, options)
    if not game:GetService("RunService"):IsEdit() then
        return invalid("Stop the playtest and select the import in Edit Mode.")
    end
    if not root or not root:IsDescendantOf(workspace) or not (root:IsA("Model") or root:IsA("MeshPart")) then
        return invalid("Select one MeshPart or its single-mesh Model in Workspace.")
    end

    local mesh = if root:IsA("MeshPart") then root else nil
    for _, child in root:GetDescendants() do
        if child:IsA("Bone") then
            return invalid("This comparison supports rigid meshes. Use the rig import check for skinned meshes.")
        elseif child:IsA("BasePart") then
            if mesh or not child:IsA("MeshPart") then
                return invalid("Select one imported MeshPart or a Model containing only that mesh.")
            end
            mesh = child
        end
    end
    if not mesh or hasContent(mesh, "MeshContent", "MeshId") ~= true then
        return invalid("Select a MeshPart with imported mesh geometry.")
    end

    local front = options.front
    if front == nil then front = mesh:GetAttribute("StudAsset3DFrontAxis") end
    local up = options.up or "+Y"
    if front ~= nil and (type(front) ~= "string" or not axes[front]) then
        return invalid("The imported mesh's front axis must be +X, -X, +Y, -Y, +Z, or -Z.")
    end
    if not axes[up] or (front and math.abs(axes[front]:Dot(axes[up])) > 0) then
        return invalid("The Studio up axis must be perpendicular to the front axis.")
    end

    local frame = mesh.CFrame
    return {
        status = "MEASURED",
        object = {
            name = mesh.Name, path = mesh:GetFullName(), pivotTarget = root:GetFullName(),
            size = xyz(mesh.Size), pivotLocal = xyz(frame:PointToObjectSpace(root:GetPivot().Position)),
            frontAxis = front, upAxis = up,
            frontWorld = front and xyz(frame:VectorToWorldSpace(axes[front])) or nil,
            upWorld = xyz(frame:VectorToWorldSpace(axes[up])), material = readMaterial(mesh),
        },
    }, mesh
end

local function inspectSelected(options)
    local selection = game:GetService("Selection"):Get()
    local root = if #selection == 1 then selection[1] else nil
    local report, mesh = measure(root, options)
    if report.status == "MEASURED" and options.source then
        local pairs = _G.StudAsset3DImportPairs
        if not pairs then
            pairs = setmetatable({}, {__mode = "k"})
            _G.StudAsset3DImportPairs = pairs
        end
        for instance in pairs do
            if not instance:IsDescendantOf(workspace) then pairs[instance] = nil end
        end
        pairs[root] = {mesh = mesh, options = options, capturedAt = os.time()}
    end
    return report
end

local function measureRestorePair(options)
    if not game:GetService("RunService"):IsEdit() then
        return invalid("Stop the playtest and select the source and restored Models in Edit Mode.")
    end

    local selected = game:GetService("Selection"):Get()
    local first, second = selected[1], selected[2]
    if #selected ~= 2 or first == second or not first:IsA("Model") or not second:IsA("Model")
        or not first:IsDescendantOf(workspace) or not second:IsDescendantOf(workspace) then
        return invalid("Select the original and restored single-mesh Models together in Workspace.")
    end

    local firstPath, secondPath = first:GetFullName(), second:GetFullName()
    if firstPath == secondPath then
        return invalid("Give the original and restored Models distinct Explorer paths before checking them.")
    end

    local source, restored
    if firstPath == options.sourceModel then
        source, restored = first, second
    elseif secondPath == options.sourceModel then
        source, restored = second, first
    else
        local report = invalid("Select the original Model at the exact source path from the restore preview.")
        report.role = "source"
        return report
    end

    local sourceReport, sourceMesh = measure(source, {front = options.sourceFront})
    if sourceReport.status ~= "MEASURED" then
        sourceReport.role = "source"
        return sourceReport
    end
    local restoredReport, restoredMesh = measure(restored, {front = options.restoredFront})
    if restoredReport.status ~= "MEASURED" then
        restoredReport.role = "restored"
        return restoredReport
    end
    return {status = "MEASURED", source = sourceReport.object, restored = restoredReport.object},
        source, restored, sourceMesh, restoredMesh
end

local function pairedMeasurement(model)
    local pairs = _G.StudAsset3DImportPairs
    if not pairs then return nil end
    local root = model
    local pair = pairs[root]
    if not pair then
        root = model:FindFirstChildWhichIsA("MeshPart", true)
        pair = root and pairs[root]
        if not pair then return nil end
        local _, onlyMesh = measure(model, pair.options)
        if onlyMesh ~= root then return nil end
    end
    local report, mesh = measure(root, pair.options)
    if report.status == "MEASURED" and mesh ~= pair.mesh then
        return {reason = "The paired MeshPart was replaced. Compare the Blender import again."}
    end
    return {
        source = pair.options.source, target = report, studsPerUnit = pair.options.studsPerUnit,
        capturedAt = pair.capturedAt, pivotScope = if root == model then "Model" else "MeshPart",
    }, pair
end

return {
    inspectSelected = inspectSelected, pairedMeasurement = pairedMeasurement, measure = measure,
    measureRestorePair = measureRestorePair,
}
