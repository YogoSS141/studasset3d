-- Select one Model in Workspace and run this in the Studio Edit Mode Command Bar.
local model, quiet = ...
local prefix = "STUDASSET3D_INSPECT "
local floorTolerance = 0.05
local meshPlaneTolerance = 0.005
local supportLimit = 12
local report = {
    status = "PASS",
    issues = 0,
    reviews = 0,
    counts = {parts = 0, visible = 0, meshParts = 0, anchored = 0, collidable = 0, transparentCollidable = 0, joints = 0, bones = 0},
    support = {},
    findings = {},
}

local function output(message)
    if not quiet then print(message) end
end

local function coordinates(vector)
    return {vector.X, vector.Y, vector.Z}
end

local function log(category, status, details, part)
    output(prefix .. category .. " status=" .. status .. " " .. details)
    if (status == "ISSUE" or status == "REVIEW") and #report.findings < 24 then
        table.insert(report.findings, {
            category = category, status = status, detail = details,
            path = part and part:GetFullName(), position = part and coordinates(part.Position),
        })
    end
    if status == "ISSUE" then
        report.issues += 1
    elseif status == "REVIEW" then
        report.reviews += 1
    end
end

local function finish(status)
    report.status = status
    output(string.format("%sRESULT status=%s issues=%d reviews=%d", prefix, status, report.issues, report.reviews))
    return report
end

local runService = game:GetService("RunService")
if not (runService:IsStudio() and runService:IsEdit()) then
    output(prefix .. "INPUT Run in the Studio Edit Mode Command Bar.")
    return finish("INVALID")
end

if model == nil then
    local selected = game:GetService("Selection"):Get()
    if #selected == 1 then model = selected[1] end
end
if typeof(model) ~= "Instance" or not model:IsA("Model") or not model:IsDescendantOf(workspace) then
    output(prefix .. "INPUT Select exactly one Model under Workspace.")
    return finish("INVALID")
end

-- Project the oriented part bounding box onto world Y. A mesh can use only part of its box.
local function worldBottom(part)
    local frame, size = part.CFrame, part.Size
    local halfHeight = (math.abs(frame.RightVector.Y) * size.X + math.abs(frame.UpVector.Y) * size.Y
        + math.abs(frame.LookVector.Y) * size.Z) / 2
    return frame.Position.Y - halfHeight
end

local counts = report.counts
local visible = {}
local joints = {}
local bottom = math.huge
for _, item in model:GetDescendants() do
    if item:IsA("BasePart") then
        counts.parts += 1
        counts.meshParts += if item:IsA("MeshPart") then 1 else 0
        counts.anchored += if item.Anchored then 1 else 0
        counts.collidable += if item.CanCollide then 1 else 0
        if item.Transparency < 1 then
            local partBottom = worldBottom(item)
            bottom = math.min(bottom, partBottom)
            counts.visible += 1
            table.insert(visible, {part = item, bottom = partBottom})
        elseif item.CanCollide then
            counts.transparentCollidable += 1
        end
    elseif item:IsA("JointInstance") or item:IsA("WeldConstraint") then
        counts.joints += 1
        table.insert(joints, item)
    elseif item:IsA("Bone") then
        counts.bones += 1
    end
end

local function vectorText(value)
    return string.format("(%.3f, %.3f, %.3f)", value.X, value.Y, value.Z)
end

local boundsText = "unavailable"
if counts.parts > 0 then
    local _, boundsSize = model:GetBoundingBox()
    boundsText = vectorText(boundsSize)
end
local pivot = model:GetPivot()
local baseText = if counts.visible > 0 then string.format("%.3f", pivot.Position.Y - bottom) else "unavailable"
output(string.format('%sMODEL path=%q boundsXYZ=%s pivotXYZ=%s pivotUpXYZ=%s pivotLookXYZ=%s pivotAboveVisibleBase=%s',
    prefix, model:GetFullName(), boundsText, vectorText(pivot.Position), vectorText(pivot.UpVector),
    vectorText(pivot.LookVector), baseText))
output(string.format("%sCOUNTS parts=%d visible=%d meshParts=%d anchored=%d collidable=%d transparentCollidable=%d joints=%d bones=%d",
    prefix, counts.parts, counts.visible, counts.meshParts, counts.anchored, counts.collidable,
    counts.transparentCollidable, counts.joints, counts.bones))

