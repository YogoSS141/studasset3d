local History = game:GetService("ChangeHistoryService")
local RunService = game:GetService("RunService")
local Physics = game:GetService("PhysicsService")
local PREVIEW_NAME = "__StudAsset3DGradedPathPreview"
local TOLERANCE = 0.015
local DEFAULT_CLEARANCE_HEIGHT = 6
local GUARDRAIL_THICKNESS = 0.32
local GUARDRAIL_PROBE_OFFSET = 0.4
local GUARDRAIL_SPAN = 4
local GUARDRAIL_RISE = 0.6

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

local function arrayLength(value, minimum, maximum, message)
    assert(type(value) == "table", message)
    local length = 0
    for index in pairs(value) do
        assert(type(index) == "number" and index % 1 == 0 and index >= 1 and index <= maximum, message)
        length += 1
    end
    assert(length >= minimum, message)
    for index = 1, length do assert(rawget(value, index) ~= nil, message) end
    return length
end

local function makeStuddedPart(parent, name, frame, size, color)
    local part = Instance.new("Part")
    part.Name = name
    part.Anchored = true
    part.Size = size
    part.CFrame = frame
    part.Material = Enum.Material.Plastic
    part.Color = color
    for _, side in ipairs({"Top", "Bottom", "Front", "Back", "Left", "Right"}) do
        part[side .. "Surface"] = Enum.SurfaceType.Studs
    end
    part.Parent = parent
    return part
end

local function makeDeck(parent, kind, a, b, width, thickness, color)
    local along = (b - a).Unit
    local across = along:Cross(Vector3.yAxis).Unit
    local up = across:Cross(along)
    return makeStuddedPart(parent, kind, CFrame.fromMatrix((a + b) / 2 - up * thickness / 2, along, up, across),
        Vector3.new((b - a).Magnitude, thickness, width), color)
end

local function projectionRadius(axes, halfSize, direction)
    local radius = 0
    for index, axis in ipairs(axes) do
        radius += halfSize[index] * math.abs(axis:Dot(direction))
    end
    return radius
end

local function separatingAxis(a, b, delta, axis, tolerance)
    local position = delta:Dot(axis)
    local radius = projectionRadius(a.axes, a.halfSize, axis)
    if b.wedge then
        local halfWidth = b.halfSize[1] * math.abs(b.axes[1]:Dot(axis))
        local y = b.halfSize[2] * b.axes[2]:Dot(axis)
        local z = b.halfSize[3] * b.axes[3]:Dot(axis)
        -- The wedge has three YZ corners and extends across its full local X width.
        local low = math.min(-y - z, -y + z, y + z) - halfWidth
        local high = math.max(-y - z, -y + z, y + z) + halfWidth
        return position + low >= radius - tolerance or position + high <= -radius + tolerance
    end
    return math.abs(position) >= radius + projectionRadius(b.axes, b.halfSize, axis) - tolerance
end

local function footprintsOverlap(a, b)
    local delta = b.center - a.center
    for index = 1, 2 do
        if separatingAxis(a, b, delta, a.axes[index], TOLERANCE)
            or separatingAxis(a, b, delta, b.axes[index], TOLERANCE) then
            return false
        end
    end
    return true
end

local function volumesOverlap(a, b, tolerance)
    local delta = b.center - a.center
    for _, normal in ipairs(a.normals or a.axes) do
        if separatingAxis(a, b, delta, normal, tolerance) then return false end
    end
    for _, normal in ipairs(b.normals or b.axes) do
        if separatingAxis(a, b, delta, normal, tolerance) then return false end
    end
    for _, axis in ipairs(a.axes) do
        for _, otherAxis in ipairs(b.edges or b.axes) do
            local cross = axis:Cross(otherAxis)
            if cross.Magnitude > 1e-6 and separatingAxis(a, b, delta, cross.Unit, tolerance) then
                return false
            end
        end
    end
    return true
end

local function partVolume(part)
    local frame, size = part.CFrame, part.Size
    local volume = {
        center = frame.Position,
        axes = {frame.RightVector, frame.UpVector, -frame.LookVector},
        halfSize = {size.X / 2, size.Y / 2, size.Z / 2},
    }
    if part:IsA("WedgePart") or (part:IsA("Part") and part.Shape == Enum.PartType.Wedge) then
        local right, up, back = table.unpack(volume.axes)
        volume.wedge = true
        volume.normals = {right, up, back, (up * size.Z - back * size.Y).Unit}
        volume.edges = {right, up, back, (up * size.Y + back * size.Z).Unit}
    end
    return volume
end

local function issueMark(anchor, issue)
    local mark = Instance.new("SphereHandleAdornment")
    mark.Name = issue.code .. " " .. (issue.section or ("landing " .. issue.landing))
    mark.Adornee = anchor
    mark.CFrame = CFrame.new(issue.position)
    mark.Radius = 0.33
    mark.Transparency = 0.14
    mark.Color3 = Color3.fromRGB(251, 59, 61)
    mark.AlwaysOnTop = true
    mark.ZIndex = 5
    mark.Parent = anchor
end

local function readGuardrailSettings(value, clearanceGroup)
    if value == nil or value == false then return nil end
    if value == true then value = {} end
    assert(type(value) == "table", "Use true or a settings table for guardrails")
    assert(Physics:CollisionGroupsAreCollidable(clearanceGroup, "Default"),
        "Guardrails must collide with the avatar clearance group")
    local color = value.color or Color3.fromRGB(119, 88, 61)
    assert(typeof(color) == "Color3", "Supply a guardrail Color3")
    local height = number(value.height, 3, 8)
    assert(height >= 1.5, "Guardrails need at least 1.5 studs of height")
    local minDrop = number(value.minDrop, 2, 30)
    assert(minDrop >= 0.25, "Guardrail drop threshold must be at least 0.25 studs")
    local kit = value.fenceKit
    local post, rail
    if kit ~= nil then
        assert(typeof(kit) == "Instance" and kit:IsA("Model"), "Supply an assembled fence kit Model")
        for _, module in ipairs(kit:GetChildren()) do
            local visual = module:FindFirstChild("Visual")
            if visual and visual:IsA("MeshPart") and visual.Archivable then
                local kind = module:GetAttribute("ModuleType")
                if kind == "StraightPost" then post = post or visual end
                if kind == "FenceRail" then rail = rail or visual end
            end
        end
        assert(post and rail, "The fence kit needs cloneable StraightPost and FenceRail Visual meshes")
    end
    return {height = height, minDrop = minDrop, color = color, tint = value.color, post = post, rail = rail}
