-- Frame the selected rigid import using its observed axes from the paired check.
local views = {
    front = {offset = Vector3.new(0, 0, 1), check = "Check the artwork faces the intended way up on the front."},
    upper = {offset = Vector3.new(0.65, 0.65, 1), check = "Check the front, first side, and top for visible textures and studs."},
    opposite = {offset = Vector3.new(-0.65, 0.65, -1), check = "Check the back and opposite side for visible textures and studs."},
    underside = {offset = Vector3.new(0.45, -1, 0.55), check = "Check the underside for visible textures and studs."},
}

local function invalid(reason)
    return {status = "INVALID", reason = reason}
end

return function(importer, reviews, viewName)
    if not game:GetService("RunService"):IsEdit() then
        return invalid("Stop the playtest and inspect the import in Edit Mode.")
    end
    local view = views[viewName]
    if not view then return invalid("Choose front, upper, opposite, or underside.") end
    local selected = game:GetService("Selection"):Get()
    local root = selected[1]
    if #selected ~= 1 or not (root:IsA("Model") or root:IsA("MeshPart")) then
        return invalid("Select one imported MeshPart or its single-mesh Model.")
    end
    local pair, pairing = importer.pairedMeasurement(root)
    if not pair or not pair.target or pair.target.status ~= "MEASURED" then
        return invalid("Run the paired Blender import check on this selection first.")
    end
    local measured = pair.target.object
    if not measured.frontWorld then
        return invalid("Verify and declare the actual local front in the paired check first.")
    end

    local camera = workspace.CurrentCamera
    if not camera or camera.ViewportSize.X <= 0 or camera.ViewportSize.Y <= 0 then
        return invalid("Open the Studio 3D viewport before focusing the camera.")
    end
    local mesh = if root:IsA("MeshPart") then root else root:FindFirstChildWhichIsA("MeshPart", true)
    local front = Vector3.new(table.unpack(measured.frontWorld)).Unit
    local up = Vector3.new(table.unpack(measured.upWorld)).Unit
    local right = front:Cross(up).Unit
    local offset = right * view.offset.X + up * view.offset.Y + front * view.offset.Z
    local halfVertical = math.rad(camera.FieldOfView) / 2
    local halfHorizontal = math.atan(math.tan(halfVertical) * camera.ViewportSize.X / camera.ViewportSize.Y)
    local radius = mesh.Size.Magnitude / 2
    local distance = radius * 1.12 / math.sin(math.min(halfVertical, halfHorizontal))
    local center = mesh.Position
    camera.CFrame = CFrame.lookAt(center + offset.Unit * distance, center, up)
    camera.Focus = CFrame.new(center)

    local report = {
        status = "REVIEW", view = viewName, target = root:GetFullName(),
        manualCheck = view.check, source = pair.source, measurement = pair.target, studsPerUnit = pair.studsPerUnit,
    }
    reviews.start(root, pairing, report)
    return report
end