for _, joint in joints do
    local first, second = joint.Part0, joint.Part1
    local path = string.format("path=%q", joint:GetFullName())
    local endpoint = if first and first:IsDescendantOf(model) then first
        elseif second and second:IsDescendantOf(model) then second else nil
    if not (first and second) then
        local missing = if not first and not second then "Part0,Part1" elseif not first then "Part0" else "Part1"
        log("JOINT", "ISSUE", path .. " missing=" .. missing, endpoint)
    elseif first == second then
        log("JOINT", "ISSUE", path .. " reason=same_part_at_both_ends", endpoint)
    elseif not first:IsDescendantOf(model) or not second:IsDescendantOf(model) then
        log("JOINT", "REVIEW", string.format("%s reason=external_endpoint part0=%q part1=%q", path, first:GetFullName(), second:GetFullName()), endpoint)
    end
end

local query = RaycastParams.new()
query.FilterType = Enum.RaycastFilterType.Exclude
query.FilterDescendantsInstances = {model}
query.RespectCanCollide = true
query.IgnoreWater = true

local meshSupport

local function meshBoundsSamples(mesh, frame, meshSize, scale, bottom, localSamples)
    local points = {}
    local checkedFaces = {}
    for _, sample in localSamples do
        -- Start below the render mesh and cast inward, independently of its collision hull.
        local origin = Vector3.new(sample.X / scale.X, -meshSize.Y, sample.Z / scale.Z)
        local face, position = mesh:RaycastLocal(origin, Vector3.yAxis * (meshSize.Y * 2))
        if not face or not position then
            return nil
        end
        local point = frame:PointToWorldSpace(position * scale)
        if math.abs(point.Y - bottom) > meshPlaneTolerance then
            return nil
        end
        if not checkedFaces[face] then
            for _, vertex in mesh:GetFaceVertices(face) do
                local corner = frame:PointToWorldSpace(mesh:GetPosition(vertex) * scale)
                if math.abs(corner.Y - bottom) > meshPlaneTolerance then
                    return nil
                end
            end
            checkedFaces[face] = true
        end
        table.insert(points, point)
    end
    return points
end

local footprintDirections = {
    Vector3.xAxis, -Vector3.xAxis, Vector3.zAxis, -Vector3.zAxis,
    Vector3.new(1, 0, 1), Vector3.new(1, 0, -1), Vector3.new(-1, 0, 1), Vector3.new(-1, 0, -1),
}

local function meshFootprintSamples(mesh, frame, scale, bottom)
    local nearBase = {}
    for _, id in mesh:GetVertices() do
        local vertex = frame:PointToWorldSpace(mesh:GetPosition(id) * scale)
        if math.abs(vertex.Y - bottom) <= meshPlaneTolerance then nearBase[id] = vertex end
    end

    local footprint, outermost = {}, {}
    local largestArea, innerPoint = 0, nil
    for _, face in mesh:GetFaces() do
        local vertices = mesh:GetFaceVertices(face)
        local a, b, c = nearBase[vertices[1]], nearBase[vertices[2]], nearBase[vertices[3]]
        if not (a and b and c) then continue end
        local twiceArea = math.abs((b - a):Cross(c - a).Y)
        if twiceArea <= 0 then continue end

        local center = (a + b + c) / 3
        if twiceArea > largestArea then largestArea, innerPoint = twiceArea, center end
        for _, id in vertices do
            local vertex = nearBase[id]
            if footprint[id] then continue end
            footprint[id] = vertex
            for index, direction in footprintDirections do
                -- Subtract the mesh center so the score is independent of scene placement.
                local score = (vertex - frame.Position):Dot(direction)
                if not outermost[index] or score > outermost[index].score then
                    -- Keep the ray inside a real triangle even when the vertex is on its edge.
                    outermost[index] = {score = score, point = vertex:Lerp(center, 0.05)}
                end
            end
        end
    end
    if not innerPoint then return nil end
    local samples = {innerPoint}
    for _, extreme in outermost do
        if not table.find(samples, extreme.point) then table.insert(samples, extreme.point) end
    end
    return samples, footprint
end

local function supportCoversFootprint(support, footprint, displacement, tolerance, requireContact)
    local frame, half = support.CFrame, support.Size / 2
    for _, vertex in footprint do
        local point = frame:PointToObjectSpace(vertex + displacement)
        if math.abs(point.X) > half.X + tolerance or math.abs(point.Z) > half.Z + tolerance
            or (requireContact and math.abs(point.Y - half.Y) > tolerance) then
            return false
        end
    end
    return true
end