end

local function deckEdges(deck)
    local along, _, across = table.unpack(deck.axes)
    local front = along * deck.halfSize[1]
    local right = across * deck.halfSize[3]
    local start, finish = deck.top - front, deck.top + front
    local edges = deck.target.landing and {"West", "East", "North", "South"} or {"Start", "End", "Left", "Right"}
    return {
        {name = edges[1], from = start - right, to = start + right, out = -deck.footprint.axes[1]},
        {name = edges[2], from = finish - right, to = finish + right, out = deck.footprint.axes[1]},
        {name = edges[3], from = start - right, to = finish - right, out = -across},
        {name = edges[4], from = start + right, to = finish + right, out = across},
    }
end

local function hasNearbyDeck(decks, owner, position, minDrop)
    for _, deck in ipairs(decks) do
        if deck ~= owner then
            local footprint = deck.footprint
            local offset = horizontal(position) - footprint.center
            local along = offset:Dot(footprint.axes[1])
            local across = offset:Dot(footprint.axes[2])
            if math.abs(along) <= footprint.halfSize[1] and math.abs(across) <= footprint.halfSize[2] then
                local top = deck.top.Y + along * deck.axes[1].Y * deck.halfSize[1] / footprint.halfSize[1]
                if top >= position.Y - minDrop and top <= position.Y + 0.25 then return true end
            end
        end
    end
    return false
end

local GUARDRAIL_SAMPLES = {0.08, 0.5, 0.92}

local function hasEdgeDrop(at, outward, deck, decks, minDrop, groundRay)
    local probe = at + outward * GUARDRAIL_PROBE_OFFSET
    local ground = workspace:Raycast(probe + Vector3.yAxis * 0.25,
        -Vector3.yAxis * (minDrop + 0.25), groundRay)
    return not ground and not hasNearbyDeck(decks, deck, probe, minDrop)
end

local function needsGuardrail(a, b, outward, deck, decks, settings, groundRay)
    for _, fraction in ipairs(GUARDRAIL_SAMPLES) do
        if hasEdgeDrop(a:Lerp(b, fraction), outward, deck, decks, settings.minDrop, groundRay) then return true end
    end
    return false
end

local function makeGuardrail(folder, index, a, b, target, edge, settings, pieces)
    local along = horizontal(b - a).Unit
    local length = horizontal(b - a).Magnitude
    local across = along:Cross(Vector3.yAxis)
    local lower, upper = math.min(a.Y, b.Y), math.max(a.Y, b.Y) + settings.height
    local middle = (a + b) / 2
    local frame = CFrame.fromMatrix(Vector3.new(middle.X, lower, middle.Z), along, Vector3.yAxis, across)
    local model = Instance.new("Model")
    model.Name = string.format("Guardrail %03d", index)
    model:SetAttribute("PathSection", target.section)
    model:SetAttribute("PathRun", target.run)
    model:SetAttribute("PathLanding", target.landing)
    model:SetAttribute("PathEdge", edge)
    model.Parent = folder

    -- Fit the studded visible pieces inside one vertical, continuous walk barrier.
    local rise = upper - lower
    local barrier = Instance.new("Part")
    barrier.Name = "Walk Barrier"
    barrier.Anchored = true
    barrier.Transparency = 1
    barrier.CanTouch = false
    barrier.Size = Vector3.new(length, rise, GUARDRAIL_THICKNESS)
    barrier.CFrame = frame * CFrame.new(0, rise / 2, 0)
    barrier.Parent = model
    table.insert(pieces, barrier)
    local function visible(name, x, y, size, template)
        local placement = frame * CFrame.new(x, y, 0)
        local part
        if template then
            part = template:Clone()
            for _, child in ipairs(part:GetChildren()) do
                if not child:IsA("SurfaceAppearance") then child:Destroy() end
            end
            part.Name, part.Size, part.CFrame = name, size, placement
            part.Anchored = true
            if settings.tint then part.Color = settings.tint end
        else
            part = makeStuddedPart(model, name, placement, size, settings.color)
        end
        part.CanCollide, part.CanTouch, part.CanQuery = false, false, false
        part.Parent = model
        table.insert(pieces, part)
    end
    local postWidth = math.min(settings.post and 0.5 or GUARDRAIL_THICKNESS, length / 2)
    local inset = (length - postWidth) / 2
    visible("First Post", -inset, rise / 2, Vector3.new(postWidth, rise, GUARDRAIL_THICKNESS), settings.post)
    visible("Last Post", inset, rise / 2, Vector3.new(postWidth, rise, GUARDRAIL_THICKNESS), settings.post)
    if settings.rail then
        visible("Fence Rail", 0, rise * 0.64, Vector3.new(length, rise * 0.65, GUARDRAIL_THICKNESS), settings.rail)
    else
        local beamHeight = 0.22
        visible("Top Rail", 0, rise - beamHeight / 2, Vector3.new(length, beamHeight, GUARDRAIL_THICKNESS))
        visible("Middle Rail", 0, rise * 0.48, Vector3.new(length, beamHeight, GUARDRAIL_THICKNESS))
    end
    return barrier
end

