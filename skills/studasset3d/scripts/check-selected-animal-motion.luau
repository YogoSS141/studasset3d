-- Entry point for the Studio MCP stages: prepare in Edit, sample in Play, show in Edit.
local run = game:GetService("RunService")
local http = game:GetService("HttpService")
local results = "_StudAsset3D_MotionCheck"
local overlayName = "StudAsset3DAnimalMotionMarkers"

local function uniqueChild(parent, segment)
    local result
    for _, item in parent:GetChildren() do
        if item.Name ~= segment.name or item.ClassName ~= segment.class then continue end
        if result then return nil end
        result = item
    end
    return result
end

local function pathFrom(root, item)
    local path = {}
    while item ~= root do
        local parent = item.Parent
        assert(parent, "Choose a model and clip inside Workspace.")
        local segment = {name = item.Name, class = item.ClassName}
        assert(uniqueChild(parent, segment), "Use a unique name for " .. item:GetFullName())
        table.insert(path, 1, segment)
        item = parent
    end
    return path
end

local function resolve(root, path)
    for _, segment in path do
        root = uniqueChild(root, segment)
        assert(root, "The checked model or clip moved, was renamed, or has an ambiguous name.")
    end
    return root
end

local function selectClip()
    local model, clip
    for _, item in game:GetService("Selection"):Get() do
        if item:IsA("Model") and not model then
            model = item
        elseif item:IsA("KeyframeSequence") and not clip then
            clip = item
        else
            error("Select one animal Model, an editable clip under it, or both.")
        end
    end
    if clip and not model then model = clip:FindFirstAncestorWhichIsA("Model") end
    assert(model and model:IsDescendantOf(workspace) and model.PrimaryPart,
        "Select a rigged animal Model in Workspace with a PrimaryPart.")
    if clip then
        assert(not options.clipName, "Use the selected clip or --clip with the Model, not both.")
        assert(clip:IsDescendantOf(model), "Select an editable clip under the chosen animal Model.")
        return model, clip
    end
    local clips, names = {}, {}
    for _, item in model:GetDescendants() do
        if item:IsA("KeyframeSequence") then
            table.insert(names, item.Name)
            if not options.clipName or item.Name == options.clipName then table.insert(clips, item) end
        end
    end
    table.sort(names)
    if #clips ~= 1 then
        return model, nil, names
    end
    return model, clips[1]
end