local function meshBaseSamples(part, bottom, localSamples)
    if counts.parts ~= 1 or counts.bones > 0 or counts.joints > 0 or not part.Anchored
        or part.CFrame.UpVector.Y < 0.99999 or part.HasSkinnedMesh
        or part:FindFirstChildWhichIsA("BaseWrap", true) or part:FindFirstChildWhichIsA("WrapDeformer", true) then
        return nil, "mesh_base_requires_single_upright_anchored_rigid_mesh"
    end

    local frame, size, meshSize, content = part.CFrame, part.Size, part.MeshSize, part.MeshContent
    local service = game:GetService("AssetService")
    local opened, mesh = pcall(service.CreateEditableMeshAsync, service, content)
    if not opened or not mesh then
        return nil, "mesh_geometry_unavailable"
    end

    local read, samples, reason, footprint = pcall(function()
        -- Opening the mesh can yield. Reject a changed asset before using the snapshot.
        if not part:IsDescendantOf(model) or not model:IsDescendantOf(workspace)
            or not runService:IsEdit() or not part.Anchored or part.Transparency >= 1
            or part.CFrame ~= frame or part.Size ~= size or part.MeshSize ~= meshSize or part.MeshContent ~= content then
            return nil, "mesh_changed_during_check"
        end
        if math.min(meshSize.X, meshSize.Y, meshSize.Z) <= 0 then
            return nil, "mesh_geometry_unavailable"
        end
        local scale = size / meshSize
        if (mesh:GetCenter() * scale).Magnitude > meshPlaneTolerance
            or ((mesh:GetSize() - meshSize) * scale).Magnitude > meshPlaneTolerance then
            return nil, "mesh_bounds_do_not_match_geometry"
        end

        local points = meshBoundsSamples(mesh, frame, meshSize, scale, bottom, localSamples)
        if points then return points end
        local footprintPoints, footprint = meshFootprintSamples(mesh, frame, scale, bottom)
        if not footprintPoints then return nil, "mesh_base_is_not_flat_at_samples" end
        return footprintPoints, nil, footprint
    end)
    mesh:Destroy()
    if not read then
        return nil, "mesh_geometry_unavailable"
    end
    return samples, reason, footprint
end

local function probeSupport(part, samples, displacement)
    query.CollisionGroup = part.CollisionGroup
    local low, high = math.huge, -math.huge
    local hits, flat = 0, true
    local insideAtAllHits = true
    local supports, seen = {}, {}
    local firstSupport
    for _, point in samples do
        local sample = point + displacement
        -- Look up to 2 studs above and 12 below to catch nearby spacing and shallow overlap.
        local hit = workspace:Raycast(sample + Vector3.yAxis * 2, -Vector3.yAxis * 14, query)
        if hit then
            hits += 1
            local gap = sample.Y - hit.Position.Y
            low, high = math.min(low, gap), math.max(high, gap)
            local surface = hit.Instance
            local flatBlock = hit.Normal.Y >= 0.99999 and surface.ClassName == "Part"
                and surface.Shape == Enum.PartType.Block and surface.Anchored
            flat = flat and flatBlock
            if gap < -floorTolerance and flatBlock then
                -- A negative gap can also be a separate block overhead. Verify penetration.
                local point = surface.CFrame:PointToObjectSpace(sample)
                local half = surface.Size / 2
                insideAtAllHits = insideAtAllHits and math.abs(point.Y) < half.Y - 0.001
                    and math.abs(point.X) <= half.X + 0.001 and math.abs(point.Z) <= half.Z + 0.001
            end
            if not seen[surface] then
                seen[surface] = true
                firstSupport = firstSupport or surface
                table.insert(supports, surface:GetFullName())
            end
        end
    end
    return hits, flat, low, high, insideAtAllHits, supports, firstSupport
end