local function fitGuardrails(kit, decks, settings, pieces, old, clearanceGroup, report)
    local groundRay = RaycastParams.new()
    groundRay.FilterType = Enum.RaycastFilterType.Exclude
    groundRay.FilterDescendantsInstances = old and {old} or {}
    groundRay.IgnoreWater = true
    groundRay.RespectCanCollide = true
    groundRay.CollisionGroup = clearanceGroup
    local overlap = OverlapParams.new()
    overlap.FilterType = Enum.RaycastFilterType.Exclude
    overlap.FilterDescendantsInstances = groundRay.FilterDescendantsInstances
    overlap.RespectCanCollide = true
    local folder = Instance.new("Folder")
    folder.Name = "Guardrails"
    folder.Parent = kit

    local count = 0
    for _, deck in ipairs(decks) do
        for _, edge in ipairs(deckEdges(deck)) do
            if deck.connectedEdges[edge.name] then continue end
            local length = horizontal(edge.to - edge.from).Magnitude
            local rise = math.min(math.abs(edge.to.Y - edge.from.Y), length)
            local spanCount = math.max(math.ceil(length / GUARDRAIL_SPAN), math.ceil(rise / GUARDRAIL_RISE))
            for span = 1, spanCount do
                local a = edge.from:Lerp(edge.to, (span - 1) / spanCount)
                local b = edge.from:Lerp(edge.to, span / spanCount)
                if not needsGuardrail(a, b, edge.out, deck, decks, settings, groundRay) then continue end
                count += 1
                local barrier = makeGuardrail(folder, count, a, b, deck.target, edge.name, settings, pieces)
                local volume = partVolume(barrier)
                local halfX = projectionRadius(volume.axes, volume.halfSize, Vector3.xAxis)
                local halfZ = projectionRadius(volume.axes, volume.halfSize, Vector3.zAxis)
                for _, blocker in ipairs(workspace:GetPartBoundsInBox(barrier.CFrame, barrier.Size, overlap)) do
                    if blocker:IsA("BasePart") and not blocker:IsA("Terrain") and volumesOverlap(volume, partVolume(blocker), TOLERANCE) then
                        report("guardrail_obstacle", deck.target, (a + b) / 2, nil, blocker, edge.name)
                    end
                end
                for _, other in ipairs(decks) do
                    if other ~= deck and math.abs(other.center.X - volume.center.X) < halfX + other.bodyHalfX
                        and math.abs(other.center.Z - volume.center.Z) < halfZ + other.bodyHalfZ
                        and volumesOverlap(volume, other, TOLERANCE) then
                        report("guardrail_obstacle", deck.target, (a + b) / 2, other.target, nil, edge.name)
                    end
                end
            end
        end
    end
    return count
end

local function describeDeck(part, target)
    local deck = partVolume(part)
    local along, up, across = table.unpack(deck.axes)
    local horizontalAlong = horizontal(along)
    deck.top = deck.center + up * deck.halfSize[2]
    deck.footprint = {
        center = horizontal(deck.top),
        axes = {horizontalAlong.Unit, across},
        halfSize = {horizontalAlong.Magnitude * deck.halfSize[1], deck.halfSize[3]},
    }
    deck.target = target
    deck.seams = {}
    deck.connectedEdges = {}
    deck.bodyHalfX = projectionRadius(deck.axes, deck.halfSize, Vector3.xAxis)
    deck.bodyHalfZ = projectionRadius(deck.axes, deck.halfSize, Vector3.zAxis)
    deck.part = part
    return deck
end

local function inspectHeadroom(deck, decks, clearanceHeight, headroomOverlap, blocksAvatar, report, ignoreBlocker)
    local along, up, across = table.unpack(deck.axes)
    local heading = deck.footprint.axes[1]
    local halfLength, halfWidth = deck.halfSize[1], deck.halfSize[3]
    local horizontalHalfLength = deck.footprint.halfSize[1]
    -- Keep the sloped floor parallel to the ramp and extrude it straight up for standing avatars.
    local clearance = {
        center = deck.top + Vector3.yAxis * clearanceHeight / 2,
        axes = {along, Vector3.yAxis, across},
        normals = {heading, up, across},
        halfSize = {halfLength, clearanceHeight / 2, halfWidth},
    }
    local function markPosition(blockerCenter)
        local delta = blockerCenter - deck.top
        local x = math.clamp(delta:Dot(heading), -horizontalHalfLength, horizontalHalfLength)
        local z = math.clamp(delta:Dot(across), -halfWidth, halfWidth)
        return deck.top + along * (x * halfLength / horizontalHalfLength) + across * z
    end

    local queryFrame = CFrame.fromMatrix(clearance.center, heading, Vector3.yAxis, across)
    local querySize = Vector3.new(horizontalHalfLength * 2, clearanceHeight + math.abs(along.Y) * halfLength * 2, halfWidth * 2)
    for _, blocker in ipairs(workspace:GetPartBoundsInBox(queryFrame, querySize, headroomOverlap)) do
        if blocker:IsA("BasePart") and not blocker:IsA("Terrain")
            and (not ignoreBlocker or not ignoreBlocker(deck, blocker))
            and volumesOverlap(clearance, partVolume(blocker), TOLERANCE) then
            report("headroom", deck.target, markPosition(blocker.Position), nil, blocker, nil, nil, clearanceHeight)
        end
    end
    local halfX = projectionRadius(deck.footprint.axes, deck.footprint.halfSize, Vector3.xAxis)
    local halfZ = projectionRadius(deck.footprint.axes, deck.footprint.halfSize, Vector3.zAxis)
    for _, other in ipairs(decks) do
        -- At a joined edge, the thickness of a tilted deck can project under the seam.
        if other ~= deck and blocksAvatar(other)
            and math.abs(other.center.X - deck.top.X) < halfX + other.bodyHalfX
            and math.abs(other.center.Z - deck.top.Z) < halfZ + other.bodyHalfZ
            and (not deck.seams[other] or footprintsOverlap(deck.footprint, other.footprint))
            and volumesOverlap(clearance, other, TOLERANCE) then
            report("headroom", deck.target, markPosition(other.center), other.target, nil, nil, nil, clearanceHeight)
        end
    end
end



local function indexIn(value, maximum)
    return type(value) == "number" and value % 1 == 0 and value >= 1 and value <= maximum
end

local function deckEdge(deck, name)
    for _, edge in ipairs(deckEdges(deck)) do
        if edge.name == name then return edge end
    end
end

local function edgeGap(a, b)
    local parallel = math.max(horizontal(a.from - b.from).Magnitude, horizontal(a.to - b.to).Magnitude)
    local reversed = math.max(horizontal(a.from - b.to).Magnitude, horizontal(a.to - b.from).Magnitude)
    return math.min(parallel, reversed)
end

