-- Select one Model in Workspace and run this in the Studio Edit Mode Command Bar.
local model, quiet = ...
local prefix = "STUDASSET3D_INSPECT "
local floorTolerance = 0.05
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

local function inspectSupport(entry)
    local part = entry.part
    query.CollisionGroup = part.CollisionGroup
    local isLevel = math.abs(part.CFrame.UpVector.Y) >= 0.99999
    local isBox = isLevel and part.ClassName == "Part" and part.Shape == Enum.PartType.Block
    local samples = {Vector3.new(part.Position.X, entry.bottom, part.Position.Z)}
    if isLevel then
        -- Interior corners avoid exact-edge hits. The part may be rotated around world Y.
        local faceY = -math.sign(part.CFrame.UpVector.Y) * part.Size.Y / 2
        if isBox then
            samples[1] = part.CFrame:PointToWorldSpace(Vector3.new(0, faceY, 0))
        end
        local x, z = part.Size.X * 0.45, part.Size.Z * 0.45
        for _, offset in {Vector3.new(-x, faceY, -z), Vector3.new(-x, faceY, z), Vector3.new(x, faceY, -z), Vector3.new(x, faceY, z)} do
            local point = part.CFrame:PointToWorldSpace(offset)
            table.insert(samples, if isBox then point else Vector3.new(point.X, entry.bottom, point.Z))
        end
    end

    local low, high = math.huge, -math.huge
    local hits, flat = 0, true
    local insideAtAllHits = true
    local supports, seen = {}, {}
    for _, sample in samples do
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
                table.insert(supports, surface:GetFullName())
            end
        end
    end

    local status, reason = "REVIEW", "no_support_in_range"
    if hits > 0 then
        if not isBox then
            reason = "bounding_box_only"
        elseif not part.Anchored then
            reason = "base_not_anchored"
        elseif hits < #samples or not flat or #supports > 1 or high - low > floorTolerance then
            reason = "uneven_partial_or_complex_support"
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
    local gaps = "gap=unavailable"
    if hits > 0 then
        record.minGap, record.maxGap = low, high
        gaps = string.format("minGap=%.3f maxGap=%.3f", low, high)
    end
    table.insert(report.support, record)
    log("SUPPORT", status, string.format("part=%q collisionGroup=%q hits=%d/%d %s supports=%q reason=%s",
        record.part, part.CollisionGroup, hits, #samples, gaps, table.concat(supports, ", "), reason), part)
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
return finish(if report.issues > 0 then "ISSUE" elseif report.reviews > 0 then "REVIEW" else "PASS")
