-- Copy into a ModuleScript named AnimalRigBuilder. See references/studio-animal-rig.md.
local Rig = {}
local RunService = game:GetService("RunService")
local RIG_FOLDER = "StudAnimalRigFolder"
local plans = setmetatable({}, { __mode = "k" })
local previews = setmetatable({}, { __mode = "k" })

local hopRoles = { "body", "frontLeft", "frontRight", "hindLeft", "hindRight" }
local crabRoles = { "body", "left1", "right1", "left2", "right2", "left3", "right3", "left4", "right4" }
local presets = { Hop = hopRoles, CrabScuttle = crabRoles }
local aliases = { body = { "body", "torso", "shell" } }
for _, role in ipairs(hopRoles) do
	if role ~= "body" then
		aliases[role] = { role:lower(), role:lower() .. "paw", role:lower() .. "leg" }
	end
end
for _, role in ipairs(crabRoles) do
	if role ~= "body" then
		local side, index = string.match(role, "^(%a+)(%d)$")
		aliases[role] = { role, side .. "leg" .. index }
	end
end

local function editMode()
	assert(RunService:IsStudio() and RunService:IsEdit(), "Plan, preview and build in Studio Edit Mode")
end

local function finite(value)
	return math.abs(value) < math.huge
end

local function validVector(value)
	return typeof(value) == "Vector3" and finite(value.X) and finite(value.Y) and finite(value.Z)
end

local function validFrame(value)
	if typeof(value) ~= "CFrame" then
		return false
	end
	for _, component in ipairs({ value:GetComponents() }) do
		if not finite(component) then
			return false
		end
	end
	return true
end

local function unit(vector, label)
	assert(validVector(vector) and finite(vector.Magnitude) and vector.Magnitude > 1e-6, "Invalid " .. label)
	return vector.Unit
end

local function childGroup(source, group)
	return typeof(group) == "Instance" and group.Parent == source
		and (group:IsA("BasePart") or group:IsA("Folder") or group:IsA("Model"))
end

local function partsIn(group)
	local parts = {}
	if group:IsA("BasePart") then
		table.insert(parts, group)
	end
	for _, item in group:GetDescendants() do
		if item:IsA("BasePart") then
			table.insert(parts, item)
		end
	end
	return parts
end

local function bounds(parts, frame)
	local lower = Vector3.new(math.huge, math.huge, math.huge)
	local upper = -lower
	for _, part in ipairs(parts) do
		assert(validFrame(part.CFrame) and validVector(part.Size), "Invalid geometry at " .. part:GetFullName())
		local localFrame = frame:ToObjectSpace(part.CFrame)
		local half = part.Size * 0.5
		local right = localFrame.RightVector * half.X
		local up = localFrame.UpVector * half.Y
		local back = localFrame.LookVector * half.Z
		local extents = Vector3.new(
			math.abs(right.X) + math.abs(up.X) + math.abs(back.X),
			math.abs(right.Y) + math.abs(up.Y) + math.abs(back.Y),
			math.abs(right.Z) + math.abs(up.Z) + math.abs(back.Z)
		)
		local min = localFrame.Position - extents
		local max = localFrame.Position + extents
		lower = Vector3.new(math.min(lower.X, min.X), math.min(lower.Y, min.Y), math.min(lower.Z, min.Z))
		upper = Vector3.new(math.max(upper.X, max.X), math.max(upper.Y, max.Y), math.max(upper.Z, max.Z))
	end
	return lower, upper
end

local function validateKeys(options, accepted, label, allowBody)
	assert(type(options) == "table", label .. " must be a table")
	for key in pairs(options) do
		assert(accepted[key] and (allowBody or key ~= "body"), "Unknown " .. label .. " key: " .. tostring(key))
	end
end