local function contactsFor(model, clip)
    local frames = clip:GetKeyframes()
    table.sort(frames, function(a, b) return a.Time < b.Time end)
    assert(#frames >= 2 and frames[1].Time == 0, "The clip needs a zero-time keyframe and an end keyframe.")
    local duration = frames[#frames].Time
    assert(duration > 0 and duration <= 8 and #frames <= 480, "Use a clip up to 8 seconds and 480 keyframes.")
    local parts, probes, windows, planted, lifted = {}, {}, {}, {}, {}
    for _, item in model:GetDescendants() do
        if item:IsA("BasePart") then
            parts[item.Name] = if parts[item.Name] == nil then item else false
        end
    end
    local lastTime = -1
    for _, frame in frames do
        assert(frame.Time > lastTime, "Use a single keyframe at each time.")
        lastTime = frame.Time
        for _, marker in frame:GetMarkers() do
            local planting = marker.Name == "StudAsset3DPlant"
            if not planting and marker.Name ~= "StudAsset3DLift" then continue end
            local name = marker.Value
            if not probes[name] then
                local part = assert(parts[name], "A contact marker needs a uniquely named BasePart: " .. name)
                local offset = part:GetAttribute("StudAsset3DSoleOffset")
                if offset == nil then offset = Vector3.new(0, -part.Size.Y / 2, 0) end
                assert(typeof(offset) == "Vector3" and offset.Magnitude < math.huge,
                    "Use a finite Vector3 sole offset for " .. name)
                probes[name] = {name = name, part = part, offset = offset}
            end
            if planting then
                assert(not planted[name], "Close the previous planted window: " .. name)
                assert(lifted[name] ~= frame.Time, "Leave a gap between planted windows for " .. name)
                planted[name] = frame.Time
            else
                assert(planted[name] and frame.Time > planted[name], "Add an earlier plant marker for " .. name)
                table.insert(windows, {name = name, first = planted[name], last = frame.Time})
                planted[name] = nil
                lifted[name] = frame.Time
            end
        end
    end
    assert(not next(planted), "Add a lift marker to end every planted window.")
    assert(#windows > 0 and #windows <= 32,
        "Add 1 to 32 planted windows using StudAsset3DPlant and StudAsset3DLift keyframe markers.")
    local contacts = {}
    for _, probe in probes do table.insert(contacts, probe) end
    table.sort(contacts, function(a, b) return a.name < b.name end)
    return frames, duration, windows, contacts
end

local function prepare()
    local model, clip, names = selectClip()
    if not clip then
        return {status = "INVALID", model = model:GetFullName(), clips = names,
            reason = "Select exactly one editable KeyframeSequence under this Model or specify its exact name."}
    end
    local _, duration, windows, contacts = contactsFor(model, clip)
    return {status = "READY", modelPath = pathFrom(workspace, model), clipPath = pathFrom(model, clip),
        origin = {model.PrimaryPart.CFrame:GetComponents()}, duration = duration,
        contacts = #contacts, contactWindows = #windows}
end

local function sampleTimes(frames, windows)
    local times = {}
    for _, frame in frames do times[frame.Time] = true end
    for _, window in windows do
        times[(window.first + window.last) / 2] = true
    end
    local sorted = {}
    for time in times do table.insert(sorted, time) end
    table.sort(sorted)
    local samples = {sorted[1]}
    for index = 2, #sorted do
        local first, last = sorted[index - 1], sorted[index]
        local subdivisions = math.ceil((last - first) * 30 - 1e-5)
        for step = 1, subdivisions - 1 do
            table.insert(samples, first + (last - first) * step / subdivisions)
        end
        table.insert(samples, last)
    end
    return samples
end

local function play()
    assert(run:IsRunning(), "Start Studio Play Mode before sampling.")
    local model = resolve(workspace, options.modelPath)
    local clone = assert(model:Clone(), "The rig must be Archivable for a temporary playtest copy.")
    local ok, report = pcall(function()
        local root = assert(clone.PrimaryPart, "The playtest copy needs a PrimaryPart.")
        local clip = resolve(clone, options.clipPath)
        local frames, duration, windows, contacts = contactsFor(clone, clip)
        local clipMotion = clip:GetAttribute("StudAsset3DRootMotion") == true
        local initial = CFrame.new(table.unpack(options.origin))
        local driven = {}
        for _, item in clone:GetDescendants() do
            if item:IsA("BasePart") then
                item.CanCollide, item.CanTouch, item.CanQuery = false, false, false
            elseif item:IsA("Motor6D") then
                assert(item.Part0 and item.Part1 and item.Part0:IsDescendantOf(clone)
                    and item.Part1:IsDescendantOf(clone), "The rig's motors must remain inside the model.")
                assert(item.Enabled and not driven[item.Part1], "Use one enabled Motor6D per driven part.")
                driven[item.Part1] = item.Part0
                item.Part1.Anchored = false
                item.Transform = CFrame.identity
            elseif item:IsA("BaseScript") or item:IsA("Animator") or item:IsA("Humanoid") or item:IsA("Constraint") then
                item:Destroy()
            elseif item:IsA("JointInstance") or item:IsA("WeldConstraint") then
                if not item.Part0 or not item.Part1 or not item.Part0:IsDescendantOf(clone)
                    or not item.Part1:IsDescendantOf(clone) then item:Destroy() end
            end
        end
        assert(not driven[root], "The PrimaryPart must be the root of the Motor6D rig.")
        for _, probe in contacts do
            local part, visited = probe.part, {}
            while part ~= root do
                assert(driven[part] and not visited[part], "No Motor6D chain to the root for " .. probe.name)
                visited[part], part = true, driven[part]
            end
        end
        local apply = loadMotion().keyframePose(clone, {idle = clip, locomotion = clip})
        local checker = loadMotionCheck().new(clone, {contacts = contacts, maxSlide = options.maxSlide})
        clone.Name = "StudAsset3D Motion Check Preview"
        root.Anchored = true
        root.CFrame = initial
        clone.Parent = workspace

        local index = 1
        local initialHeading
        for _, time in sampleTimes(frames, windows) do
            local planted = {}
            for _, window in windows do
                if time >= window.first and time < window.last then planted[window.name] = true end
            end
            run.PreSimulation:Wait()
            if clipMotion then
                while index + 1 < #frames and time > frames[index + 1].Time do index += 1 end
                local first, last = frames[index], frames[index + 1]
                root.CFrame = initial * first[root.Name].CFrame:Lerp(last[root.Name].CFrame,
                    (time - first.Time) / (last.Time - first.Time))
            end
            apply({idlePhase = 0, locomotionPhase = time / duration, locomotionWeight = 1, mode = "Moving"})
            run.PostSimulation:Wait()
            initialHeading = initialHeading or root.CFrame.LookVector
            checker:sample(time, planted)
        end
        local result = checker:finish()
        assert(result.contactWindows == #windows, "The playtest did not sample every contact window.")
        for _, issue in result.issues do
            local point = issue.position
            issue.position = {point.X, point.Y, point.Z}
        end
        result.status = if #result.issues == 0 then "PASS" else "ISSUE"
        result.model, result.clip = model:GetFullName(), clip.Name
        result.duration, result.maxSlide, result.rootMotion = duration, options.maxSlide, clipMotion
        if clipMotion then
            local final = root.CFrame.LookVector
            local a, b = Vector3.new(initialHeading.X, 0, initialHeading.Z), Vector3.new(final.X, 0, final.Z)
            if a.Magnitude > 0.001 and b.Magnitude > 0.001 then
                result.rootTurnDegrees = math.deg(math.atan2(a:Cross(b).Y, a:Dot(b)))
            end
        end
        return result
    end)
    clone:Destroy()
    if not ok then error(report, 0) end
    return report
end

local function show()
    assert(run:IsEdit(), "Return to Studio Edit Mode to show the findings.")
    local model = resolve(workspace, options.modelPath)
    resolve(model, options.clipPath)
    local root = assert(model.PrimaryPart, "The checked model no longer has a PrimaryPart.")
    local core = game:GetService("CoreGui")
    local old = core:FindFirstChild(overlayName)
    if old and old:IsA("Folder") and old:GetAttribute("StudAsset3DOwned") then old:Destroy() end
    local folder = Instance.new("Folder")
    folder.Name = overlayName
    folder:SetAttribute("StudAsset3DOwned", true)
    local camera, focused = workspace.CurrentCamera, false
    local markerCount = 0
    for index, issue in options.issues do
        if index > 12 then break end
        local point = Vector3.new(table.unpack(issue.position))
        local dot = Instance.new("SphereHandleAdornment")
        dot.Name = issue.bodyPart .. " " .. string.format("%.2fs", issue.time)
        dot.Adornee, dot.CFrame = root, CFrame.new(root.CFrame:PointToObjectSpace(point))
        dot.Radius, dot.AlwaysOnTop, dot.ZIndex = 0.13, true, 4
        dot.Color3 = Color3.fromRGB(255, 73, 59)
        dot.Parent = folder
        markerCount += 1
        if index == 1 then
            local billboard = Instance.new("BillboardGui")
            billboard.Adornee = root
            billboard.StudsOffsetWorldSpace = point - root.Position + Vector3.new(0, 0.5, 0)
            billboard.Size = UDim2.fromOffset(184, 42)
            billboard.AlwaysOnTop = true
            billboard.Parent = folder
            local label = Instance.new("TextLabel")
            label.Size = UDim2.fromScale(1, 1)
            label.BackgroundColor3 = Color3.fromRGB(50, 23, 22)
            label.TextColor3 = Color3.fromRGB(255, 230, 221)
            label.TextSize = 13
            label.Font = Enum.Font.GothamBold
            label.Text = string.format("%s  |  %.2fs\n%s", issue.bodyPart, issue.time, issue.detail)
            label.Parent = billboard
            if camera then
                local offset = Vector3.new(2, 1.4, 4)
                camera.CFrame, camera.Focus = CFrame.lookAt(point + offset, point), CFrame.new(point)
                focused = true
            end
        end
    end
    if markerCount > 0 then folder.Parent = core else folder:Destroy() end
    return {markers = markerCount, focused = focused}
end

local function result(ok, data)
    return if ok then data else {status = "INVALID", reason = tostring(data)}
end

if motionStage == "play" then
    local job = options.job
    _G[results] = {job = job}
    task.defer(function()
        local report = result(pcall(play))
        local state = _G[results]
        if state and state.job == job then state.report = report end
    end)
    return http:JSONEncode({status = "STARTED"})
end

return http:JSONEncode(result(pcall(if motionStage == "prepare" then prepare else show)))