local function inspectSupport(entry)
    local part = entry.part
    local isLevel = math.abs(part.CFrame.UpVector.Y) >= 0.99999
    local isBox = isLevel and part.ClassName == "Part" and part.Shape == Enum.PartType.Block
    local isMesh = part:IsA("MeshPart")
    local geometryReason, footprint
    local samples = {Vector3.new(part.Position.X, entry.bottom, part.Position.Z)}
    if isLevel or isMesh then
        -- Interior corners avoid exact-edge hits. The part may be rotated around world Y.
        local faceY = -math.sign(part.CFrame.UpVector.Y) * part.Size.Y / 2
        local x, z = part.Size.X * 0.45, part.Size.Z * 0.45
        local offsets = {
            Vector3.new(0, faceY, 0),
            Vector3.new(-x, faceY, -z), Vector3.new(-x, faceY, z),
            Vector3.new(x, faceY, -z), Vector3.new(x, faceY, z),
        }
        if isMesh then
            samples, geometryReason, footprint = meshBaseSamples(part, entry.bottom, offsets)
            samples = samples or {}
        else
            for index, offset in offsets do
                local point = part.CFrame:PointToWorldSpace(offset)
                samples[index] = if isBox then point else Vector3.new(point.X, entry.bottom, point.Z)
            end
        end
    end

    local hits, flat, low, high, insideAtAllHits, supports, firstSupport = probeSupport(part, samples, Vector3.zero)
    local status, reason = "REVIEW", geometryReason or "no_support_in_range"
    if hits > 0 then
        if not (isBox or isMesh) then
            reason = "bounding_box_only"
        elseif not part.Anchored then
            reason = "base_not_anchored"
        elseif hits < #samples or not flat or #supports > 1 or high - low > floorTolerance then
            reason = "uneven_partial_or_complex_support"
        elseif footprint and not supportCoversFootprint(firstSupport, footprint, Vector3.zero, meshPlaneTolerance) then
            reason = "partial_mesh_footprint_support"
        elseif low > floorTolerance then
            status, reason = "ISSUE", "sampled_gap_above_support"
        elseif high < -floorTolerance then
            if insideAtAllHits then
                status, reason = "ISSUE", "sampled_overlap_with_support"
            else
                reason = "overhead_hit_or_uncertain_overlap"
            end
        elseif low >= -floorTolerance and high <= floorTolerance then
            status, reason = "PASS", "contact_at_sampled_points"
        else
            reason = "samples_cross_contact_tolerance"
        end
    end

    local record = {part = part:GetFullName(), status = status, reason = reason, supports = supports, hits = hits, samples = #samples}
    if isMesh then record.method = "mesh_surface" end
    if footprint then record.samplePattern = "mesh_footprint" end
    local gaps = "gap=unavailable"
    if hits > 0 then
        record.minGap, record.maxGap = low, high
        gaps = string.format("minGap=%.3f maxGap=%.3f", low, high)
    end
    if isMesh and (reason == "sampled_gap_above_support" or reason == "contact_at_sampled_points") then
        meshSupport = {
            part = part, support = firstSupport, points = samples,
            revision = {
                mesh = part, frame = part.CFrame, size = part.Size, content = part.MeshContent, meshSize = part.MeshSize,
                pivot = model:GetPivot(), collisionGroup = part.CollisionGroup,
                support = firstSupport, supportPath = firstSupport:GetFullName(), supportFrame = firstSupport.CFrame,
                supportSize = firstSupport.Size, supportGroup = firstSupport.CollisionGroup,
                reason = reason, samples = #samples, samplePattern = record.samplePattern or "bounding_face",
            },
            contactAfter = function(displacement, tolerance)
                local movedHits, movedFlat, movedLow, movedHigh, _, movedSupports, movedSupport =
                    probeSupport(part, samples, displacement)
                if movedHits == #samples and movedFlat and #movedSupports == 1 and movedSupport == firstSupport
                    and movedLow >= -tolerance and movedHigh <= tolerance
                    and (not footprint or supportCoversFootprint(movedSupport, footprint, displacement, tolerance, true)) then
                    return movedLow, movedHigh
                end
            end,
        }
    end
    table.insert(report.support, record)
    log("SUPPORT", status, string.format("part=%q collisionGroup=%q hits=%d/%d %s supports=%q reason=%s%s",
        record.part, part.CollisionGroup, hits, #samples, gaps, table.concat(supports, ", "), reason,
        if isMesh then " method=mesh_surface" else ""), part)
end

if counts.visible == 0 then
    log("SUPPORT", "REVIEW", "reason=no_visible_basepart")
else
    table.sort(visible, function(first, second)
        if first.bottom == second.bottom then
            return first.part:GetFullName() < second.part:GetFullName()
        end
        return first.bottom < second.bottom
    end)
    local inspected = 0
    for _, entry in visible do
        if entry.bottom > bottom + floorTolerance then
            break
        end
        if inspected == supportLimit then
            log("SUPPORT", "REVIEW", "reason=lowest_part_sample_limit limit=" .. supportLimit)
            break
        end
        inspectSupport(entry)
        inspected += 1
    end
end

print(prefix .. "MANUAL Verify visible studs, mesh fit, animation, and collision behavior separately.")
return finish(if report.issues > 0 then "ISSUE" elseif report.reviews > 0 then "REVIEW" else "PASS"), meshSupport
