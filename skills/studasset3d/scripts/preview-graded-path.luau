local History = game:GetService("ChangeHistoryService")
local RunService = game:GetService("RunService")
local PREVIEW_NAME = "__StudAsset3DGradedPathPreview"
local TOLERANCE = 0.015

local function horizontal(vector)
    return Vector3.new(vector.X, 0, vector.Z)
end

local function point(value)
    return typeof(value) == "Vector3" and math.abs(value.X) <= 100000
        and math.abs(value.Y) <= 100000 and math.abs(value.Z) <= 100000
end

local function number(value, default, maximum)
    if value == nil then return default end
    assert(type(value) == "number" and value > 0 and value <= maximum, "Invalid graded path setting")
    return value
end

local function makeDeck(parent, kind, a, b, width, thickness, color)
    local along = (b - a).Unit
    local across = along:Cross(Vector3.yAxis).Unit
    local up = across:Cross(along)
    local part = Instance.new("Part")
    part.Name = kind
    part.Anchored = true
    part.Size = Vector3.new((b - a).Magnitude, thickness, width)
    part.CFrame = CFrame.fromMatrix((a + b) / 2 - up * thickness / 2, along, up, across)
    part.Material = Enum.Material.Plastic
    part.Color = color
    for _, side in ipairs({"Top", "Bottom", "Front", "Back", "Left", "Right"}) do
        part[side .. "Surface"] = Enum.SurfaceType.Studs
    end
    part.Parent = parent
    return part
end

local function issueMark(anchor, issue)
    local mark = Instance.new("SphereHandleAdornment")
    mark.Name = issue.code .. " " .. issue.section
    mark.Adornee = anchor
    mark.CFrame = CFrame.new(issue.position)
    mark.Radius = 0.33
    mark.Transparency = 0.14
    mark.Color3 = Color3.fromRGB(251, 59, 61)
    mark.AlwaysOnTop = true
    mark.ZIndex = 5
    mark.Parent = anchor
end

