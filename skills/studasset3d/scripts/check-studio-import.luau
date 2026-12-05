local AssetService = game:GetService("AssetService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local ServerStorage = game:GetService("ServerStorage")

local baseline = HttpService:JSONDecode(baselineJson)
local distanceTolerance = 0.02
local colorTolerance = 1
local seamTolerance = 0.001
local motionTolerance = 0.0001

local function vector(values)
	return Vector3.new(values[1], values[2], values[3])
end

local function closeVector(actual, expected)
	local delta = actual - expected
	return math.max(math.abs(delta.X), math.abs(delta.Y), math.abs(delta.Z)) <= distanceTolerance
end

local function findModel(name)
	local model
	for _, item in workspace:GetDescendants() do
		if item:IsA("Model") and item.Name == name then
			assert(not model, "More than one Workspace model is named " .. name)
			model = item
		end
	end
	assert(model, "No Workspace model named " .. name)
	return model
end

local function boundsInPivot(part, pivot)
	local half = part.Size / 2
	local low = Vector3.new(math.huge, math.huge, math.huge)
	local high = -low
	for _, x in {-1, 1} do
		for _, y in {-1, 1} do
			for _, z in {-1, 1} do
				local corner = Vector3.new(x * half.X, y * half.Y, z * half.Z)
				local point = pivot:PointToObjectSpace(part.CFrame:PointToWorldSpace(corner))
				low = Vector3.new(math.min(low.X, point.X), math.min(low.Y, point.Y), math.min(low.Z, point.Z))
				high = Vector3.new(math.max(high.X, point.X), math.max(high.Y, point.Y), math.max(high.Z, point.Z))
			end
		end
	end
	return low, high
end

local function colorsMatch(first, second)
	for offset = 1, 5, 2 do
		local a = tonumber(first:sub(offset, offset + 1), 16)
		local b = tonumber(second:sub(offset, offset + 1), 16)
		if math.abs(a - b) > colorTolerance then
			return false
		end
	end
	return true
end

local function paletteContains(palette, target)
	for _, color in palette do
		if colorsMatch(color, target) then
			return true
		end
	end
	return false
end

local function inspectPalette(part)
	local opened, mesh = pcall(AssetService.CreateEditableMeshAsync, AssetService, part.MeshContent)
	if not opened or not mesh then
		return "UNVERIFIED", "Cannot read mesh colors: " .. tostring(mesh)
	end

	local read, result = pcall(function()
		local seen = {}
		local palette = {}
		for _, id in mesh:GetColors() do
			local hex = mesh:GetColor(id):ToHex()
			if not seen[hex] then
				seen[hex] = true
				table.insert(palette, hex)
			end
		end
		table.sort(palette)
		return palette
	end)
	mesh:Destroy()
	if not read then
		return "UNVERIFIED", tostring(result)
	end
	return "PASS", result
end

local function comparePalette(part, expected)
	local status, actual = inspectPalette(part)
	if status ~= "PASS" then
		return status, actual
	end
	local missing = {}
	for _, color in ipairs(expected) do
		if not paletteContains(actual, color) then
			table.insert(missing, color)
		end
	end
	local extra = {}
	for _, color in actual do
		if not paletteContains(expected, color) then
			table.insert(extra, color)
		end
	end
	if #missing > 0 or #extra > 0 then
		return "FAIL", "missing [" .. table.concat(missing, ", ") .. "], unexpected [" .. table.concat(extra, ", ") .. "]"
	end
	return "PASS", table.concat(actual, ", ")
end

local function matchSkeleton(model)
	local existing = {}
	for _, item in model:GetDescendants() do
		if item:IsA("Bone") then
			local parentName = if item.Parent:IsA("Bone") then item.Parent.Name else ""
			assert(existing[item.Name] == nil or existing[item.Name] == parentName, "Conflicting bone parents for " .. item.Name)
			existing[item.Name] = parentName
		end
	end
	for _, bone in ipairs(baseline.bones) do
		assert(existing[bone.name] == bone.parent, "Missing bone or wrong parent for " .. bone.name)
		existing[bone.name] = nil
	end
	assert(next(existing) == nil, "Unexpected bone " .. tostring(next(existing)))
	return "PASS", tostring(#baseline.bones) .. " bones with matching parents"
end

local function localClip(model, name)
	local saves = ServerStorage:FindFirstChild("RBX_ANIMSAVES")
	local folder = saves and saves:FindFirstChild(model.Name)
	local clip = folder and folder:FindFirstChild(name)
	assert(clip and clip:IsA("KeyframeSequence"), "Missing local KeyframeSequence " .. name .. " under ServerStorage/RBX_ANIMSAVES/" .. model.Name)
	return clip
end

local function poseMap(keyframe)
	local poses = {}
	for _, pose in keyframe:GetDescendants() do
		if pose:IsA("Pose") then
			local path = {pose.Name}
			local parent = pose.Parent
			while parent:IsA("Pose") do
				table.insert(path, 1, parent.Name)
				parent = parent.Parent
			end
			local key = HttpService:JSONEncode(path)
			assert(not poses[key], "Duplicate pose path " .. key)
			poses[key] = pose.CFrame
		end
	end
	return poses
end

local function inspectClip(clip, seconds)
	assert(clip.Loop, "Loop is disabled")
	local frames = clip:GetKeyframes()
	assert(#frames >= 2, "Expected at least two keyframes")
	table.sort(frames, function(a, b)
		return a.Time < b.Time
	end)
	assert(math.abs(frames[1].Time) <= seamTolerance, "First keyframe does not start at zero")
	assert(math.abs(frames[#frames].Time - seconds) <= seamTolerance, "Keyframe duration differs from Blender")
	local first = poseMap(frames[1])
	local last = poseMap(frames[#frames])
	local poseCount = 0
	for path, transform in first do
		assert(last[path], "Closing pose is missing " .. path)
		local delta = transform:ToObjectSpace(last[path])
		local _, angle = delta:ToAxisAngle()
		assert(delta.Position.Magnitude <= seamTolerance and math.abs(angle) <= seamTolerance,
			"Opening and closing poses differ for " .. path)
		last[path] = nil
		poseCount += 1
	end
	assert(poseCount > 0 and next(last) == nil, "Opening and closing pose paths differ")
	return "PASS", string.format("%.3f s, %d matching endpoint poses", seconds, poseCount)
end

local function checkPlayback(model, clip, seconds)
	local rig = assert(model:Clone(), "Model is not Archivable")
	rig.Name = model.Name .. " (QA preview)"
	local samples = {}
	for _, item in rig:GetDescendants() do
		if item:IsA("BaseScript") then
			item.Disabled = true
		elseif item:IsA("BasePart") then
			item.Anchored = true
			item.CanCollide = false
			item.CanTouch = false
			item.CanQuery = false
		elseif item:IsA("Bone") then
			table.insert(samples, item)
		end
	end
	local width = model:GetExtentsSize().X
	rig:PivotTo(model:GetPivot() * CFrame.new(width + 2, 0, 0))
	rig.Parent = workspace
	local track
	local loopConnection

	local success, result = pcall(function()
		assert(#samples > 0, "No bones to observe")
		local controller = assert(rig:FindFirstChildWhichIsA("AnimationController", true), "AnimationController missing")
		local animator = controller:FindFirstChildOfClass("Animator") or Instance.new("Animator", controller)
		local animation = Instance.new("Animation")
		animation.AnimationId = game:GetService("AnimationClipProvider"):RegisterAnimationClip(clip)
		animation.Parent = rig
		track = animator:LoadAnimation(animation)
		local looped = false
		loopConnection = track.DidLoop:Connect(function()
			looped = true
		end)
		track:Play(0)
		local loadedBy = os.clock() + 5
		while track.Length == 0 and os.clock() < loadedBy do
			RunService.Heartbeat:Wait()
		end
		assert(math.abs(track.Length - seconds) <= seamTolerance, string.format("Animator length %.3f s, expected %.3f s", track.Length, seconds))
		assert(track.IsPlaying and track.Looped, "Animator is not playing the loop")

		local initial = {}
		for _, bone in samples do
			initial[bone] = bone.Transform
		end
		local moved = false
		local finishBy = os.clock() + track.Length + 2
		while not (looped and moved) and os.clock() < finishBy do
			RunService.Heartbeat:Wait()
			for _, bone in samples do
				local delta = initial[bone]:ToObjectSpace(bone.Transform)
				local _, angle = delta:ToAxisAngle()
				if delta.Position.Magnitude > motionTolerance or math.abs(angle) > motionTolerance then
					moved = true
					break
				end
			end
		end
		assert(looped, "Animator did not emit a loop event")
		assert(moved, "No bone motion was observed")
		return string.format("%.3f s, loop event and bone motion observed", track.Length)
	end)

	if loopConnection then
		loopConnection:Disconnect()
	end
	if track then
		track:Stop(0)
	end
	rig:Destroy()
	assert(success, result)
	return "PASS", result
end

assert(RunService:IsStudio(), "Run this check in Roblox Studio")
local stage
if RunService:IsEdit() then
	stage = "EDIT"
else
	assert(RunService:IsRunning() and RunService:IsServer(), "In Play mode, run this script from the Server tab")
	assert(#baseline.clips > 0, "No loop clips are configured")
	stage = "PLAY"
end

local counts = {PASS = 0, FAIL = 0, UNVERIFIED = 0}
local function check(label, run)
	local ok, status, detail = pcall(run)
	if not ok then
		detail = status
		status = "FAIL"
	end
	counts[status] += 1
	print(string.format("STUDASSET3D_CHECK %s %s %s | %s", stage, status, label, detail))
end

local model = findModel(baseline.model)
if stage == "EDIT" then
	local parts = {}
	local meshCount = 0
	for _, item in model:GetDescendants() do
		if item:IsA("MeshPart") then
			meshCount += 1
			parts[item.Name] = parts[item.Name] or {}
			table.insert(parts[item.Name], item)
		end
	end

	check("separate meshes", function()
		assert(meshCount == #baseline.meshes, string.format("Expected %d MeshParts, found %d", #baseline.meshes, meshCount))
		for _, mesh in ipairs(baseline.meshes) do
			assert(parts[mesh.name] and #parts[mesh.name] == 1, "Expected one MeshPart named " .. mesh.name)
		end
		return "PASS", tostring(meshCount) .. " MeshParts"
	end)
	check("skeleton", function()
		return matchSkeleton(model)
	end)
	check("pivot orientation", function()
		local directions = {["-Z"] = -Vector3.zAxis, ["+Z"] = Vector3.zAxis, ["-X"] = -Vector3.xAxis, ["+X"] = Vector3.xAxis}
		local pivot = model:GetPivot()
		assert(pivot.UpVector:Dot(Vector3.yAxis) >= 0.999, "Pivot up vector does not point up")
		assert(pivot.LookVector:Dot(directions[baseline.forward]) >= 0.999, "Pivot does not face " .. baseline.forward)
		return "PASS", baseline.forward .. " forward, +Y up"
	end)

	for _, mesh in ipairs(baseline.meshes) do
		local matches = parts[mesh.name]
		if matches and #matches == 1 then
			local part = matches[1]
			check(mesh.name .. " bounds", function()
				local low, high = boundsInPivot(part, model:GetPivot())
				assert(closeVector(low, vector(mesh.min)) and closeVector(high, vector(mesh.max)),
					"Bounds relative to pivot differ: " .. tostring(low) .. " to " .. tostring(high))
				return "PASS", tostring(high - low) .. " studs (X, Y, Z)"
			end)
			check(mesh.name .. " palette", function()
				return comparePalette(part, mesh.colors)
			end)
		end
	end
end

for _, expected in ipairs(baseline.clips) do
	check(expected.name, function()
		local clip = localClip(model, expected.name)
		if stage == "EDIT" then
			return inspectClip(clip, expected.seconds)
		end
		return checkPlayback(model, clip, expected.seconds)
	end)
end

print(string.format("STUDASSET3D_CHECK %s summary | %d PASS, %d FAIL, %d UNVERIFIED",
	stage, counts.PASS, counts.FAIL, counts.UNVERIFIED))

