-- Copy this source into a ModuleScript. See references/animal-motion-templates.md.
local Motion = {}
local TAU = 2 * math.pi
local IDENTITY = CFrame.new()

local presets = {
	FourPawWalk = { duration = 1.0, stride = 1.0, lift = 0.20, support = 0.75, swingDegrees = 18, bodyHeight = 0.04, bodyDegrees = 3 },
	Hop = { duration = 0.75, stride = 1.3, lift = 0.42, swingDegrees = 24, bodyHeight = 0.40, bodyDegrees = 14 },
	CrabScuttle = { duration = 0.70, stride = 0.8, lift = 0.18, support = 0.60, swingDegrees = 13, bodyHeight = 0.03, bodyDegrees = 2 },
	SegmentedMove = { duration = 1.20, stride = 0.75, bendDegrees = 12, phaseLag = 0.16 },
}

local pawOrder = { "hindLeft", "frontLeft", "hindRight", "frontRight" }

-- Phase, body height, body pitch, forepaw reach/lift, hindpaw reach/lift.
local hopKeys = {
	{ 0.00, -0.20, -0.28, 0.18, 0.00, 0.14, 0.00 },
	{ 0.10, -0.35, -0.22, 0.08, 0.00, 0.04, 0.00 },
	{ 0.26, 0.12, 0.85, 0.08, 0.55, -0.12, 0.00 },
	{ 0.46, 1.00, 0.26, 0.25, 0.90, 0.02, 0.80 },
	{ 0.62, 0.51, -0.45, 0.36, 0.30, 0.25, 0.47 },
	{ 0.72, -0.04, -0.64, 0.26, 0.00, 0.35, 0.30 },
	{ 0.86, -0.16, -0.32, 0.12, 0.00, 0.28, 0.00 },
	{ 0.94, -0.23, -0.29, 0.19, 0.10, 0.20, 0.00 },
	{ 1.00, -0.20, -0.28, 0.18, 0.00, 0.14, 0.00 },
}

local function finite(value)
	return type(value) == "number" and math.abs(value) < math.huge
end

local function numberOption(config, defaults, name, min, max)
	local value = config[name]
	if value == nil then
		value = defaults[name]
	end
	assert(finite(value) and value >= min and value <= max, "Invalid option: " .. name)
	return value
end

local function validVector(vector)
	return typeof(vector) == "Vector3" and finite(vector.X) and finite(vector.Y) and finite(vector.Z)
end

local function unit(vector, name)
	assert(validVector(vector) and vector.Magnitude > 1e-6 and finite(vector.Magnitude), "Invalid axis: " .. name)
	return vector.Unit
end

local function member(instance, className, ancestor)
	return typeof(instance) == "Instance" and instance:IsA(className) and instance:IsDescendantOf(ancestor)
end

local function rigMap(rig, root)
	assert(typeof(rig) == "Instance" and rig:IsA("Model"), "Expected a Model")
	assert(member(root, "BasePart", rig), "Set config.root to a BasePart inside the rig")

	local incoming = {}
	local childNames = {}
	for _, joint in rig:GetDescendants() do
		if joint:IsA("Motor6D") and member(joint.Part0, "BasePart", rig) and member(joint.Part1, "BasePart", rig) then
			assert(not incoming[joint.Part1], "Multiple Motor6D parents for " .. joint.Part1:GetFullName())
			incoming[joint.Part1] = joint
			childNames[joint.Part0] = childNames[joint.Part0] or {}
			assert(not childNames[joint.Part0][joint.Part1.Name], "Duplicate motor child pose name: " .. joint.Part1.Name)
			childNames[joint.Part0][joint.Part1.Name] = true
		end
	end
	assert(not incoming[root], "The animation root must have no incoming Motor6D")

	local selected = {}
	local poseJoints = {}
	local restFrames = { [root] = IDENTITY }

	local function include(part, visiting)
		if restFrames[part] then
			return
		end
		assert(not visiting[part], "Motor6D hierarchy contains a cycle")
		visiting[part] = true
		local joint = assert(incoming[part], "Mapped motor is disconnected from config.root: " .. part:GetFullName())
		include(joint.Part0, visiting)
		restFrames[part] = restFrames[joint.Part0] * joint.C0 * joint.C1:Inverse()
		table.insert(poseJoints, joint)
	end

	local function map(joint)
		assert(member(joint, "Motor6D", rig) and joint.Part1 and incoming[joint.Part1] == joint, "Expected a Motor6D inside the rig with both parts assigned")
		assert(not selected[joint], "Motor6D mapped more than once: " .. joint:GetFullName())
		selected[joint] = true
		include(joint.Part1, {})
		return joint
	end

	return {
		map = map,
		root = root,
		incoming = incoming,
		poseJoints = poseJoints,
		restFrames = restFrames,
	}
