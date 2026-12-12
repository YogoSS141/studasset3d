-- Sample a running rig after its movement controller has applied the current pose.
local MotionCheck = {}
local up = Vector3.yAxis

local function pointOn(probe)
    return probe.part.CFrame:PointToWorldSpace(probe.offset or Vector3.zero)
end

local function heading(probe)
    local vector = probe.part.CFrame:VectorToWorldSpace(probe.forward or -Vector3.zAxis)
    local flat = Vector3.new(vector.X, 0, vector.Z)
    assert(flat.Magnitude > 0.001, "The turn probe must have a horizontal heading: " .. probe.part.Name)
    return flat.Unit
end

local function validateProbes(rig, probes)
    for _, probe in ipairs(probes) do
        assert(typeof(probe.part) == "Instance" and probe.part:IsA("BasePart")
            and probe.part:IsDescendantOf(rig), "Each probe needs a BasePart inside the rig")
    end
end

function MotionCheck.new(rig, settings)
    assert(typeof(rig) == "Instance" and rig:IsA("Model"), "Choose the Model being sampled")
    settings = settings or {}
    local contacts, turnChain = settings.contacts or {}, settings.turnChain or {}
    assert(#contacts + #turnChain > 0, "Map at least one contact or turn probe")
    assert(#turnChain ~= 1, "Map at least the head and tail to check a turn")
    validateProbes(rig, contacts)
    validateProbes(rig, turnChain)
    local names = {}
    for _, probe in ipairs(contacts) do
        assert(typeof(probe.name) == "string" and probe.name:match("%S") and not names[probe.name],
            "Every contact needs a unique name")
        names[probe.name] = true
    end

    local maxSlide = settings.maxSlide or 0.10
    local maxLift = settings.maxLift or 0.10
    local turnDegrees = settings.turnDegrees or 12
    local minTurnDelay = settings.minTurnDelay or 0.04
    assert(maxSlide > 0 and maxLift > 0 and turnDegrees > 0 and turnDegrees < 180 and minTurnDelay >= 0,
        "Use positive contact tolerances, a turn angle between 0 and 180, and a nonnegative delay")
    local issues, anchors = {}, {}
    local currentTurn, lastTime, previousTurnPose
    local turnTimings = {}
    local checkedContacts, sampleCount = 0, 0
    local peakSlide, peakLift = 0, 0
    local finished = false

    local function issue(code, probe, time, position, detail, studs)
        issues[#issues + 1] = {
            code = code,
            bodyPart = probe.name or probe.part.Name,
            time = time,
            position = position,
            detail = detail,
            studs = studs,
        }
    end

    local function checkContacts(time, planted)
        for _, probe in ipairs(contacts) do
            local name = probe.name
            if not planted[name] then
                anchors[name] = nil
                continue
            end
            local point = pointOn(probe)
            local anchor = anchors[name]
            if not anchor then
                anchor = {point = point}
                anchors[name] = anchor
                checkedContacts += 1
            end
            local difference = point - anchor.point
            local slide = Vector3.new(difference.X, 0, difference.Z).Magnitude
            local lift = math.abs(probe.groundY and point.Y - probe.groundY or difference.Y)
            peakSlide, peakLift = math.max(peakSlide, slide), math.max(peakLift, lift)
            if not anchor.slide and slide > maxSlide then
                anchor.slide = true
                issue("foot_slide", probe, time, point, string.format("slid %.2f studs", slide), slide)
            end
            if not anchor.lift and lift > maxLift then
                anchor.lift = true
                issue("foot_height", probe, time, point, string.format("vertical gap %.2f studs", lift), lift)
            end
        end
    end

    local function turnPose(time)
        local pose = {time = time}
        for index, probe in ipairs(turnChain) do
            pose[index] = {heading = heading(probe), point = pointOn(probe)}
        end
        return pose
    end

    local function startTurn(pose)
        local samples = {}
        for index, entry in ipairs(pose) do
            samples[index] = {initial = entry.heading, angle = 0, point = entry.point}
        end
        return {previousTime = pose.time, samples = samples}
    end

    local function sampleTurn(pose)
        for index, entry in ipairs(currentTurn.samples) do
            if entry.time then continue end
            local now = pose[index]
            local angle = math.deg(math.atan2(entry.initial:Cross(now.heading):Dot(up),
                entry.initial:Dot(now.heading)))
            if math.abs(angle) >= turnDegrees then
                local direction = math.sign(angle)
                local previousAngle = direction * entry.angle
                local fraction = (turnDegrees - previousAngle) / (math.abs(angle) - previousAngle)
                entry.time = currentTurn.previousTime + fraction * (pose.time - currentTurn.previousTime)
                entry.direction = direction
                entry.point = entry.point:Lerp(now.point, fraction)
            else
                entry.angle = angle
                entry.point = now.point
            end
        end
        currentTurn.previousTime = pose.time
    end

    local function closeTurn(time)
        local samples = currentTurn.samples
        local timing = {}
        for index, probe in ipairs(turnChain) do
            local entry = samples[index]
            timing[index] = {bodyPart = probe.name or probe.part.Name, time = entry.time}
            if not entry.time then
                issue("turn_missing", probe, time, pointOn(probe),
                    string.format("never turned %.0f degrees", turnDegrees))
            elseif index > 1 then
                local previous = samples[index - 1]
                if not previous.time or entry.time <= previous.time
                    or entry.time - previous.time + 1e-6 < minTurnDelay then
                    issue("turn_order", probe, entry.time, entry.point,
                        string.format("must follow %s by at least %.2fs",
                            turnChain[index - 1].part.Name, minTurnDelay))
                end
                if samples[1].direction and entry.direction ~= samples[1].direction then
                    issue("turn_direction", probe, entry.time, entry.point, "turned away from the head's direction")
                end
            end
        end
        table.insert(turnTimings, timing)
        currentTurn = nil
    end

    local check = {}
    function check:sample(time, planted, turning)
        assert(not finished and typeof(time) == "number" and time >= 0 and time < math.huge
            and (not lastTime or time > lastTime), "Submit strictly increasing elapsed seconds before finish")
        planted = planted or {}
        for name in pairs(planted) do
            assert(names[name], "Unknown planted contact: " .. tostring(name))
        end
        checkContacts(time, planted)
        if #turnChain > 0 then
            local pose = turnPose(time)
            if turning then
                currentTurn = currentTurn or startTurn(previousTurnPose or pose)
                sampleTurn(pose)
            elseif currentTurn then
                sampleTurn(pose)
                closeTurn(time)
            end
            previousTurnPose = pose
        end
        lastTime = time
        sampleCount += 1
    end

    function check:finish()
        assert(lastTime, "Sample the moving rig before finishing")
        if currentTurn then closeTurn(lastTime) end
        finished = true
        return {issues = issues, contactWindows = checkedContacts, turns = #turnTimings, turnTimings = turnTimings,
            samples = sampleCount, peakSlide = peakSlide, peakLift = peakLift}
    end

    return check
end

-- Pass a dedicated, empty Folder in the visible Workspace. Mark positions at the sampled time.
function MotionCheck.mark(report, folder, limit)
    assert(folder:IsA("Folder") and folder:IsDescendantOf(workspace) and #folder:GetChildren() == 0,
        "Use a dedicated empty marker Folder in Workspace")
    local orange = Color3.fromRGB(255, 73, 59)
    local group = Instance.new("Model")
    group.Name = "Recorded motion issues"
    for index = 1, math.min(limit or 12, #report.issues) do
        local issue = report.issues[index]
        local beacon = Instance.new("Part")
        beacon.Name = issue.code .. " - " .. issue.bodyPart
        beacon.Shape = Enum.PartType.Ball
        beacon.Size = Vector3.one * 0.27
        beacon.Color = orange
        beacon.Material = Enum.Material.Neon
        beacon.Anchored = true
        beacon.CanCollide = false
        beacon.CanTouch = false
        beacon.CanQuery = false
        beacon.CastShadow = false
        beacon.Position = issue.position
        beacon.Parent = group
        local billboard = Instance.new("BillboardGui")
        billboard.Size = UDim2.fromOffset(225, 38)
        billboard.StudsOffset = Vector3.new(0, 0.8, 0)
        billboard.AlwaysOnTop = true
        billboard.MaxDistance = 60
        billboard.Parent = beacon
        local label = Instance.new("TextLabel")
        label.Size = UDim2.fromScale(1, 1)
        label.BackgroundColor3 = Color3.fromRGB(27, 18, 17)
        label.BackgroundTransparency = 0.15
        label.TextColor3 = Color3.fromRGB(255, 223, 219)
        label.Font = Enum.Font.GothamBold
        label.TextSize = 13
        label.TextWrapped = true
        label.Text = string.format("%s | %.2fs\n%s", issue.bodyPart, issue.time, issue.detail)
        label.Parent = billboard
    end
    group.Parent = folder
    return group
end

return MotionCheck