local function captureSource(source, owners)
	local snapshot = {}
	local function checkJoint(joint)
		assert(joint:IsA("WeldConstraint") and joint:IsDescendantOf(source), "Unsupported or external joint: " .. joint:GetFullName())
		local owner = owners[joint.Part0]
		assert(owner and owners[joint.Part1] == owner and joint.Part0 ~= joint.Part1,
			"WeldConstraint must connect two distinct parts within one role: " .. joint:GetFullName())
	end
	for _, item in source:GetDescendants() do
		assert(item.Archivable, "Enable Archivable on " .. item:GetFullName())
		assert(not (item:IsA("BaseScript") or item:IsA("ModuleScript") or item:IsA("Humanoid")
			or item:IsA("AnimationController") or item:IsA("Animator") or item:IsA("Bone")
			or item:IsA("Constraint") or item:IsA("NoCollisionConstraint") or item:IsA("JointInstance")
			or item:IsA("BodyMover") or item:IsA("Tool")), "Unsupported or already-rigged content: " .. item:GetFullName())
		local record = { item.Parent, item.Name }
		if item:IsA("WeldConstraint") then
			checkJoint(item)
			record.part0, record.part1, record.enabled = item.Part0, item.Part1, item.Enabled
		elseif item:IsA("BasePart") then
			assert(owners[item], "BasePart needs a named group or decoration assignment: " .. item:GetFullName())
			for _, joint in item:GetJoints() do
				checkJoint(joint)
			end
			record.frame, record.size, record.pivot = item.CFrame, item.Size, item.PivotOffset
		elseif item:IsA("Model") then
			record.pivot = item:GetPivot()
		end
		snapshot[item] = record
	end
	return snapshot
end

