-- Paste in the Edit Mode Command Bar or require from an Asset QA plugin.
local commandBarConfig = {
    kind = nil, -- "inanimate", "plant", or "animal"
    animalFaces = {}, -- [BasePart] = "Top" (or another upward local face)
    grids = {}, -- [BasePart] = { Bottom = Vector3.new(pitch, width, height) }
    studFaces = {}, -- [child BasePart] = "Bottom"
    showMarkers = true,
    printResults = true,
}

local prefix = "STUDASSET3D_STUDS "
local positionTolerance = 0.02
local sizeTolerance = 0.02
local angleCosine = math.cos(math.rad(2))
local markerLimit = 200
local slotLimit = 10000
local markerName = "StudAsset3DStudCheckerMarkers"
local markerColors = {
    MISSING_FACE = Color3.fromRGB(238, 72, 72),
    MISSING_STUD = Color3.fromRGB(238, 72, 72),
    MISALIGNED_STUD = Color3.fromRGB(255, 169, 56),
    WRONG_SPACING = Color3.fromRGB(255, 169, 56),
    WRONG_SIZE = Color3.fromRGB(202, 99, 255),
    DUPLICATE_STUD = Color3.fromRGB(255, 169, 56),
}

-- Local axes of each rectangular face. Grid indices increase along U and V.
local faces = {
    {name = "Top", normal = Vector3.yAxis, u = Vector3.xAxis, v = Vector3.zAxis},
    {name = "Bottom", normal = -Vector3.yAxis, u = Vector3.xAxis, v = Vector3.zAxis},
    {name = "Front", normal = -Vector3.zAxis, u = Vector3.xAxis, v = Vector3.yAxis},
    {name = "Back", normal = Vector3.zAxis, u = Vector3.xAxis, v = Vector3.yAxis},
    {name = "Left", normal = -Vector3.xAxis, u = Vector3.zAxis, v = Vector3.yAxis},
    {name = "Right", normal = Vector3.xAxis, u = Vector3.zAxis, v = Vector3.yAxis},
}
local facesByName = {}
for _, face in faces do
    facesByName[face.name] = face
end

local runService = game:GetService("RunService")

local function isBlock(part)
    return part.ClassName == "Part" and part.Shape == Enum.PartType.Block
        and part:FindFirstChildWhichIsA("DataModelMesh") == nil
end

local function clearMarkers()
    local coreGui = game:GetService("CoreGui")
    local previous = coreGui:FindFirstChild(markerName)
    if previous then
        assert(previous:GetAttribute("StudAsset3DChecker") == true, "a CoreGui object already uses the marker name")
        previous:Destroy()
    end
    return coreGui
end