end

local function basis(config)
	local up = unit(config.up or Vector3.yAxis, "up")
	local forward = unit(config.forward or -Vector3.zAxis, "forward")
	assert(math.abs(forward:Dot(up)) <= 1e-5, "config.up and config.forward must be perpendicular")
	return up, forward, forward:Cross(up).Unit
end

local function segmentSpec(config, map, up)
	assert(type(config.segments) == "table" and #config.segments >= 2, "Map at least two segments in head-to-tail order")
	local defaults = presets.SegmentedMove
	local spec = {
		segments = {},
		bend = math.rad(numberOption(config, defaults, "bendDegrees", 0, 90)),
		lag = numberOption(config, defaults, "phaseLag", 0, 1),
	}
	local lastPart = map.root
	local lastPivot = Vector3.zero
	local distance = 0
	for index, joint in ipairs(config.segments) do
		map.map(joint)
		assert(joint.Part0 == lastPart, "Segment " .. index .. " must directly follow the previous part")
		local pivot = map.restFrames[joint.Part0] * joint.C0
		local spacing = (pivot.Position - lastPivot).Magnitude
		assert(finite(spacing) and (index == 1 or spacing > 1e-6), "Successive segment pivots must be spaced apart")
		distance += spacing
		spec.segments[index] = { joint = joint, axis = pivot:VectorToObjectSpace(up), distance = distance }
		lastPivot = pivot.Position
		lastPart = joint.Part1
	end
	return spec
end

local function segmentAngle(spec, phase, index)
	return spec.bend * math.sin(TAU * (phase - (index - 1) * spec.lag))
end

local function hopPose(phase)
	for index = 2, #hopKeys do
		local nextPose = hopKeys[index]
		if phase <= nextPose[1] then
			local previous = hopKeys[index - 1]
			local alpha = (phase - previous[1]) / (nextPose[1] - previous[1])
			local result = {}
			for component = 2, #nextPose do
				result[component] = previous[component] + alpha * (nextPose[component] - previous[component])
			end
			return result
		end
	end
	error("Hop phase must be between zero and one")
end

local function stepPose(phase, support)
	if phase <= support then
		return 1 - 2 * phase / support, 0
	end
	local swing = (phase - support) / (1 - support)
	local reach = swing * swing * (3 - 2 * swing)
	return 2 * reach - 1, math.sin(math.pi * swing)
end

local function footSpec(entry, map, phase, name)
	assert(type(entry) == "table" and validVector(entry.point), "Map a Part1-local contact point for " .. name)
	local joint = map.map(entry.motor)
	return {
		joint = joint,
		axis = unit(entry.axis, name),
		localPoint = joint.C1:PointToObjectSpace(entry.point),
		restPoint = map.restFrames[joint.Part1]:PointToWorldSpace(entry.point),
		phase = phase,
	}
end

local function footSpecs(preset, config, map)
	local feet = {}
	if preset == "CrabScuttle" then
		assert(type(config.legs) == "table" and #config.legs == 8, "Map eight crab legs")
		local groups = { [0] = 0, [0.5] = 0 }
		for index, entry in ipairs(config.legs) do
			assert(type(entry) == "table" and groups[entry.phase], "Crab leg phases must be 0 or 0.5")
			feet[index] = footSpec(entry, map, entry.phase, "crab leg " .. index)
			groups[entry.phase] += 1
		end
		assert(groups[0] == 4 and groups[0.5] == 4, "Map four crab legs to each phase")
	else
		assert(type(config.paws) == "table", "Set config.paws")
		for index, name in ipairs(pawOrder) do
			local foot = footSpec(config.paws[name], map, (index - 1) / 4, name)
			foot.front = index % 2 == 0
			feet[index] = foot
		end
	end
	for _, foot in ipairs(feet) do
		local part = foot.joint.Part0
		while part ~= map.root do
			for _, otherFoot in ipairs(feet) do
				assert(otherFoot.joint.Part1 ~= part, "Mapped feet must be on separate branches")
			end
			part = map.incoming[part].Part0
		end
	end
	return feet
end

local function locomotionSampler(preset, config, map, defaults, up, forward, right, stride)
	local lift = numberOption(config, defaults, "lift", 0, math.huge)
	local swing = math.rad(numberOption(config, defaults, "swingDegrees", 0, 90))
	local bodyHeight = numberOption(config, defaults, "bodyHeight", 0, math.huge)
	local bodyAngle = math.rad(numberOption(config, defaults, "bodyDegrees", 0, 45))
	local isHop = preset == "Hop"
	local support = if isHop then 0 else numberOption(config, defaults, "support", 0.5, 0.95)
	local direction = forward
	if preset == "CrabScuttle" then
		assert(config.direction == "left" or config.direction == "right", "Set crab direction to left or right")
		direction = if config.direction == "right" then right else -right
	end

	assert(not isHop or config.body ~= nil, "Hop needs a body motor to lift the torso")
	local body = if config.body == nil then nil else map.map(config.body)
	if body then
		assert(body.Part0 == map.root, "The body motor must connect directly to config.root")
	end
	local feet = footSpecs(preset, config, map)
	if body then
		for _, foot in ipairs(feet) do
			local part = foot.joint.Part0
			while part ~= map.root and part ~= body.Part1 do
				part = map.incoming[part].Part0
			end
			assert(part == body.Part1, "Mapped feet must descend from the body motor")
		end
	end

	local events = {}
	if isHop then
		for _, key in ipairs(hopKeys) do
			table.insert(events, key[1])
		end
	else
		for _, foot in ipairs(feet) do
			table.insert(events, foot.phase)
			table.insert(events, (foot.phase + support) % 1)
		end
	end

	local function sample(phase)
		local transforms = {}
		local hop = if isHop then hopPose(phase) else nil
		local height = if hop then hop[2] else 0.5 + 0.5 * math.cos(2 * TAU * phase)
		local tilt = if hop then hop[3] else math.sin(TAU * phase)
		if body then
			local tiltAxis = if isHop or preset == "CrabScuttle" then right else forward
			transforms[body] = CFrame.new(body.C0:VectorToObjectSpace(up * (height * bodyHeight)))
				* CFrame.fromAxisAngle(body.C0:VectorToObjectSpace(tiltAxis), tilt * bodyAngle)
		end
		local partFrames = { [map.root] = IDENTITY }
		for _, joint in ipairs(map.poseJoints) do
			local pivot = partFrames[joint.Part0] * joint.C0
			partFrames[joint.Part1] = pivot * (transforms[joint] or IDENTITY) * joint.C1:Inverse()
		end
		for _, foot in ipairs(feet) do
			local reach, clearance
			if hop then
				local column = if foot.front then 4 else 6
				reach, clearance = hop[column], hop[column + 1]
			else
				reach, clearance = stepPose((phase - foot.phase) % 1, support)
			end
			local sweep = if hop then reach * stride else reach * stride * support * 0.5
			local signedReach = if preset == "CrabScuttle" and config.direction == "left" then -reach else reach
			local rotation = CFrame.fromAxisAngle(foot.axis, swing * signedReach)
			local pivot = partFrames[foot.joint.Part0] * foot.joint.C0
			local target = foot.restPoint + direction * sweep + up * (lift * clearance)
			local offset = pivot:PointToObjectSpace(target) - rotation:PointToWorldSpace(foot.localPoint)
			transforms[foot.joint] = CFrame.new(offset) * rotation
		end
		return transforms
	end
	return sample, direction, events
end

function Motion.build(rig, preset, config)
	assert(type(config) == "table", "Expected a motion configuration")
	local defaults = assert(presets[preset], "Unknown motion preset: " .. tostring(preset))
	local map = rigMap(rig, config.root)
	local up, forward, right = basis(config)
	local duration = numberOption(config, defaults, "duration", 0.05, 60)
	local stride = numberOption(config, defaults, "stride", 0, math.huge)
	local sampleCount = numberOption(config, { samples = 32 }, "samples", 8, 120)
	assert(sampleCount % 1 == 0, "samples must be an integer")

	local sample, direction, phases
	if preset == "SegmentedMove" then
		local spec = segmentSpec(config, map, up)
		direction, phases = forward, {}
		sample = function(phase)
			local transforms = {}
			for index, segment in ipairs(spec.segments) do
				transforms[segment.joint] = CFrame.fromAxisAngle(segment.axis, segmentAngle(spec, phase, index))
			end
			return transforms
		end
	else
		sample, direction, phases = locomotionSampler(preset, config, map, defaults, up, forward, right, stride)
	end
	for index = 0, sampleCount do
		table.insert(phases, index / sampleCount)
	end
	table.sort(phases)

	local clip = Instance.new("KeyframeSequence")
	clip.Name = if preset == "CrabScuttle" then (if config.direction == "left" then "ScuttleLeft" else "ScuttleRight") else preset
	clip.Loop = true
	clip.Priority = Enum.AnimationPriority.Movement
	local opening = sample(0)
	local previousPhase = -1
	for _, phase in ipairs(phases) do
		if phase - previousPhase > 1e-6 and (phase == 1 or phase < 1 - 1e-6) then
			local transforms = if phase == 0 or phase == 1 then opening else sample(phase)
			local key = Instance.new("Keyframe")
			key.Time = phase * duration
			key.Parent = clip
			local rootPose = Instance.new("Pose")
			rootPose.Name = map.root.Name
			rootPose.Parent = key
			local poses = { [map.root] = rootPose }
			for _, joint in ipairs(map.poseJoints) do
				local pose = Instance.new("Pose")
				pose.Name = joint.Part1.Name
				pose.CFrame = transforms[joint] or IDENTITY
				pose.EasingStyle = Enum.PoseEasingStyle.Linear
				pose.Parent = poses[joint.Part0]
				poses[joint.Part1] = pose
			end
			previousPhase = phase
		end
	end
	return clip, { duration = duration, stride = stride, speed = stride / duration, direction = direction }
end

-- Returns a reusable sampler. Runtime code owns root movement and the Transform writes.
function Motion.prepareSegmentedTurn(rig, config)
	assert(type(config) == "table", "Expected a motion configuration")
	local map = rigMap(rig, config.root)
	local up = basis(config)
	local spec = segmentSpec(config, map, up)
	return function(distance, headingAtDistance, phase)
		assert(finite(distance) and type(headingAtDistance) == "function", "Expected distance and heading callback")
		assert(phase == nil or finite(phase), "Expected a finite cycle phase")
		local heading = headingAtDistance(distance)
		assert(finite(heading), "The path callback must return a heading in radians")
		local previousHeading = heading
		local transforms = {}
		for index, segment in ipairs(spec.segments) do
			local segmentHeading = headingAtDistance(distance - segment.distance)
			assert(finite(segmentHeading), "The path callback must return a heading in radians")
			local delta = segmentHeading - previousHeading
			local bend = math.atan2(math.sin(delta), math.cos(delta))
			if phase ~= nil then
				bend += segmentAngle(spec, phase % 1, index)
			end
			transforms[segment.joint] = CFrame.fromAxisAngle(segment.axis, bend)
			previousHeading = segmentHeading
		end
		return heading, transforms
	end
end

return Motion