function Rig.plan(source, preset, options)
	editMode()
	assert(typeof(source) == "Instance" and source:IsA("Model") and source:IsDescendantOf(workspace)
		and source.Archivable, "Expected an archivable source Model in Workspace")
	assert(source:GetAttribute(RIG_FOLDER) == nil, "Source already has animal rig metadata")
	local order = assert(presets[preset], "Choose Hop or CrabScuttle")
	if options == nil then
		options = {}
	end
	validateKeys(options, { roles = true, decorations = true, pivots = true, contacts = true, up = true,
		forward = true, direction = true }, "option", true)
	local allowed = {}
	for _, role in ipairs(order) do
		allowed[role] = true
	end
	for _, key in ipairs({ "roles", "pivots", "contacts", "decorations" }) do
		assert(options[key] == nil or type(options[key]) == "table", key .. " must be a table")
	end
	local overrides, pivotOverrides, contactOverrides, decorations = options.roles or {}, options.pivots or {},
		options.contacts or {}, options.decorations or {}
	validateKeys(overrides, allowed, "roles", true)
	validateKeys(pivotOverrides, allowed, "pivots", true)
	validateKeys(contactOverrides, allowed, "contacts", false)
	local direction = options.direction
	if preset == "CrabScuttle" then
		if direction == nil then
			direction = "right"
		end
		assert(direction == "left" or direction == "right", "Crab direction must be left or right")
	else
		assert(direction == nil, "direction applies to CrabScuttle")
	end

	local counts = {}
	for _, child in source:GetChildren() do
		counts[child.Name] = (counts[child.Name] or 0) + 1
	end
	local groups, branches, owners, roleParts = {}, {}, {}, {}
	local function assign(group, role)
		assert(childGroup(source, group), "Expected a direct child Model, Folder or BasePart for " .. role)
		assert(counts[group.Name] == 1, "Use a unique direct child name for " .. group.Name)
		assert(not branches[group], "Group is assigned more than once: " .. group:GetFullName())
		local parts = partsIn(group)
		assert(#parts > 0, "Group contains no BaseParts for " .. role .. ": " .. group:GetFullName())
		branches[group] = role
		for _, part in ipairs(parts) do
			owners[part] = role
		end
		return parts
	end
	for _, role in ipairs(order) do
		local group = overrides[role]
		if group == nil then
			for _, child in source:GetChildren() do
				local name = string.lower(child.Name):gsub("[%s_%-]", "")
				if childGroup(source, child) and decorations[child] == nil and table.find(aliases[role], name) then
					if group then
						error("Ambiguous " .. role .. ": " .. group.Name .. " and " .. child.Name .. "; set options.roles")
					end
					group = child
				end
			end
		end
		assert(group ~= nil, "Missing " .. role .. "; set options.roles")
		roleParts[role] = assign(group, role)
		groups[role] = group
	end
	for group, role in pairs(decorations) do
		assert(allowed[role], "Unknown decoration role: " .. tostring(role))
		assign(group, role)
	end
	local snapshot = captureSource(source, owners)
	local rootFrame = source:GetPivot()
	assert(validFrame(rootFrame), "Invalid source pivot")
	local up = unit(if options.up == nil then Vector3.yAxis else options.up, "up axis")
	local forward = unit(if options.forward == nil then -Vector3.zAxis else options.forward, "forward axis")
	assert(math.abs(up:Dot(forward)) <= 1e-5, "up and forward must be perpendicular")
	local right = forward:Cross(up).Unit
	forward = up:Cross(right).Unit
	local basis = rootFrame * CFrame.fromMatrix(Vector3.zero, right, up, -forward)
	local pivots, contacts = {}, {}
	for _, role in ipairs(order) do
		local lower, upper = bounds(roleParts[role], basis)
		local center = (lower + upper) * 0.5
		local pivotPoint = center
		if role ~= "body" then
			local contactPoint = Vector3.new(center.X, lower.Y, center.Z)
			if preset == "Hop" then
				pivotPoint = Vector3.new(center.X, upper.Y, center.Z)
			else
				local isLeft = string.sub(role, 1, 4) == "left"
				pivotPoint = Vector3.new(if isLeft then upper.X else lower.X, center.Y, center.Z)
				contactPoint = Vector3.new(if isLeft then lower.X else upper.X, lower.Y, center.Z)
			end
			local contact = contactOverrides[role]
			if contact == nil then
				contact = basis:PointToWorldSpace(contactPoint)
			end
			assert(validVector(contact), "Invalid world contact for " .. role)
			contacts[role] = contact
		end
		local pivot = pivotOverrides[role]
		if pivot == nil then
			pivot = basis * CFrame.new(pivotPoint)
		end
		assert(validFrame(pivot), "Invalid world pivot for " .. role)
		pivots[role] = pivot
	end
	local plan = table.freeze({ source = source, preset = preset, groups = table.freeze(groups),
		pivots = table.freeze(pivots), contacts = table.freeze(contacts) })
	plans[plan] = { order = order, snapshot = snapshot, owners = owners, branches = branches, sourceName = source.Name,
		rootFrame = rootFrame, up = up, forward = forward, right = right, direction = direction }
	return plan
end

local function getState(plan)
	local state = assert(plans[plan], "Use a plan returned by AnimalRigBuilder.plan")
	local source = plan.source
	assert(source:IsDescendantOf(workspace) and source.Archivable and source:GetAttribute(RIG_FOLDER) == nil
		and source.Name == state.sourceName and source:GetPivot() == state.rootFrame, "Source changed; create a fresh plan")
	local current = captureSource(source, state.owners)
	for item, record in pairs(state.snapshot) do
		local old = assert(current[item], "Source changed; create a fresh plan")
		for key, value in pairs(record) do
			assert(old[key] == value, "Source changed; create a fresh plan")
		end
		current[item] = nil
	end
	assert(next(current) == nil, "Source changed; create a fresh plan")
	return state
end

local function destination(parent, source)
	assert(typeof(parent) == "Instance" and (parent == workspace or (parent:IsA("Folder") and parent:IsDescendantOf(workspace)))
		and not parent:IsDescendantOf(source), "Destination must be Workspace or a Workspace Folder outside the source")
end

local function uniqueName(parent, base)
	local name = base
	local index = 2
	while parent:FindFirstChild(name) do
		name = base .. "_" .. index
		index += 1
	end
	return name
end

local function inert(part)
	part.CanCollide = false
	part.CanTouch = false
	part.CanQuery = false
	part.CastShadow = false
	part.Locked = true
end

local function marker(parent, name, frame, color, size)
	local part = Instance.new("Part")
	part.Name = name
	part.Shape = Enum.PartType.Ball
	part.Size = Vector3.one * size
	part.CFrame = frame
	part.Color = color
	part.Material = Enum.Material.Neon
	part.Anchored = true
	inert(part)
	part.Locked = false
	part.Parent = parent
	return part
end

function Rig.preview(plan, parent)
	editMode()
	local state = getState(plan)
	destination(parent, plan.source)
	local folder = Instance.new("Folder")
	folder.Name = uniqueName(parent, plan.source.Name .. "_RigPreview")
	folder.Archivable = false
	local handles = { pivots = {}, contacts = {} }
	for _, role in ipairs(state.order) do
		local part = marker(folder, role .. " pivot", plan.pivots[role], Color3.fromRGB(255, 185, 45), 0.24)
		handles.pivots[role] = part
		local gui = Instance.new("BillboardGui")
		gui.AlwaysOnTop = true
		gui.Size = UDim2.fromOffset(110, 22)
		gui.StudsOffsetWorldSpace = Vector3.new(0, 0.18, 0)
		gui.Parent = part
		local label = Instance.new("TextLabel")
		label.Size = UDim2.fromScale(1, 1)
		label.BackgroundTransparency = 1
		label.TextColor3 = part.Color
		label.TextStrokeTransparency = 0
		label.Text = role
		label.Parent = gui
		local contact = plan.contacts[role]
		if contact then
			handles.contacts[role] = marker(folder, role .. " contact", CFrame.new(contact), Color3.fromRGB(70, 210, 255), 0.16)
		end
	end
	folder.Parent = parent
	previews[folder] = handles
	handles.plan = plan
	return folder
end

-- Read the actual marker poses after using Studio's Move or Rotate tools.
function Rig.replanFromPreview(preview)
	editMode()
	local handles = assert(previews[preview], "Choose a preview created by AnimalRigBuilder")
	assert(preview:IsDescendantOf(workspace), "The rig preview must still be in Workspace")
	local plan = handles.plan
	local state = getState(plan)
	local pivots, contacts, decorations = {}, {}, {}
	for role, part in pairs(handles.pivots) do
		assert(part.Parent == preview, "Missing pivot marker: " .. role)
		pivots[role] = part.CFrame
	end
	for role, part in pairs(handles.contacts) do
		assert(part.Parent == preview, "Missing contact marker: " .. role)
		contacts[role] = part.Position
	end
	for branch, role in pairs(state.branches) do
		if branch ~= plan.groups[role] then
			decorations[branch] = role
		end
	end
	return Rig.plan(plan.source, plan.preset, {
		roles = plan.groups, decorations = decorations, pivots = pivots, contacts = contacts,
		up = state.up, forward = state.forward, direction = state.direction,
	})
end


local function driver(parent, name, frame, anchored)
	local part = Instance.new("Part")
	part.Name = name
	part.Size = Vector3.one * 0.2
	part.CFrame = frame
	part.Transparency = 1
	part.Anchored = anchored
	part.Massless = not anchored
	inert(part)
	part.Parent = parent
	return part
end

local function motor(parent, child, pivot)
	local joint = Instance.new("Motor6D")
	joint.Name = child.Name
	joint.Part0, joint.Part1 = parent, child
	joint.C0 = parent.CFrame:ToObjectSpace(pivot)
	joint.C1 = child.CFrame:ToObjectSpace(pivot)
	joint.Parent = child
	return joint
end

local function connectVisuals(rig, drivers, visualOwners)
	local components = {}
	local function component(part)
		local root = part
		while components[root] do
			root = components[root]
		end
		return root
	end
	for part in pairs(visualOwners) do
		part.Anchored = false
		part.CanCollide = false
		part.CanTouch = false
		part.Massless = true
	end
	-- Reuse existing welds and join each welded component to its role driver once.
	for _, joint in rig:GetDescendants() do
		if joint:IsA("WeldConstraint") and joint.Enabled then
			local a, b = component(joint.Part0), component(joint.Part1)
			if a ~= b then
				components[b] = a
			end
		end
	end
	for part, role in pairs(visualOwners) do
		if component(part) == part then
			local weld = Instance.new("WeldConstraint")
			weld.Name = "SkinWeld"
			weld.Part0, weld.Part1 = drivers[role], part
			weld.Parent = drivers[role]
		end
	end
end

function Rig.config(rig, direction)
	assert(typeof(rig) == "Instance" and rig:IsA("Model"), "Expected an animal rig Model")
	local folderName = rig:GetAttribute(RIG_FOLDER)
	local folder = type(folderName) == "string" and rig:FindFirstChild(folderName)
	assert(folder and folder:IsA("Folder"), "Missing animal rig drivers")
	local preset = folder:GetAttribute("Preset")
	local order = assert(presets[preset], "Unknown stored animal rig preset")
	local root = folder:FindFirstChild("AnimalRoot")
	assert(root and root:IsA("BasePart"), "Missing animal root")
	local config = { root = root, up = folder:GetAttribute("Up"), forward = folder:GetAttribute("Forward") }
	local isCrab = preset == "CrabScuttle"
	if isCrab then
		config.direction = if direction == nil then folder:GetAttribute("Direction") else direction
		assert(config.direction == "left" or config.direction == "right", "Crab direction must be left or right")
		config.legs = {}
	else
		assert(direction == nil, "direction applies to CrabScuttle")
		config.paws = {}
	end
	for _, role in ipairs(order) do
		local part = folder:FindFirstChild(role)
		assert(part and part:IsA("BasePart"), "Missing animal driver: " .. role)
		local joint = part:FindFirstChild(role)
		assert(joint and joint:IsA("Motor6D") and joint.Part1 == part and joint.Part0 ~= nil, "Missing motor: " .. role)
		if role == "body" then
			config.body = joint
		else
			local foot = { motor = joint, point = part:GetAttribute("Contact"), axis = part:GetAttribute("SwingAxis") }
			assert(validVector(foot.point) and validVector(foot.axis), "Missing contact or swing axis for " .. role)
			if isCrab then
				foot.phase = part:GetAttribute("Phase")
				table.insert(config.legs, foot)
			else
				config.paws[role] = foot
			end
		end
	end
	return config, preset
end

function Rig.build(plan, parent, name)
	editMode()
	local state = getState(plan)
	local source = plan.source
	destination(parent, source)
	if name == nil then
		name = source.Name .. "_" .. plan.preset .. "Rig"
	end
	assert(type(name) == "string" and name:find("%S"), "Expected a rig name")
	local rig = assert(source:Clone(), "Source clone failed")
	local ok, config = pcall(function()
		rig.Name = uniqueName(parent, name)
		local owners = {}
		for group, role in pairs(state.branches) do
			local cloneGroup = assert(rig:FindFirstChild(group.Name), "Missing cloned group: " .. group.Name)
			for _, part in ipairs(partsIn(cloneGroup)) do
				owners[part] = role
			end
		end
		local folder = Instance.new("Folder")
		folder.Name = uniqueName(rig, "AnimalRigDrivers")
		folder:SetAttribute("Preset", plan.preset)
		folder:SetAttribute("Up", state.up)
		folder:SetAttribute("Forward", state.forward)
		folder:SetAttribute("Direction", state.direction)
		folder.Parent = rig
		rig:SetAttribute(RIG_FOLDER, folder.Name)
		local root = driver(folder, "AnimalRoot", state.rootFrame, true)
		rig.PrimaryPart = root
		local drivers = {}
		for index, role in ipairs(state.order) do
			local pivot = plan.pivots[role]
			local part = driver(folder, role, pivot, false)
			drivers[role] = part
			if role == "body" then
				motor(root, part, pivot)
			else
				motor(drivers.body, part, pivot)
				local swing = if plan.preset == "Hop" then state.right else state.forward
				part:SetAttribute("SwingAxis", pivot:VectorToObjectSpace(state.rootFrame:VectorToWorldSpace(swing)))
				part:SetAttribute("Contact", part.CFrame:PointToObjectSpace(plan.contacts[role]))
				if plan.preset == "CrabScuttle" then
					local leg = index - 2
					part:SetAttribute("Phase", (math.floor(leg / 2) + leg % 2) % 2 * 0.5)
				end
			end
		end
		connectVisuals(rig, drivers, owners)
		local controller = Instance.new("AnimationController")
		controller.Name = uniqueName(rig, "AnimalAnimationController")
		controller.Parent = rig
		Instance.new("Animator").Parent = controller
		local result = Rig.config(rig)
		rig.Parent = parent
		return result
	end)
	if not ok then
		rig:Destroy()
		error(config, 0)
	end
	return rig, config
end

return Rig