local function inspect(model, config)
    config = config or {}
    local report = {status = "INVALID", issues = 0, reviews = 0, faces = 0, markers = 0, findings = {}, grids = {}}
    local pendingMarkers = {}
    local function output(message)
        if config.printResults then print(message) end
    end
    local function log(status, code, part, face, detail, localPosition, markerSize, subject)
        local path = part:GetFullName()
        local faceName = face and face.name or nil
        if not localPosition and face and part:IsA("BasePart") then
            localPosition = face.normal * (math.abs(face.normal:Dot(part.Size)) / 2)
        end
        local worldPosition = if localPosition then part.CFrame:PointToWorldSpace(localPosition)
            elseif part:IsA("BasePart") then part.Position else part:GetPivot().Position
        local coordinates = if worldPosition then string.format(" worldXYZ=(%.4f,%.4f,%.4f)",
            worldPosition.X, worldPosition.Y, worldPosition.Z) else ""
        output(string.format('%s%s status=%s path=%q face=%s %s%s',
            prefix, code, status, path, faceName or "-", detail, coordinates))
        if status == "ISSUE" then
            report.issues += 1
        elseif status == "REVIEW" then
            report.reviews += 1
        end
        table.insert(report.findings, {
            status = status, code = code, path = path, face = faceName, detail = detail, worldPosition = worldPosition,
            host = part, subject = subject or part,
            worldNormal = face and part.CFrame:VectorToWorldSpace(face.normal),
        })
        if localPosition and markerSize and markerColors[code] then
            table.insert(pendingMarkers, {part = part, position = localPosition, size = markerSize, code = code})
        end
    end

    local function finish(status, reason)
        report.status = status
        report.reason = reason
        if reason then output(prefix .. "INPUT " .. reason) end
        output(string.format("%sRESULT status=%s faces=%d issues=%d reviews=%d markers=%d",
            prefix, status, report.faces, report.issues, report.reviews, report.markers))
        return report
    end

    if not (runService:IsStudio() and runService:IsEdit()) then
        return finish("INVALID", "Run in Studio Edit Mode.")
    end

    if typeof(model) ~= "Instance" or not model:IsA("Model") or not model:IsDescendantOf(workspace) then
        return finish("INVALID", "Select exactly one Model under Workspace.")
    end

    local kind = config.kind or model:GetAttribute("StudAsset3DKind")
    if kind ~= "inanimate" and kind ~= "plant" and kind ~= "animal" then
        if config.showMarkers then pcall(clearMarkers) end
        return finish("INVALID", 'Declare StudAsset3DKind as "inanimate", "plant", or "animal".')
    end
    output(string.format('%sMODEL path=%q kind=%s', prefix, model:GetFullName(), kind))

    local parts, authored = {}, {}
    local animalFaces, declaredGrids, studFaces = config.animalFaces or {}, config.grids or {}, config.studFaces or {}
    for _, part in model:GetDescendants() do
        if part:IsA("BasePart") then
            local declaredFace = studFaces[part] or part:GetAttribute("StudAsset3DStudFace")
            if declaredFace ~= nil then
                local face = typeof(declaredFace) == "string" and facesByName[declaredFace]
                local host = part.Parent
                if not (face and host:IsA("BasePart") and studFaces[host] == nil
                    and host:GetAttribute("StudAsset3DStudFace") == nil) then
                    log("REVIEW", "INVALID_STUD_DECLARATION", part, nil, "expected a named face and a direct BasePart host")
                else
                    authored[host] = authored[host] or {}
                    local hostStuds = authored[host]
                    hostStuds[face.name] = hostStuds[face.name] or {}
                    table.insert(hostStuds[face.name], part)
                end
            elseif part.Transparency < 1 then
                table.insert(parts, part)
            end
        end
    end

    -- A face is internal only when one opaque block covers the entire outward plane.
    local function fullyCovered(part, face, center, spanU, spanV)
        for _, other in parts do
            if other ~= part and other.Transparency == 0 and isBlock(other) then
                local half = other.Size / 2
                local covers = true
                for _, side in {Vector2.new(-1, -1), Vector2.new(-1, 1), Vector2.new(1, -1), Vector2.new(1, 1)} do
                    local sample = center + face.normal * 0.001 + side.X * face.u * (spanU / 2)
                        + side.Y * face.v * (spanV / 2)
                    local point = other.CFrame:PointToObjectSpace(part.CFrame:PointToWorldSpace(sample))
                    if math.abs(point.X) > half.X + 0.0001 or math.abs(point.Y) > half.Y + 0.0001
                        or math.abs(point.Z) > half.Z + 0.0001 then
                        covers = false
                        break
                    end
                end
                if covers then
                    return true
                end
            end
        end
        return false
    end

    local function inspectGrid(part, face, center, spanU, spanV, grid, studs, visualReview)
        if typeof(grid) ~= "Vector3" or not (grid.X > 0 and grid.Y > 0 and grid.Z > 0
            and grid.X < math.huge and grid.Y <= grid.X and grid.Z < math.huge) then
            log("REVIEW", "INVALID_GRID", part, face, "expected positive pitch, width up to pitch, and height in a Vector3")
            return
        end
        local pitch, width, height = grid.X, grid.Y, grid.Z
        local columns = math.floor((spanU - width + 0.0001) / pitch) + 1
        local rows = math.floor((spanV - width + 0.0001) / pitch) + 1
        if width > math.min(spanU, spanV) + 0.0001 or columns * rows > slotLimit then
            log("REVIEW", "INVALID_GRID", part, face, "face does not fit a full slot or grid exceeds 10000 slots")
            return
        end
        local firstU, firstV = -pitch * (columns - 1) / 2, -pitch * (rows - 1) / 2
        local markerSize = (face.u + face.v) * width + Vector3.new(
            math.abs(face.normal.X), math.abs(face.normal.Y), math.abs(face.normal.Z)) * math.max(height, 0.035)
        local function slotCenter(column, row)
            return center + face.normal * (height / 2) + face.u * (firstU + (column - 1) * pitch)
                + face.v * (firstV + (row - 1) * pitch)
        end

        local occupants = {}
        local gridResult = {
            host = part, face = face, size = Vector3.new(width, height, width), slots = {}, hasIssues = false,
            blockReason = visualReview,
        }
        table.insert(report.grids, gridResult)
        for _, stud in studs do
            local position = part.CFrame:PointToObjectSpace(stud.Position)
            local relative = part.CFrame:ToObjectSpace(stud.CFrame)
            local u, v = position:Dot(face.u), position:Dot(face.v)
            local column = math.clamp(math.round((u - firstU) / pitch) + 1, 1, columns)
            local row = math.clamp(math.round((v - firstV) / pitch) + 1, 1, rows)
            local expected = slotCenter(column, row)
            local delta = position - expected
            local label = string.format("column=%d row=%d stud=%q", column, row, stud:GetFullName())
            if stud.Transparency >= 1 then
                gridResult.blockReason = "An invisible authored stud requires review."
                log("REVIEW", "INVISIBLE_STUD", part, face, label, position, nil, stud)
                continue
            end
            if not isBlock(stud) then
                gridResult.blockReason = "An authored mesh or non-block stud requires visual review."
                log("REVIEW", "STUD_SHAPE_UNVERIFIED", part, face, label .. " measured extents only", position, nil, stud)
            end
            local wrongSize = math.abs(stud.Size.X - width) > sizeTolerance
                or math.abs(stud.Size.Z - width) > sizeTolerance or math.abs(stud.Size.Y - height) > sizeTolerance
            if wrongSize then
                gridResult.hasIssues = true
                log("ISSUE", "WRONG_SIZE", part, face,
                    string.format("%s actualXYZ=(%.4f,%.4f,%.4f) expectedXYZ=(%.4f,%.4f,%.4f)", label,
                        stud.Size.X, stud.Size.Y, stud.Size.Z, width, height, width), position, markerSize, stud)
            end
            local up = math.abs(relative.UpVector:Dot(face.normal))
            local right = math.max(math.abs(relative.RightVector:Dot(face.u)), math.abs(relative.RightVector:Dot(face.v)))
            local aligned = up >= angleCosine and right >= angleCosine
            local moved = delta.Magnitude > positionTolerance
            if moved or not aligned then
                gridResult.hasIssues = true
                log("ISSUE", "MISALIGNED_STUD", part, face, label .. string.format(" offset=%.4f axesAligned=%s",
                    delta.Magnitude, tostring(aligned)), position, markerSize, stud)
            end
            if math.abs(delta:Dot(face.u)) <= pitch / 2 and math.abs(delta:Dot(face.v)) <= pitch / 2
                and math.abs(delta:Dot(face.normal)) <= math.max(pitch / 2, height) then
                local slot = (row - 1) * columns + column
                if up < 0.999999 or right < 0.999999
                    or pitch / 2 - math.abs(delta:Dot(face.u)) < 0.0001
                    or pitch / 2 - math.abs(delta:Dot(face.v)) < 0.0001 then
                    gridResult.blockReason = "An authored stud has a custom rotation or an ambiguous slot."
                end
                if occupants[slot] then
                    gridResult.hasIssues = true
                    gridResult.blockReason = "Multiple authored studs occupy the same slot."
                    log("ISSUE", "DUPLICATE_STUD", part, face, label, position, markerSize, stud)
                end
                if not occupants[slot] or delta.Magnitude < occupants[slot].offset then
                    occupants[slot] = {
                        part = stud, position = position, offset = delta.Magnitude, moved = moved, wrongSize = wrongSize,
                    }
                end
            else
                gridResult.blockReason = "An authored stud is outside the unambiguous range of its nearest slot."
            end
        end

        local function checkSpacing(column, row, position, neighbor, axis)
            if not neighbor then
                return
            end
            local measured = (neighbor.position - position):Dot(axis)
            if math.abs(measured - pitch) > positionTolerance then
                gridResult.hasIssues = true
                local current = occupants[(row - 1) * columns + column]
                current.moved = current.offset > 0.0001
                neighbor.moved = neighbor.offset > 0.0001
                local detail = string.format("column=%d row=%d axis=%s actual=%.4f expected=%.4f",
                    column, row, if axis == face.u then "U" else "V", measured, pitch)
                log("ISSUE", "WRONG_SPACING", part, face, detail, (position + neighbor.position) / 2, markerSize)
            end
        end

        local missing = 0
        for row = 1, rows do
            for column = 1, columns do
                local slot = (row - 1) * columns + column
                local stud = occupants[slot]
                if not stud then
                    missing += 1
                    gridResult.hasIssues = true
                    log("ISSUE", "MISSING_STUD", part, face, string.format("column=%d row=%d", column, row),
                        slotCenter(column, row), markerSize)
                else
                    if column < columns then
                        checkSpacing(column, row, stud.position, occupants[slot + 1], face.u)
                    end
                    if row < rows then
                        checkSpacing(column, row, stud.position, occupants[slot + columns], face.v)
                    end
                end
                table.insert(gridResult.slots, {
                    column = column, row = row, center = slotCenter(column, row), occupant = stud,
                })
            end
        end
        output(string.format('%sGRID path=%q face=%s columns=%d rows=%d pitch=%.4f missing=%d',
            prefix, part:GetFullName(), face.name, columns, rows, pitch, missing))
    end

    local function inspectFace(part, face)
        local spanU, spanV = face.u:Dot(part.Size), face.v:Dot(part.Size)
        local center = face.normal * (math.abs(face.normal:Dot(part.Size)) / 2)
        local rectangular = isBlock(part)
        if rectangular and fullyCovered(part, face, center, spanU, spanV) then
            if kind == "animal" then
                log("REVIEW", "UPPER_FACE_COVERED", part, face, "one opaque block covers the declared face")
            end
            return
        end
        report.faces += 1
        if not rectangular then
            log("REVIEW", "GEOMETRY_UNVERIFIED", part, face, "visible surface and mesh texture require viewport review")
            return
        end

        local surface = part[face.name .. "Surface"]
        local grids = declaredGrids[part]
        local grid = (grids and grids[face.name]) or part:GetAttribute("StudAsset3DGrid" .. face.name)
        local studs = authored[part] and authored[part][face.name] or {}
        local textured = false
        for _, child in part:GetChildren() do
            if (child:IsA("Decal") and child.Transparency < 1 and child.Face.Name == face.name)
                or child:IsA("SurfaceAppearance") then
                textured = true
                break
            end
        end
        if surface == Enum.SurfaceType.Studs then
            log("REVIEW", "NATIVE_STUDS", part, face, "coverage configured; engine controls visible size, pitch, and shape")
        end
        if grid ~= nil then
            local visualReview = (surface == Enum.SurfaceType.Studs or textured)
                and "A native or textured face with an authored grid requires visual review."
            inspectGrid(part, face, center, spanU, spanV, grid, studs, visualReview or nil)
            return
        end
        if surface == Enum.SurfaceType.Studs then
            return
        end
        if #studs > 0 then
            log("REVIEW", "GRID_UNDECLARED", part, face, "declare an expected grid to measure the authored studs")
            return
        end
        if textured then
            log("REVIEW", "TEXTURE_UNVERIFIED", part, face, "visible texture pattern requires viewport review")
            return
        end
        local size = face.u * (spanU * 0.9) + face.v * (spanV * 0.9) + face.normal * 0.035
        log("ISSUE", "MISSING_FACE", part, face, "no native studs or declared authored grid",
            center + face.normal * 0.02, Vector3.new(math.abs(size.X), math.abs(size.Y), math.abs(size.Z)))
    end

    for _, part in parts do
        local upperFace = animalFaces[part] or part:GetAttribute("StudAsset3DUpperFace")
        if kind == "animal" and upperFace ~= nil then
            local face = typeof(upperFace) == "string" and facesByName[upperFace]
            if not face or part.CFrame:VectorToWorldSpace(face.normal).Y < 0.7 then
                log("REVIEW", "INVALID_UPPER_FACE", part, face, "declare a broad exposed face pointing upward in world space")
            else
                inspectFace(part, face)
            end
        elseif kind ~= "animal" then
            for _, face in faces do
                inspectFace(part, face)
            end
        end
    end
    if report.faces == 0 then
        log("REVIEW", "NO_CHECKABLE_FACES", model, nil, "verify the visible parts and any required face declarations")
    end

    if config.showMarkers ~= nil then
        local markerFolder
        local markersAvailable, markerError = pcall(function()
            local coreGui = clearMarkers()
            if not config.showMarkers or #pendingMarkers == 0 then
                return
            end
            markerFolder = Instance.new("Folder")
            markerFolder.Name = markerName
            markerFolder.Archivable = false
            markerFolder:SetAttribute("StudAsset3DChecker", true)
            for index = 1, math.min(markerLimit, #pendingMarkers) do
                local marker = pendingMarkers[index]
                local box = Instance.new("BoxHandleAdornment")
                box.Name = marker.code
                box.Archivable = false
                box.Adornee = marker.part
                box.CFrame = CFrame.new(marker.position)
                box.Size = marker.size
                box.Color3 = markerColors[marker.code]
                box.Transparency = 0.5
                box.AlwaysOnTop = true
                box.ZIndex = 1
                box.Parent = markerFolder
            end
            markerFolder.Parent = coreGui
            report.markers = #markerFolder:GetChildren()
        end)
        if not markersAvailable then
            if markerFolder then
                markerFolder:Destroy()
            end
            log("REVIEW", "MARKERS_UNAVAILABLE", model, nil, tostring(markerError))
        elseif config.showMarkers and #pendingMarkers > markerLimit then
            output(string.format("%sMARKERS shown=%d total=%d. See Output for remaining findings.",
                prefix, report.markers, #pendingMarkers))
        end
    end

    local status = if report.issues > 0 then "ISSUE" elseif report.reviews > 0 then "REVIEW" else "PASS"
    return finish(status)
end

local repairLimit = 200
local copiedProperties = {
    "Color", "Material", "MaterialVariant", "Transparency", "Reflectance", "CastShadow",
    "Anchored", "CanCollide", "CanQuery", "CanTouch", "CollisionGroup", "Massless",
    "CustomPhysicalProperties", "RootPriority", "Locked",
}
for _, face in faces do
    table.insert(copiedProperties, face.name .. "Surface")
end

local function smoothSurface(surface)
    return surface == Enum.SurfaceType.Smooth or surface == Enum.SurfaceType.SmoothNoOutlines
end

local function safeStud(stud)
    if not isBlock(stud) or not stud.Anchored or not stud.Archivable or stud.PivotOffset ~= CFrame.identity
        or #stud:GetChildren() > 0 or #stud:GetJoints() > 0 then
        return false
    end
    for _, face in faces do
        if not smoothSurface(stud[face.name .. "Surface"]) then return false end
    end
    return true
end

local function readStyle(stud)
    local style = {}
    for _, property in copiedProperties do
        style[property] = stud[property]
    end
    return style
end

local function sameStyle(first, second)
    for _, property in copiedProperties do
        if first[property] ~= second[property] then return false end
    end
    return true
end

-- Use JSON-compatible values to compare a preview across independent MCP calls.
local function repairSnapshot(operation)
    local style = {}
    for _, property in copiedProperties do
        local value = operation.style[property]
        if typeof(value) == "Color3" then
            value = {value.R, value.G, value.B}
        elseif typeof(value) == "PhysicalProperties" then
            value = {value.Density, value.Friction, value.Elasticity, value.FrictionWeight,
                value.ElasticityWeight, value.AcousticAbsorption}
        elseif typeof(value) == "EnumItem" then
            value = tostring(value)
        end
        table.insert(style, if value == nil then {} else value)
    end
    local size, fromSize = operation.size, operation.fromSize
    return game:GetService("HttpService"):JSONEncode({
        operation.name, {operation.cframe:GetComponents()}, {size.X, size.Y, size.Z},
        if operation.fromCFrame then {operation.fromCFrame:GetComponents()} else {},
        if fromSize then {fromSize.X, fromSize.Y, fromSize.Z} else {}, style,
    })
end

local function absolute(vector)
    return Vector3.new(math.abs(vector.X), math.abs(vector.Y), math.abs(vector.Z))
end

local function worldHalfExtents(frame, size)
    return (absolute(frame.RightVector) * size.X + absolute(frame.UpVector) * size.Y
        + absolute(frame.LookVector) * size.Z) / 2
end

local function collisionReason(operations)
    local changing = {}
    for _, operation in operations do
        if operation.part then changing[operation.part] = true end
    end
    local params = OverlapParams.new()
    params.BruteForceAllSlow = true
    for index, operation in operations do
        local size = operation.size
        -- Leave flush face contact out of the overlap test.
        local innerSize = size - Vector3.new(
            math.min(0.002, size.X / 2), math.min(0.002, size.Y / 2), math.min(0.002, size.Z / 2))
        for _, part in workspace:GetPartBoundsInBox(operation.cframe, innerSize, params) do
            if part ~= operation.host and not changing[part] then
                return "A proposed stud overlaps " .. part:GetFullName() .. "."
            end
        end
        local half = worldHalfExtents(operation.cframe, innerSize)
        for earlier = 1, index - 1 do
            local other = operations[earlier]
            -- Whole slots on one block can share boundaries but cannot intersect.
            if other.host ~= operation.host then
                local separation = absolute(operation.cframe.Position - other.cframe.Position)
                local reach = half + worldHalfExtents(other.cframe, other.size)
                if separation.X < reach.X and separation.Y < reach.Y and separation.Z < reach.Z then
                    return "Proposed studs on different hosts have overlapping bounds."
                end
            end
        end
    end
end

local function planRepair(model)
    local report = inspect(model)
    local plan = {model = model, report = report, operations = {}, blocked = false, touched = {}}
    local function block(reason)
        plan.blocked = true
        plan.reason = reason
        table.clear(plan.operations)
        return plan
    end
    if report.status == "INVALID" then return block(report.reason) end
    for _, finding in report.findings do
        if finding.code == "INVALID_STUD_DECLARATION" then
            return block("An invalid authored stud declaration requires review.")
        end
    end

    for _, grid in report.grids do
        if not grid.hasIssues then continue end
        local host, face = grid.host, grid.face.name
        if grid.blockReason then return block(grid.blockReason) end
        if not host.Anchored or not smoothSurface(host[face .. "Surface"]) then
            return block("Repair requires an anchored host and a smooth authored face.")
        end
        local containing = host
        while containing and containing ~= workspace do
            if not containing.Archivable then
                return block("An authored host or containing object is excluded from saving and cloning.")
            end
            containing = containing.Parent
        end
        local template, style, inconsistentStyle, missing
        for _, slot in grid.slots do
            local occupant = slot.occupant
            if not occupant then
                missing = true
                continue
            end
            local candidate = occupant.part
            if not safeStud(candidate) then
                return block("An authored stud is unsaved, unanchored, or has joints, children, custom surfaces, or a custom pivot.")
            end
            local candidateStyle = readStyle(candidate)
            if style and not sameStyle(style, candidateStyle) then inconsistentStyle = true end
            style = style or candidateStyle
            if not (occupant.moved or occupant.wrongSize) then template = template or candidate end
        end
        if missing and (not template or inconsistentStyle) then
            return block("A missing slot needs a correctly placed stud and consistent finish on the same face.")
        end

        local size = grid.size
        if math.min(size.X, size.Y, size.Z) < 0.001 or math.max(size.X, size.Y, size.Z) > 2048 then
            return block("The declared stud size is outside the supported Part size range.")
        end
        plan.touched[host] = plan.touched[host] or {}
        plan.touched[host][face] = true
        for _, slot in grid.slots do
            local occupant = slot.occupant
            if occupant and not (occupant.moved or occupant.wrongSize) then continue end
            if #plan.operations >= repairLimit then return block("Repair is limited to 200 studs per preview.") end
            local part = occupant and occupant.part
            local source = part or template
            local name = if part then part.Name else string.format("AuthoredStud_%s_%d_%d", face, slot.column, slot.row)
            if not part and host:FindFirstChild(name) then
                return block("A child already uses the proposed stud name " .. name .. ".")
            end
            if part then
                local ancestor = part.Parent
                while ancestor and ancestor ~= workspace do
                    if ancestor:IsA("Model") and ancestor.PrimaryPart == part then
                        return block("An authored stud is a model's PrimaryPart.")
                    end
                    ancestor = ancestor.Parent
                end
            end
            local position = host.CFrame:PointToWorldSpace(slot.center)
            local operation = {
                host = host, face = face, column = slot.column, row = slot.row, name = name,
                normal = host.CFrame:VectorToWorldSpace(grid.face.normal),
                part = part, source = source, style = readStyle(source), fromSize = part and part.Size,
                fromCFrame = part and part.CFrame, size = size, cframe = CFrame.new(position) * source.CFrame.Rotation,
            }
            table.insert(plan.operations, operation)
        end
    end

    if #plan.operations == 0 then
        plan.reason = "No repairable authored grid findings."
        return plan
    end
    local ok, reason = pcall(collisionReason, plan.operations)
    if not ok then return block("Studio could not verify clearance for these slots.") end
    if reason then return block(reason) end
    return plan
end

local function applyRepair(plan, useMcpRecording)
    local fresh = planRepair(plan.model)
    if fresh.blocked or #fresh.operations == 0 then return false, fresh.reason end
    if plan.blocked or #plan.operations ~= #fresh.operations then
        return false, "The repair changed. Preview it again before applying."
    end
    local approved = {}
    for _, operation in plan.operations do
        local key = operation.face .. "/" .. operation.column .. "/" .. operation.row
        approved[operation.host] = approved[operation.host] or {}
        approved[operation.host][key] = operation
    end
    for _, operation in fresh.operations do
        local key = operation.face .. "/" .. operation.column .. "/" .. operation.row
        local prior = approved[operation.host] and approved[operation.host][key]
        if not prior or prior.part ~= operation.part or prior.source ~= operation.source or prior.name ~= operation.name
            or prior.fromSize ~= operation.fromSize or prior.fromCFrame ~= operation.fromCFrame
            or prior.size ~= operation.size or prior.cframe ~= operation.cframe
            or not sameStyle(prior.style, operation.style) then
            return false, "The repair changed. Preview it again before applying."
        end
    end

    local history = game:GetService("ChangeHistoryService")
    local started, recording = pcall(history.TryBeginRecording, history, "StudAsset3DRepairStuds", "Repair Authored Studs")
    local ownsRecording = started and recording ~= nil
    -- Studio MCP can already be recording the entire tool call as one Undo action.
    if not ownsRecording and not (useMcpRecording and history:IsRecordingInProgress()) then
        return false, "Studio could not start an Undo recording."
    end

    local created = {}
    local ok, result = pcall(function()
        for _, operation in fresh.operations do
            local part = operation.part
            if not part then
                part = Instance.new("Part")
                table.insert(created, part)
                part.Name = operation.name
                for _, property in copiedProperties do
                    part[property] = operation.style[property]
                end
                part:SetAttribute("StudAsset3DStudFace", operation.face)
            end
            part.Size = operation.size
            part.CFrame = operation.cframe
            if not operation.part then part.Parent = operation.host end
            assert((part.Size - operation.size).Magnitude < 0.0001, "Studio could not set the declared stud size.")
        end

        local report = inspect(fresh.model)
        assert(report.status ~= "INVALID", "Studio could not recheck the repaired asset.")
        for _, grid in report.grids do
            local touched = fresh.touched[grid.host]
            if touched and touched[grid.face.name] then
                assert(not grid.hasIssues and not grid.blockReason, "A repaired grid did not pass revalidation.")
                touched[grid.face.name] = nil
            end
        end
        for _, facesToCheck in fresh.touched do
            assert(next(facesToCheck) == nil, "A repaired grid was no longer checkable.")
        end
        if ownsRecording then history:FinishRecording(recording, Enum.FinishRecordingOperation.Commit) end
        return report
    end)
    if ok then return true, result end

    local cancelled = ownsRecording and pcall(history.FinishRecording, history, recording, Enum.FinishRecordingOperation.Cancel)
    if not cancelled then
        -- Restore the edits when MCP owns the recording or Studio rejects cancellation.
        for _, operation in fresh.operations do
            if operation.part then
                operation.part.Size = operation.fromSize
                operation.part.CFrame = operation.fromCFrame
            end
        end
    end
    for _, part in created do part:Destroy() end
    return false, "Studio could not complete the repair. " .. tostring(result)
end

local suppliedConfig = ...
if suppliedConfig == "module" or (typeof(script) == "Instance" and script:IsA("ModuleScript")) then
    return {
        inspect = inspect, planRepair = planRepair, applyRepair = applyRepair,
        repairSnapshot = repairSnapshot, clearMarkers = clearMarkers,
    }
end

local selected = game:GetService("Selection"):Get()
return inspect(if #selected == 1 then selected[1] else nil,
    if type(suppliedConfig) == "table" then suppliedConfig else commandBarConfig)