local function inspectPlacedGradedPath(model, heightOverride, showMarkers, includeRoute)
    local core = game:GetService("CoreGui")
    local overlayName = "StudAsset3DPlacedPathMarkers"
    local previous = core:FindFirstChild(overlayName)
    local owned = previous and previous:IsA("Folder") and previous:GetAttribute("StudAsset3DPlacedPath") == true
    if showMarkers and owned then previous:Destroy() end
    local function invalid(reason)
        return {status = "INVALID", reason = reason}
    end
    if typeof(model) ~= "Instance" or not model:IsA("Model") or not model:IsDescendantOf(workspace)
        or model:GetAttribute("StudAsset3DGradedPreview") then
        return invalid("Select one assembled graded walkway Model under Workspace.")
    end

    local sectionCount = model:GetAttribute("SectionCount")
    local runCount = model:GetAttribute("RunCount") or 1
    local landingCount = model:GetAttribute("LandingCount") or 0
    if not indexIn(sectionCount, 32) or not indexIn(runCount, 32)
        or (landingCount ~= 0 and not indexIn(landingCount, 16)) then
        return invalid("The graded walkway has invalid section, run, or landing counts.")
    end
    local clearanceHeight = heightOverride or model:GetAttribute("PathClearanceHeight") or DEFAULT_CLEARANCE_HEIGHT
    local clearanceGroup = model:GetAttribute("PathClearanceCollisionGroup") or "Default"
    local maxSlope = model:GetAttribute("PathMaxSlope") or 25
    local maxStep = model:GetAttribute("PathMaxStep") or 0.6
    local minTread = model:GetAttribute("PathMinTread") or 1.2
    local minDrop = model:GetAttribute("PathGuardrailMinDrop") or 2
    local function inRange(value, minimum, maximum)
        return type(value) == "number" and value >= minimum and value <= maximum
    end
    local function positive(value, maximum)
        return inRange(value, 0, maximum) and value > 0
    end
    if not inRange(clearanceHeight, 1, 30) or not positive(maxSlope, 45)
        or not positive(maxStep, 2) or not positive(minTread, 8)
        or not inRange(minDrop, 0.25, 30) or type(clearanceGroup) ~= "string"
        or not Physics:IsCollisionGroupRegistered(clearanceGroup) then
        return invalid("Use valid clearance, collision group, and graded walkway settings.")
    end

    local decks, walkableDecks, deckParts, sections, landings, runs = {}, {}, {}, {}, {}, {}
    local findings, locations, totalFindings = {}, {}, 0
    local function report(code, target, position, other, blocker, edge, measured, limit)
        totalFindings += 1
        if #findings >= 150 then return end
        table.insert(findings, {
            code = code, section = target.section, run = target.run, landing = target.landing,
            otherSection = other and other.section, otherRun = other and other.run, otherLanding = other and other.landing,
            path = target.part and target.part:GetFullName(), blocker = blocker and blocker:GetFullName(),
            edge = edge, measured = measured, limit = limit, position = {position.X, position.Y, position.Z},
        })
        table.insert(locations, {part = target.part, position = position})
    end

    local function blocksAvatar(deck)
        return deck.part.CanCollide and Physics:CollisionGroupsAreCollidable(clearanceGroup, deck.part.CollisionGroup)
    end
    for _, part in ipairs(model:GetChildren()) do
        local section, landing = part:GetAttribute("PathSection"), part:GetAttribute("PathLanding")
        if section == nil and landing == nil then continue end
        if (section ~= nil and (landing ~= nil or not indexIn(section, sectionCount)))
            or (landing ~= nil and not indexIn(landing, landingCount))
            or not part:IsA("Part") or part.Shape ~= Enum.PartType.Block
            or part.CFrame.UpVector.Y < 0.1 or math.abs(part.CFrame.LookVector.Y) > TOLERANCE then
            return invalid("The graded deck has invalid indices or needs an upright block: " .. part:GetFullName())
        end
        local run = part:GetAttribute("PathRun") or (landingCount == 0 and 1 or nil)
        local target = {section = section, landing = landing, run = section and run, part = part}
        local deck = describeDeck(part, target)
        if deck.footprint.halfSize[1] > 50 or deck.halfSize[3] > 21 or deck.halfSize[2] > 3 then
            return invalid("The graded deck exceeds the supported part dimensions: " .. part:GetFullName())
        end
        if section then
            local oldKind = part.Name:match("^(%a+) %d+")
            local kind = part:GetAttribute("PathKind") or oldKind
            local tread = part:GetAttribute("PathTread") or tonumber(part.Name:match("^Stairs %d+%.(%d+)$")) or 1
            local count = part:GetAttribute("PathTreadCount")
            if not indexIn(run, runCount) or (kind ~= "Flat" and kind ~= "Ramp" and kind ~= "Stairs")
                or not indexIn(tread, kind == "Stairs" and 32 or 1)
                or (count ~= nil and (not indexIn(count, kind == "Stairs" and 32 or 1) or tread > count)) then
                return invalid("The graded deck has invalid kind, run, or tread metadata: " .. part:GetFullName())
            end
            local entry = sections[section] or {kind = kind, run = run, treads = {}, count = count, highest = 0}
            if entry.run ~= run or entry.kind ~= kind or entry.count ~= count or entry.treads[tread] then
                return invalid("The graded section has conflicting or duplicate deck metadata: " .. part:GetFullName())
            end
            entry.highest = math.max(entry.highest, tread)
            entry.treads[tread] = deck
            sections[section] = entry
        else
            if landings[landing] then return invalid("The graded walkway has duplicate landing " .. landing .. ".") end
            landings[landing] = {deck = deck, occupied = {}}
        end
        table.insert(decks, deck)
        table.insert(deckParts, part)
        if part.Anchored and blocksAvatar(deck) then
            table.insert(walkableDecks, deck)
        else
            report("walk_surface", target, deck.top)
        end
        local angle = math.deg(math.asin(math.clamp(math.abs(deck.axes[1].Y), 0, 1)))
        if section and sections[section].kind == "Ramp" then
            if angle > maxSlope + TOLERANCE then report("ramp_steep", target, deck.top, nil, nil, nil, angle, maxSlope) end
        elseif angle > TOLERANCE then
            report("flat_grade", target, deck.top, nil, nil, nil, angle, 0)
        end
    end
    if #decks == 0 then return invalid("The selected graded walkway has no recognizable decks.") end

    local function connect(a, b, edgeA, edgeB)
        a.seams[b], b.seams[a] = includeRoute and edgeA or true, includeRoute and edgeB or true
        a.connectedEdges[edgeA], b.connectedEdges[edgeB] = true, true
    end
    local function inspectSeam(a, b, edgeA, edgeB, port, step)
        local ea, eb = deckEdge(a, edgeA), deckEdge(b, edgeB)
        local pa, pb = (ea.from + ea.to) / 2, (eb.from + eb.to) / 2
        local at = (pa + pb) / 2
        local gap = edgeGap(ea, eb)
        local height = math.abs(pa.Y - pb.Y)
        local angled = ea.out:Dot(eb.out) > -0.999
        local riseLimit = port and TOLERANCE or maxStep
        if gap > TOLERANCE then
            report(port and "port_gap" or "seam_gap", a.target, at, b.target, nil, edgeA, gap, TOLERANCE)
        end
        if height > riseLimit + 1e-5 then
            local code = port and "port_height" or (step and "step_high" or "seam_height")
            report(code, a.target, at, b.target, nil, edgeA, height, riseLimit)
        end
        if angled then report(port and "port_heading" or "seam_heading", a.target, at, b.target, nil, edgeA) end
        if gap <= TOLERANCE and height <= riseLimit + 1e-5 and not angled then connect(a, b, edgeA, edgeB) end
    end

    local layoutCenter = model:GetPivot().Position
    for section = 1, sectionCount do
        local entry = sections[section]
        if not entry then
            report("missing_section", {section = section}, layoutCenter)
            continue
        end
        local old = sections[section - 1]
        local run = runs[entry.run] or {}
        runs[entry.run] = run
        local lastIndex = entry.count or (entry.kind == "Stairs" and math.max(entry.highest, 2) or 1)
        for number = 1, lastIndex do
            local deck = entry.treads[number]
            if not deck then
                local neighbor = entry.treads[number - 1] or entry.treads[number + 1]
                report("missing_tread", {section = section, run = entry.run, part = neighbor and neighbor.part},
                    neighbor and neighbor.top or layoutCenter, nil, nil, nil, number)
                continue
            end
            if entry.kind == "Stairs" and deck.footprint.halfSize[1] * 2 < minTread - TOLERANCE then
                report("tread_short", deck.target, deck.top, nil, nil, nil, deck.footprint.halfSize[1] * 2, minTread)
            end
            if entry.treads[number - 1] then inspectSeam(entry.treads[number - 1], deck, "End", "Start", false, true) end
            if number == 1 and old and old.run == entry.run then
                local prior = old.treads[old.count or old.highest]
                if prior then inspectSeam(prior, deck, "End", "Start") end
            end
        end
        if not run.firstSection then
            run.first, run.firstSection = entry.treads[1], section
        end
        run.last = entry.treads[lastIndex]
    end

    local authored = model:GetAttribute("StudAsset3DGradedPath") == true
    if not authored then
        local expectedDecks = model:GetAttribute("DeckPartCount") or model:GetAttribute("PartCount")
        if indexIn(expectedDecks, 32 * 32 + 16) and #decks < expectedDecks then
            report("missing_deck", {}, layoutCenter, nil, nil, nil, #decks, expectedDecks)
        end
    end
    local function inspectPort(deck, edgeName)
        local landingIndex = deck.part:GetAttribute("Path" .. edgeName .. "Landing")
        local port = deck.part:GetAttribute("Path" .. edgeName .. "Port")
        local landing = landings[landingIndex]
        if authored then
            if landingIndex == nil and port == nil then return end
            local portEdge = landing and deckEdge(landing.deck, port)
            if not portEdge then
                report("missing_port", deck.target, deck.top, nil, nil, edgeName)
                return
            end
        else
            local sourceEdge = deckEdge(deck, edgeName)
            local best = math.huge
            for index = 1, landingCount do
                local candidate = landings[index]
                if not candidate then continue end
                for _, edge in ipairs(deckEdges(candidate.deck)) do
                    local gap = edgeGap(sourceEdge, edge)
                    local reach = deck.halfSize[3] + TOLERANCE
                    local ay, by = (sourceEdge.from.Y + sourceEdge.to.Y) / 2, (edge.from.Y + edge.to.Y) / 2
                    local score = gap + math.abs(ay - by)
                    if gap < reach and math.abs(ay - by) <= maxStep and sourceEdge.out:Dot(edge.out) < -0.95
                        and score < best then
                        landing, port, best = candidate, edge.name, score
                    end
                end
            end
            if not landing then return end
        end
        if landing.occupied[port] then
            report("port_duplicate", deck.target, deck.top, landing.deck.target, nil, edgeName)
        end
        landing.occupied[port] = true
        inspectSeam(deck, landing.deck, edgeName, port, true)
    end

    for runIndex = 1, runCount do
        local run = runs[runIndex]
        if not run then
            report("missing_run", {run = runIndex}, layoutCenter)
        elseif landingCount > 0 then
            if run.first then inspectPort(run.first, "Start") end
            if run.last then inspectPort(run.last, "End") end
        end
    end
    for landingIndex = 1, landingCount do
        local landing = landings[landingIndex]
        if not landing then
            report("missing_landing", {landing = landingIndex}, layoutCenter)
            continue
        end
        local count = 0
        for _ in pairs(landing.occupied) do count += 1 end
        local junction = landing.deck.part:GetAttribute("LandingKind")
        local required = if authored and junction == "Cross" then 4 elseif junction == "T" then 3 else 2
        local opposite = (landing.occupied.West and landing.occupied.East) or (landing.occupied.North and landing.occupied.South)
        if count ~= required or (required == 2 and opposite) then
            report("landing_ports", landing.deck.target, landing.deck.top, nil, nil, nil, count, required)
        end
    end

    local overlap = OverlapParams.new()
    overlap.FilterType = Enum.RaycastFilterType.Exclude
    overlap.FilterDescendantsInstances = deckParts
    overlap.RespectCanCollide = true
    overlap.CollisionGroup = clearanceGroup
    local groundRay = RaycastParams.new()
    groundRay.FilterType = Enum.RaycastFilterType.Exclude
    groundRay.FilterDescendantsInstances = {model}
    groundRay.RespectCanCollide = true
    groundRay.IgnoreWater = true
    groundRay.CollisionGroup = clearanceGroup
    local barriers, railEdges = {}, {}
    local rails = model:FindFirstChild("Guardrails")
    if rails and rails:IsA("Folder") then
        for _, rail in ipairs(rails:GetChildren()) do
            local barrier = rail:FindFirstChild("Walk Barrier")
            local edge = rail:GetAttribute("PathEdge")
            if type(edge) == "string" and barrier and barrier:IsA("Part") and barrier.Shape == Enum.PartType.Block
                and barrier.Anchored and barrier.CanCollide
                and Physics:CollisionGroupsAreCollidable(clearanceGroup, barrier.CollisionGroup) then
                local section, landing = rail:GetAttribute("PathSection"), rail:GetAttribute("PathLanding")
                local key = tostring(section) .. ":" .. tostring(landing) .. ":" .. edge
                barriers[key] = barriers[key] or {}
                table.insert(barriers[key], barrier)
                railEdges[barrier] = edge
            end
        end
    end
    local function intendedEdgeBarrier(deck, barrier)
        local edgeName = railEdges[barrier]
        if not edgeName then return false end
        local edge = deckEdge(deck, edgeName)
        if not edge then return false end
        local pivot = barrier.Position
        local forward = horizontal(edge.to - edge.from).Unit
        local x = (pivot - edge.from):Dot(forward)
        local radius = barrier.Size.X / 2
        return math.abs((pivot - edge.from):Dot(edge.out)) <= TOLERANCE
            and barrier.Size.Z <= GUARDRAIL_THICKNESS + TOLERANCE
            and barrier.CFrame.UpVector.Y >= 0.999
            and math.abs(barrier.CFrame.RightVector:Dot(forward)) >= 0.99999
            and x + radius >= -TOLERANCE and x - radius <= horizontal(edge.to - edge.from).Magnitude + TOLERANCE
    end
    for _, deck in ipairs(decks) do
        inspectHeadroom(deck, decks, clearanceHeight, overlap, blocksAvatar, report, intendedEdgeBarrier)
    end

    local function railCovers(point, edge, deck)
        local key = tostring(deck.target.section) .. ":" .. tostring(deck.target.landing) .. ":" .. edge
        for _, barrier in ipairs(barriers[key] or {}) do
            local floor = barrier.CFrame:PointToObjectSpace(point)
            local upper = barrier.CFrame:PointToObjectSpace(point + Vector3.yAxis * 1.5)
            local half = barrier.Size / 2
            if math.abs(floor.X) <= half.X + TOLERANCE and math.abs(floor.Z) <= half.Z + TOLERANCE
                and floor.Y >= -half.Y - TOLERANCE and upper.Y <= half.Y + TOLERANCE
                and barrier.CFrame.UpVector.Y >= 0.999 then
                return true
            end
        end
        return false
    end

    for _, deck in ipairs(walkableDecks) do
        for _, edge in ipairs(deckEdges(deck)) do
            if deck.connectedEdges[edge.name] then continue end
            local length = horizontal(edge.to - edge.from).Magnitude
            local rise = math.min(math.abs(edge.to.Y - edge.from.Y), length)
            local count = math.max(math.ceil(length / GUARDRAIL_SPAN), math.ceil(rise / GUARDRAIL_RISE))
            for span = 1, count do
                local a = edge.from:Lerp(edge.to, (span - 1) / count)
                local b = edge.from:Lerp(edge.to, span / count)
                for _, fraction in ipairs(GUARDRAIL_SAMPLES) do
                    local at = a:Lerp(b, fraction)
                    if hasEdgeDrop(at, edge.out, deck, walkableDecks, minDrop, groundRay)
                        and not railCovers(at, edge.name, deck) then
                        report("unguarded_drop", deck.target, at, nil, nil, edge.name, nil, minDrop)
                        break
                    end
                end
            end
        end
    end

    local markers = 0
    if showMarkers and #locations > 0 and (not previous or owned) then
        local overlay = Instance.new("Folder")
        overlay.Name = overlayName
        overlay.Archivable = false
        overlay:SetAttribute("StudAsset3DPlacedPath", true)
        for index, location in ipairs(locations) do
            if index > 100 then break end
            local adorn = location.part or decks[1].part
            local mark = Instance.new("SphereHandleAdornment")
            mark.Name = findings[index].code
            mark.Adornee = adorn
            mark.CFrame = CFrame.new(adorn.CFrame:PointToObjectSpace(location.position))
            mark.Radius = 0.33
            mark.Transparency = 0.14
            mark.Color3 = Color3.fromRGB(251, 59, 61)
            mark.AlwaysOnTop = true
            mark.ZIndex = 5
            mark.Parent = overlay
            markers += 1
        end
        overlay.Parent = core
    end
    local camera = workspace.CurrentCamera
    local focused = markers > 0 and camera ~= nil
    if focused then
        local position = locations[1].position
        camera.CFrame = CFrame.lookAt(position + Vector3.new(4, 4, 7), position)
        camera.Focus = CFrame.new(position)
    end
    local result = {
        status = #findings == 0 and "PASS" or "ISSUE", model = model:GetFullName(),
        sections = sectionCount, landings = landingCount, decks = #decks, clearanceHeight = clearanceHeight,
        findings = findings, findingCount = totalFindings, markers = markers, focused = focused,
    }
    if includeRoute then return result, decks end
    return result
end

local function previewGradedPath(spec, mode, clearanceHeightOverride, showMarkers)
    assert(RunService:IsEdit(), "Use graded path placement in Edit Mode")
    if mode == "inspectPlaced" then return inspectPlacedGradedPath(spec, clearanceHeightOverride, showMarkers ~= false) end
    if mode == "inspectTraversalRoute" then return inspectPlacedGradedPath(spec, nil, false, true) end
    assert(mode == nil or mode == "preview" or mode == "apply" or mode == "clearPreview", "Unknown path action")
    local old = workspace:FindFirstChild(PREVIEW_NAME)
    assert(not old or old:GetAttribute("StudAsset3DGradedPreview") == true, "The preview name is in use")
    if mode == "clearPreview" then
        if old then old:Destroy() end
        return
    end
    assert(type(spec) == "table", "Supply a graded path specification")
    local hasLandings = spec.landings ~= nil or spec.runs ~= nil
    local runs
    if hasLandings then
        assert(spec.sections == nil, "Supply landings and runs instead of linear sections")
        arrayLength(spec.landings, 1, 16, "Supply 1 to 16 consecutive landings")
        arrayLength(spec.runs, 2, 32, "Supply 2 to 32 consecutive runs")
        runs = spec.runs
    else
        runs = {{sections = spec.sections}}
    end
    local sectionCount = 0
    for _, run in ipairs(runs) do
        assert(type(run) == "table", "Supply a table for each graded run")
        sectionCount += arrayLength(run.sections, 1, 32 - sectionCount, "Supply 1 to 32 consecutive sections across the graded path")
    end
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
    local clearanceHeight = number(spec.clearanceHeight, DEFAULT_CLEARANCE_HEIGHT, 30)
    assert(clearanceHeight >= 1, "Avatar clearance height must be at least 1 stud")
    local clearanceGroup = spec.clearanceCollisionGroup
    if clearanceGroup == nil then clearanceGroup = "Default" end
    assert(type(clearanceGroup) == "string" and Physics:IsCollisionGroupRegistered(clearanceGroup),
        "Supply a registered avatar clearance collision group")
    local generatedDecksBlockAvatar = Physics:CollisionGroupsAreCollidable(clearanceGroup, "Default")
    local guardrails = readGuardrailSettings(spec.guardrails, clearanceGroup)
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
    local headroomOverlap = OverlapParams.new()
    headroomOverlap.FilterType = Enum.RaycastFilterType.Exclude
    headroomOverlap.FilterDescendantsInstances = old and {old} or {}
    headroomOverlap.RespectCanCollide = true
    headroomOverlap.CollisionGroup = clearanceGroup

    local kit = Instance.new("Model")
    local findings = {}
    local function targetLabel(target)
        return target.section and ("section " .. target.section) or ("landing " .. target.landing)
    end
    local function report(code, target, position, other, blocker, edge)
        local label = targetLabel(target)
        if target.port then label ..= " at " .. target.port end
        if edge then label ..= " at " .. edge .. " edge" end
        if other then label ..= " and " .. targetLabel(other) end
        if blocker then label ..= (edge and " beside " or " under ") .. blocker.Name end
        table.insert(findings, {code = code, section = target.section, run = target.run,
            landing = target.landing, port = target.port, position = position, message = code .. " in " .. label,
            otherSection = other and other.section, otherRun = other and other.run, otherLanding = other and other.landing,
            blocker = blocker, edge = edge})
    end
    local pieces = {}
    local decks = {}
    local function joinDecks(a, b, edgeA, edgeB)
        a.seams[b] = true
        b.seams[a] = true
        a.connectedEdges[edgeA] = true
        b.connectedEdges[edgeB] = true
    end
    local function inspectDeck(part, target)
        table.insert(pieces, part)
        local deck = describeDeck(part, target)
        if hasLandings then
            for _, other in ipairs(decks) do
                local sameRun = target.run and target.run == other.target.run
                -- A matching seam may touch below the top edge where a ramp has thickness.
                if not sameRun and footprintsOverlap(deck.footprint, other.footprint)
                    and volumesOverlap(deck, other, 1e-5) then
                    report("deck_overlap", target, (deck.center + other.center) / 2, other.target)
                    break
                end
            end
        end
        table.insert(decks, deck)
        local unsupported, buried
        local lengthSamples = math.max(2, math.ceil(part.Size.X / 1.5))
        local widthSamples = target.section and 2 or math.max(2, math.ceil(part.Size.Z / 1.5))
        for x = 0, lengthSamples do
            for z = 0, widthSamples do
                local underside = part.CFrame:PointToWorldSpace(Vector3.new(
                    (0.49 - 0.98 * x / lengthSamples) * part.Size.X,
                    -part.Size.Y / 2, (0.96 * z / widthSamples - 0.48) * part.Size.Z))
                local ground = workspace:Raycast(underside + 3 * Vector3.yAxis, -8 * Vector3.yAxis, ray)
                if not ground or underside.Y - ground.Position.Y > maxSupportGap then
                    unsupported = unsupported or underside
                elseif ground.Position.Y - underside.Y > part.Size.Y * part.CFrame.UpVector.Y + TOLERANCE then
                    buried = buried or ground.Position
                end
            end
        end
        if unsupported then report("unsupported", target, unsupported) end
        if buried then report("buried", target, buried) end
        local volume = part.Size - Vector3.one * 0.02
        if #workspace:GetPartBoundsInBox(part.CFrame, volume, overlap) > 0 then report("obstacle", target, part.Position) end
        return deck
    end

    local index = 0
    local function makeRun(run, runIndex)
        local first, previous, lastDeckEdge, previousDeck
        for _, section in ipairs(run.sections) do
            index += 1
            local target = {section = index, run = runIndex}
            local a, b, kind = section.from, section.to, section.kind
            assert(point(a) and point(b) and (kind == "Flat" or kind == "Ramp" or kind == "Stairs"), "Invalid section " .. index)
            local length = horizontal(b - a).Magnitude
            assert(length >= 0.25 and length <= 96, "Section run must be between 0.25 and 96 studs")
            local heading = horizontal(b - a).Unit
            local rise = b.Y - a.Y
            local joinsPrevious = false
            if previous then
                local seam = (previous.edge + a) / 2
                local gap = horizontal(previous.edge - a).Magnitude > TOLERANCE
                local high = math.abs(previous.edge.Y - a.Y) > maxStep
                local angled = previous.heading:Dot(heading) < 0.999
                if gap then report("seam_gap", target, seam) end
                if high then report("seam_height", target, seam) end
                if angled then report("seam_heading", target, seam) end
                joinsPrevious = not (gap or high or angled)
            end
            first = first or {edge = a, heading = heading, section = index}
            previous = {edge = b, heading = heading, section = index}
            if kind == "Ramp" and math.deg(math.atan2(math.abs(rise), length)) > maxSlope then report("ramp_steep", target, (a + b) / 2) end
            if kind == "Flat" and math.abs(rise) > TOLERANCE then report("flat_grade", target, (a + b) / 2) end

            local count = 1
            if kind == "Stairs" then
                count = section.steps or math.max(2, math.ceil(math.abs(rise) / maxStep) + 1)
                assert(type(count) == "number" and count % 1 == 0 and count >= 2 and count <= 32, "Use 2–32 treads")
                if length / count < minTread then report("tread_short", target, (a + b) / 2) end
                if math.abs(rise) / (count - 1) > maxStep then report("step_high", target, (a + b) / 2) end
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
                part:SetAttribute("PathKind", kind)
                part:SetAttribute("PathTread", n)
                part:SetAttribute("PathTreadCount", count)
                part:SetAttribute("PathSection", index)
                if runIndex then part:SetAttribute("PathRun", runIndex) end
                local deck = inspectDeck(part, target)
                if n > 1 or joinsPrevious then joinDecks(previousDeck, deck, "End", "Start") end
                first.deck = first.deck or deck
                previousDeck = deck
                lastDeckEdge = finish
            end
        end
        previous.edge = lastDeckEdge
        previous.deck = previousDeck
        return first, previous
    end

    local landings = {}
    local function checkPort(port, endpoint, runIndex, outgoing)
        if port == nil then return end
        assert(type(port) == "table" and type(port.landing) == "number" and port.landing % 1 == 0
            and type(port.side) == "string", "Invalid port in run " .. runIndex)
        local landing = landings[port.landing]
        local direction = landing and landing.directions[port.side]
        assert(direction, "Unknown landing or side in run " .. runIndex)
        local expected = landing.center + direction * width / 2
        local seam = (expected + endpoint.edge) / 2
        local edge = outgoing and "Start" or "End"
        endpoint.deck.part:SetAttribute("Path" .. edge .. "Landing", port.landing)
        endpoint.deck.part:SetAttribute("Path" .. edge .. "Port", port.side)
        local target = {section = endpoint.section, run = runIndex, landing = port.landing, port = port.side}
        if landing.used[port.side] then report("port_duplicate", target, expected) end
        landing.used[port.side] = direction
        local gap = horizontal(endpoint.edge - expected).Magnitude > TOLERANCE
        local high = math.abs(endpoint.edge.Y - expected.Y) > TOLERANCE
        if gap then report("port_gap", target, seam) end
        if high then report("port_height", target, seam) end
        local heading = outgoing and endpoint.heading or -endpoint.heading
        if heading:Dot(direction) <= 0 or heading:Cross(direction).Magnitude * width / 2 > TOLERANCE then
            report("port_heading", target, seam)
        elseif not gap and not high then
            joinDecks(landing.deck, endpoint.deck, port.side, outgoing and "Start" or "End")
        end
    end

    local ok, reason = pcall(function()
        for landingIndex, landing in ipairs(spec.landings or {}) do
            assert(type(landing) == "table" and point(landing.center), "Invalid landing " .. landingIndex)
            local east = landing.heading or Vector3.xAxis
            assert(point(east) and math.abs(east.Y) <= TOLERANCE and horizontal(east).Magnitude >= TOLERANCE,
                "Supply a horizontal landing heading")
            east = horizontal(east).Unit
            local south = east:Cross(Vector3.yAxis)
            local center = landing.center
            local part = makeDeck(kit, "Landing " .. landingIndex,
                center - east * width / 2, center + east * width / 2, width, thickness, color)
            part:SetAttribute("PathLanding", landingIndex)
            local deck = inspectDeck(part, {landing = landingIndex})
            landings[landingIndex] = {
                center = center, part = part, deck = deck, used = {},
                directions = {East = east, South = south, West = -east, North = -south},
            }
        end
        for runIndex, run in ipairs(runs) do
            if hasLandings then
                assert(run.fromPort ~= nil or run.toPort ~= nil, "Each graded run needs a landing port")
                local first, last = makeRun(run, runIndex)
                checkPort(run.fromPort, first, runIndex, true)
                checkPort(run.toPort, last, runIndex, false)
            else
                makeRun(run)
            end
        end
        for landingIndex, landing in ipairs(landings) do
            local directions = {}
            for _, direction in pairs(landing.used) do table.insert(directions, direction) end
            if #directions == 4 then
                landing.part:SetAttribute("LandingKind", "Cross")
            elseif #directions == 3 then
                landing.part:SetAttribute("LandingKind", "T")
            elseif #directions == 2 and math.abs(directions[1]:Dot(directions[2])) < TOLERANCE then
                landing.part:SetAttribute("LandingKind", "Turn")
            else
                report("landing_ports", {landing = landingIndex}, landing.center)
            end
        end
        local function blocksAvatar() return generatedDecksBlockAvatar end
        for _, deck in ipairs(decks) do
            inspectHeadroom(deck, decks, clearanceHeight, headroomOverlap, blocksAvatar, report)
        end
        if guardrails then
            kit:SetAttribute("DeckPartCount", #pieces)
            kit:SetAttribute("GuardrailCount", fitGuardrails(kit, decks, guardrails, pieces, old, clearanceGroup, report))
        end
    end)
    if not ok then kit:Destroy(); error(reason, 2) end

    kit:SetAttribute("StudAsset3DGradedPath", true)
    kit:SetAttribute("PathClearanceHeight", clearanceHeight)
    kit:SetAttribute("PathClearanceCollisionGroup", clearanceGroup)
    kit:SetAttribute("PathMaxSlope", maxSlope)
    kit:SetAttribute("PathMaxStep", maxStep)
    kit:SetAttribute("PathMinTread", minTread)
    kit:SetAttribute("PathGuardrailMinDrop", guardrails and guardrails.minDrop or 2)
    kit:SetAttribute("SectionCount", sectionCount)
    if hasLandings then
        kit:SetAttribute("LandingCount", #landings)
        kit:SetAttribute("RunCount", #runs)
    end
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
        if part.Transparency < 1 then part.Transparency = 0.45 end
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