local function previewGradedPath(spec, mode)
    assert(RunService:IsEdit(), "Use graded path placement in Edit Mode")
    assert(mode == nil or mode == "preview" or mode == "apply" or mode == "clearPreview", "Unknown path action")
    local old = workspace:FindFirstChild(PREVIEW_NAME)
    assert(not old or old:GetAttribute("StudAsset3DGradedPreview") == true, "The preview name is in use")
    if mode == "clearPreview" then
        if old then old:Destroy() end
        return
    end
    assert(type(spec) == "table" and type(spec.sections) == "table" and #spec.sections >= 1 and #spec.sections <= 32,
        "Supply 1 to 32 graded path sections")
    local support = spec.support
    assert(typeof(support) == "Instance" and support ~= workspace and support:IsDescendantOf(workspace), "Supply the support surface")
    local name = spec.name or "StudAsset3D Graded Walkway"
    assert(type(name) == "string" and name:match("%S") and name ~= PREVIEW_NAME, "Choose an output name")
    local width = number(spec.width, 6, 40)
    local thickness = number(spec.thickness, 0.4, 4)
    local maxSlope = number(spec.maxSlope, 25, 45)
    local maxStep = number(spec.maxStep, 0.6, 2)
    local minTread = number(spec.minTread, 1.2, 8)
    local maxSupportGap = number(spec.maxSupportGap, 0.55, 3)
    local color = spec.color or Color3.fromRGB(184, 178, 146)
    assert(typeof(color) == "Color3", "Supply a Color3")

    local ray = RaycastParams.new()
    ray.FilterType = Enum.RaycastFilterType.Include
    ray.FilterDescendantsInstances = {support}
    ray.RespectCanCollide = true
    ray.IgnoreWater = true
    local overlap = OverlapParams.new()
    overlap.FilterType = Enum.RaycastFilterType.Exclude
    overlap.FilterDescendantsInstances = old and {support, old} or {support}
    overlap.RespectCanCollide = true

    local kit = Instance.new("Model")
    local findings = {}
    local function report(code, section, position)
        table.insert(findings, {code = code, section = section, position = position,
            message = string.format("%s in section %d", code, section)})
    end
    local pieces, previous = {}, nil
    local ok, reason = pcall(function()
        for index, section in ipairs(spec.sections) do
            local a, b, kind = section.from, section.to, section.kind
            assert(point(a) and point(b) and (kind == "Flat" or kind == "Ramp" or kind == "Stairs"), "Invalid section " .. index)
            local length = horizontal(b - a).Magnitude
            assert(length >= 0.25 and length <= 96, "Section run must be between 0.25 and 96 studs")
            local heading = horizontal(b - a).Unit
            local rise = b.Y - a.Y
            if previous then
                local seam = (previous.edge + a) / 2
                if horizontal(previous.edge - a).Magnitude > TOLERANCE then report("seam_gap", index, seam) end
                if math.abs(previous.edge.Y - a.Y) > maxStep then report("seam_height", index, seam) end
                if previous.heading:Dot(heading) < 0.999 then report("seam_heading", index, seam) end
            end
            previous = {edge = b, heading = heading}
            if kind == "Ramp" and math.deg(math.atan2(math.abs(rise), length)) > maxSlope then report("ramp_steep", index, (a + b) / 2) end
            if kind == "Flat" and math.abs(rise) > TOLERANCE then report("flat_grade", index, (a + b) / 2) end

            local count = 1
            if kind == "Stairs" then
                count = section.steps or math.max(2, math.ceil(math.abs(rise) / maxStep) + 1)
                assert(type(count) == "number" and count % 1 == 0 and count >= 2 and count <= 32, "Use 2–32 treads")
                if length / count < minTread then report("tread_short", index, (a + b) / 2) end
                if math.abs(rise) / (count - 1) > maxStep then report("step_high", index, (a + b) / 2) end
            end
            for n = 1, count do
                local start, finish = a:Lerp(b, (n - 1) / count), a:Lerp(b, n / count)
                local depth = thickness
                if kind ~= "Ramp" then
                    local y = kind == "Flat" and a.Y or a.Y + rise * (n - 1) / (count - 1)
                    start, finish = Vector3.new(start.X, y, start.Z), Vector3.new(finish.X, y, finish.Z)
                    if kind == "Stairs" then depth = math.max(thickness, math.abs(rise) / (count - 1)) end
                end
                local part = makeDeck(kit, kind .. " " .. index .. (count > 1 and "." .. n or ""), start, finish, width, depth, color)
                part:SetAttribute("PathSection", index)
                table.insert(pieces, part)

                local unsupported, buried
                local samples = math.max(2, math.ceil(part.Size.X / 1.5))
                for x = 0, samples do
                    for _, z in ipairs({-0.48, 0, 0.48}) do
                        local underside = part.CFrame:PointToWorldSpace(Vector3.new((0.49 - 0.98 * x / samples) * part.Size.X,
                            -part.Size.Y / 2, z * width))
                        local ground = workspace:Raycast(underside + 3 * Vector3.yAxis, -8 * Vector3.yAxis, ray)
                        if not ground or underside.Y - ground.Position.Y > maxSupportGap then unsupported = unsupported or underside
                        elseif ground.Position.Y - underside.Y > part.Size.Y * part.CFrame.UpVector.Y + TOLERANCE then buried = buried or ground.Position end
                    end
                end
                if unsupported then report("unsupported", index, unsupported) end
                if buried then report("buried", index, buried) end
                local volume = part.Size - Vector3.one * 0.02
                if #workspace:GetPartBoundsInBox(part.CFrame, volume, overlap) > 0 then report("obstacle", index, part.Position) end
            end
        end
    end)
    if not ok then kit:Destroy(); error(reason, 2) end

    kit:SetAttribute("SectionCount", #spec.sections)
    kit:SetAttribute("PartCount", #pieces)
    kit:SetAttribute("IssueCount", #findings)
    if mode == "apply" and #findings == 0 then
        if workspace:FindFirstChild(name) then kit:Destroy(); error("The output name is in use", 2) end
        local started, recording = pcall(History.TryBeginRecording, History, "StudAsset3DGradedPath", "Place Graded Walkway")
        if not started or not recording then kit:Destroy(); error("Could not begin the graded walkway Undo recording", 2) end
        kit.Name = name
        local committed, failure = pcall(function()
            kit.Parent = workspace
            History:FinishRecording(recording, Enum.FinishRecordingOperation.Commit)
        end)
        if not committed then
            pcall(History.FinishRecording, History, recording, Enum.FinishRecordingOperation.Cancel)
            kit:Destroy()
            error(failure, 2)
        end
        if old then old:Destroy() end
        return kit, findings
    end

    kit.Name = PREVIEW_NAME
    kit.Archivable = false
    kit:SetAttribute("StudAsset3DGradedPreview", true)
    for _, part in ipairs(pieces) do
        part.Transparency = 0.45
        part.CanCollide, part.CanTouch, part.CanQuery = false, false, false
    end
    if #findings > 0 then
        local anchor = Instance.new("Part")
        anchor.Name = "Grade Issues"
        anchor.CFrame = CFrame.identity
        anchor.Transparency = 1
        anchor.Anchored = true
        anchor.CanCollide, anchor.CanTouch, anchor.CanQuery = false, false, false
        for _, issue in ipairs(findings) do issueMark(anchor, issue) end
        anchor.Parent = kit
    end
    kit.Parent = workspace
    if old then old:Destroy() end
    if mode == "apply" then return nil, findings, kit end
    return kit, findings
end

return previewGradedPath
