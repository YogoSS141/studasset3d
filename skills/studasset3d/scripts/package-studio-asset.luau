-- ModuleScript for Edit Mode. Studio saves and inserts the returned Folder as .rbxm.
local HttpService = game:GetService("HttpService")
local EncodingService = game:GetService("EncodingService")
local RunService = game:GetService("RunService")

local Package = {}
local VERSION = 1
local SCHEMA = "StudAsset3DAssetPackageVersion"
local MEMBER = "StudAsset3DPackageSibling"
local DIGEST = "StudAsset3DAssetPackageDigest"
local HOSTED = "StudAsset3DAssetPackageAllowsHosted"

local basePartProperties = {
	"Size", "PivotOffset", "Color", "Material", "MaterialVariant", "Transparency",
	"Reflectance", "CastShadow", "Anchored", "CanCollide", "CanTouch", "CanQuery",
	"Massless", "RootPriority", "CollisionGroup", "CustomPhysicalProperties",
	"TopSurface", "BottomSurface", "LeftSurface", "RightSurface", "FrontSurface", "BackSurface",
}
local propertiesByClass = {
	Model = {},
	Folder = {},
	Configuration = {},
	Part = {"Shape"},
	WedgePart = {},
	CornerWedgePart = {},
	MeshPart = {"CollisionFidelity", "RenderFidelity", "DoubleSided"},
	Attachment = {"CFrame", "Visible"},
	Bone = {"CFrame"},
	Motor6D = {"C0", "C1", "Enabled"},
	Weld = {"C0", "C1", "Enabled"},
	ManualWeld = {"C0", "C1", "Enabled"},
	WeldConstraint = {"Enabled"},
	NoCollisionConstraint = {"Enabled"},
	RigidConstraint = {"Enabled"},
	AnimationController = {},
	Animator = {},
	Animation = {},
	KeyframeSequence = {"Loop", "Priority", "AuthoredHipHeight"},
	Keyframe = {"Time"},
	KeyframeMarker = {"Value"},
	Pose = {"CFrame", "Weight", "EasingDirection", "EasingStyle"},
	StringValue = {"Value"},
	IntValue = {"Value"},
	NumberValue = {"Value"},
	BoolValue = {"Value"},
	Vector3Value = {"Value"},
	CFrameValue = {"Value"},
	Color3Value = {"Value"},
	ObjectValue = {},
	BlockMesh = {"Scale", "Offset", "VertexColor"},
	CylinderMesh = {"Scale", "Offset", "VertexColor"},
	SpecialMesh = {"Scale", "Offset", "VertexColor", "MeshType"},
	Decal = {"Color3", "Transparency", "Face", "ZIndex"},
	Texture = {"Color3", "Transparency", "Face", "ZIndex", "OffsetStudsU", "OffsetStudsV",
		"StudsPerTileU", "StudsPerTileV"},
	SurfaceAppearance = {"AlphaMode", "Color"},
}
local contentByClass = {
	MeshPart = {{"MeshContent", "MeshId", "geometry"}, {"TextureContent", "TextureID", "color"}},
	SpecialMesh = {{false, "MeshId", "geometry"}, {false, "TextureId", "color"}},
	Decal = {{"TextureContent", "Texture", "decal"}},
	Texture = {{"TextureContent", "Texture", "overlay"}},
	SurfaceAppearance = {
		{"ColorMapContent", "ColorMap", "color"}, {"NormalMapContent", "NormalMap", "normal"},
		{"RoughnessMapContent", "RoughnessMap", "roughness"}, {"MetalnessMapContent", "MetalnessMap", "metallic"},
		{"EmissiveMaskContent", "EmissiveMask", "emissive"},
	},
	Animation = {{false, "AnimationId", "animation"}},
}

local function newReport()
	return {ok = true, issues = {}, hosted = {}, portability = {status = "UNVERIFIED", nativeGeometryParts = 0, components = {}}, counts = {
		instances = 0, parts = 0, attachments = 0, joints = 0, clips = 0, keyframes = 0,
	}}
end

local function issue(report, path, message)
	report.ok = false
	table.insert(report.issues, path .. ": " .. message)
end

local function checkEditMode(report)
	if RunService:IsStudio() and RunService:IsEdit() then
		return true
	end
	issue(report, "Studio", "run this workflow in Edit Mode.")
	return false
end

local function normalized(value)
	local kind = typeof(value)
	if kind == "number" then
		assert(value == value and math.abs(value) < math.huge, "non-finite number")
		-- Studio writes transform components as floats. Round off the tiny
		-- numerical differences introduced by an import pivot change.
		local rounded = math.round(value * 100000) / 100000
		return rounded == 0 and 0 or rounded
	elseif kind == "boolean" or kind == "string" then
		return value
	elseif kind == "CFrame" then
		local components = {value:GetComponents()}
		for index, component in ipairs(components) do
			components[index] = normalized(component)
		end
		return components
	elseif kind == "Vector3" then
		return {normalized(value.X), normalized(value.Y), normalized(value.Z)}
	elseif kind == "Vector2" then
		return {normalized(value.X), normalized(value.Y)}
	elseif kind == "Color3" then
		return {normalized(value.R), normalized(value.G), normalized(value.B)}
	elseif kind == "EnumItem" then
		return tostring(value)
	elseif kind == "BrickColor" then
		return value.Number
	elseif kind == "UDim" then
		return {normalized(value.Scale), value.Offset}
	elseif kind == "UDim2" then
		return {normalized(value.X), normalized(value.Y)}
	elseif kind == "Rect" then
		return {normalized(value.Min), normalized(value.Max)}
	elseif kind == "NumberRange" then
		return {normalized(value.Min), normalized(value.Max)}
	elseif kind == "ColorSequence" or kind == "NumberSequence" then
		local keys = {}
		for _, key in ipairs(value.Keypoints) do
			local row = {normalized(key.Time), normalized(key.Value)}
			if kind == "NumberSequence" then
				table.insert(row, normalized(key.Envelope))
			end
			table.insert(keys, row)
		end
		return keys
	elseif kind == "PhysicalProperties" then
		return {
			normalized(value.Density), normalized(value.Friction), normalized(value.Elasticity),
			normalized(value.FrictionWeight), normalized(value.ElasticityWeight),
		}
	elseif value == nil then
		return false
	end
	error("unsupported serialized value type " .. kind)
end

local function digestRows(rows)
	local encoded = HttpService:JSONEncode(rows)
	local digest = EncodingService:ComputeStringHash(encoded, Enum.HashAlgorithm.Sha256)
	return (string.gsub(digest, ".", function(byte)
		return string.format("%02x", string.byte(byte))
	end))
end

local function siblingKey(child)
	return child.ClassName .. ":" .. #child.Name .. ":" .. child.Name
end

local function collectPaths(root, storedIds, report)
	local paths = {[root] = "$"}
	local members = {root}
	for _, parent in ipairs(members) do
		local occurrences = {}
		local usedPaths = {}
		for _, child in ipairs(parent:GetChildren()) do
			local key = siblingKey(child)
			local occurrence = (occurrences[key] or 0) + 1
			occurrences[key] = occurrence
			local id = if storedIds then child:GetAttribute(MEMBER) or 1 else occurrence
			if type(id) ~= "number" or id < 1 or id % 1 ~= 0 then
				issue(report, child:GetFullName(), "invalid package sibling identifier.")
				id = occurrence
			end
			local path = paths[parent] .. "/" .. key .. "#" .. id
			if usedPaths[path] then
				issue(report, child:GetFullName(), "duplicate package sibling identifier.")
			end
			usedPaths[path] = true
			paths[child] = path
			table.insert(members, child)
		end
	end
	table.sort(members, function(left, right)
		return paths[left] < paths[right]
	end)
	return paths, members
end

local function uriFor(item, descriptor, report, path)
	local modern, legacy = table.unpack(descriptor)
	-- Some Studio versions omit newer Content properties. Their string
	-- equivalents are still sufficient for legacy URI-backed assets.
	if modern then
		local readable, content = pcall(function()
			return item[modern]
		end)
		if readable then
			if content.SourceType == Enum.ContentSourceType.Uri then
				return content.Uri
			elseif content.SourceType ~= Enum.ContentSourceType.None then
				issue(report, path, modern .. " has place-scoped or in-memory content.")
				return "", "PLACE_OR_IN_MEMORY"
			end
		end
	end
	local readable, uri = pcall(function()
		return item[legacy]
	end)
	return if readable then uri else ""
end

local function contentLocation(uri)
	if uri == "" then return "UNASSIGNED" end
	if string.match(uri, "^rbxasset://") then return "STUDIO_RESOURCE" end
	local lower = string.lower(uri)
	if string.match(lower, "^rbxgameasset://") then return "EXPERIENCE_LINK" end
	if string.match(lower, "^rbxassetid://") or string.match(lower, "^https?://[%w.%-]*%.roblox%.com[/:]")
		or string.match(lower, "^https?://roblox%.com[/:]") then
		return "ROBLOX_LINK"
	end
	return "EXTERNAL_URI"
end

local function addReference(row, item, name, paths, report, path, required)
	local target = item[name]
	local targetPath = target and paths[target]
	if target and not targetPath then
		issue(report, path, name .. " references " .. target:GetFullName() .. " outside the model.")
	elseif required and not target then
		issue(report, path, name .. " has no endpoint.")
	end
	table.insert(row, {name, targetPath or false})
end

local function record(item, paths, rootPivot, report, allowHosted, storedIds)
	local path = item:GetFullName()
	local row = {paths[item], item.ClassName, item.Name}
	local classProperties = propertiesByClass[item.ClassName]
	if not item.Archivable then
		issue(report, path, "Archivable is disabled.")
	end
	if not classProperties then
		issue(report, path, item.ClassName .. " is outside the supported asset classes.")
		return row
	end

	local attributes = {}
	for key, value in pairs(item:GetAttributes()) do
		if key ~= MEMBER then
			table.insert(attributes, {key, typeof(value), normalized(value)})
		elseif not storedIds then
			issue(report, path, MEMBER .. " is reserved for package metadata.")
		end
	end
	table.sort(attributes, function(left, right)
		return left[1] < right[1]
	end)
	local tags = item:GetTags()
	table.sort(tags)
	table.insert(row, attributes)
	table.insert(row, tags)

	if item:IsA("BasePart") then
		report.counts.parts += 1
		if not item:IsA("MeshPart") then report.portability.nativeGeometryParts += 1 end
		for _, name in ipairs(basePartProperties) do
			table.insert(row, {name, normalized(item[name])})
		end
		table.insert(row, {"CFrame", normalized(rootPivot:ToObjectSpace(item.CFrame))})
		if item.CollisionGroup ~= "Default" then
			issue(report, path, "collision group " .. item.CollisionGroup .. " depends on place settings.")
		end
		if item.MaterialVariant ~= "" then
			issue(report, path, "custom material variant " .. item.MaterialVariant .. " depends on the place.")
		end
	elseif item:IsA("Model") then
		table.insert(row, {"Pivot", normalized(rootPivot:ToObjectSpace(item:GetPivot()))})
		table.insert(row, {"Scale", normalized(item:GetScale())})
		addReference(row, item, "PrimaryPart", paths, report, path)
	elseif item:IsA("Attachment") then
		report.counts.attachments += 1
	elseif item:IsA("AnimationClip") then
		report.counts.clips += 1
	elseif item:IsA("Keyframe") then
		report.counts.keyframes += 1
	end

	for _, name in ipairs(classProperties) do
		table.insert(row, {name, normalized(item[name])})
	end
	if item:IsA("JointInstance") or item:IsA("WeldConstraint") or item:IsA("NoCollisionConstraint") then
		report.counts.joints += 1
		addReference(row, item, "Part0", paths, report, path, true)
		addReference(row, item, "Part1", paths, report, path, true)
	elseif item:IsA("RigidConstraint") then
		report.counts.joints += 1
		addReference(row, item, "Attachment0", paths, report, path, true)
		addReference(row, item, "Attachment1", paths, report, path, true)
	elseif item:IsA("ObjectValue") then
		addReference(row, item, "Value", paths, report, path)
	end

	for _, descriptor in ipairs(contentByClass[item.ClassName] or {}) do
		local uri, location = uriFor(item, descriptor, report, path)
		local name = descriptor[1] or descriptor[2]
		local role = descriptor[3]
		table.insert(row, {name, uri})
		location = location or contentLocation(uri)
		if location ~= "UNASSIGNED" or (item:IsA("MeshPart") and role == "geometry")
			or (item:IsA("SurfaceAppearance") and (role == "color" or role == "normal")) then
			table.insert(report.portability.components, {
				path = path, class = item.ClassName, property = name, component = role, location = location,
				uri = if uri ~= "" then uri else nil,
			})
		end
		if uri ~= "" and not string.match(uri, "^rbxasset://") then
			table.insert(report.hosted, {path = path, property = name, uri = uri})
			if not allowHosted then
				issue(report, path, name .. " needs asset access. Review the URI before allowing hosted content.")
			end
		end
	end
	return row
end

local function summarizePortability(report)
	local hasLocalContent, missingMesh = false, false
	for _, entry in ipairs(report.portability.components) do
		hasLocalContent = hasLocalContent or entry.location == "PLACE_OR_IN_MEMORY"
		missingMesh = missingMesh or (entry.class == "MeshPart" and entry.component == "geometry" and entry.location == "UNASSIGNED")
	end
	report.portability.status = if hasLocalContent then "PLACE_CONTENT_UNSUPPORTED"
		elseif #report.hosted > 0 then "LINKS_REQUIRED"
		elseif missingMesh or not report.ok then "UNVERIFIED" else "NO_EXTERNAL_LINKS"
end

local function fingerprint(model, allowHosted, storedIds)
	local report = newReport()
	if not checkEditMode(report) then
		return report
	end
	if typeof(model) ~= "Instance" or not model:IsA("Model") then
		issue(report, "Model", "choose one complete Model.")
		return report
	end
	local pivot = model:GetPivot()
	local paths, members = collectPaths(model, storedIds, report)
	local rows = {}
	report.counts.instances = #members
	for _, member in ipairs(members) do
		local ok, row = pcall(record, member, paths, pivot, report, allowHosted, storedIds)
		if ok then
			table.insert(rows, row)
		else
			issue(report, member:GetFullName(), "could not capture portable properties (" .. tostring(row) .. ").")
		end
	end
	if report.counts.parts == 0 then
		issue(report, model:GetFullName(), "the model needs at least one supported part.")
	end
	summarizePortability(report)
	if report.ok then
		report.digest = digestRows(rows)
	end
	return report
end

function Package.inspect(model, options)
	return fingerprint(model, options ~= nil and options.allowHosted == true, false)
end

-- A viewport verdict follows rendered properties and content references, independent of placement and metadata.
function Package.visualRevision(mesh)
	if mesh.MaterialVariant ~= "" then
		return nil, "Studio cannot verify the custom material variant for this visual review."
	end

	local rows, report = {}, newReport()
	local function addVisual(item, properties)
		local row = {item.ClassName}
		for _, property in ipairs(properties) do
			table.insert(row, normalized(item[property]))
		end
		for _, descriptor in ipairs(contentByClass[item.ClassName]) do
			local uri = uriFor(item, descriptor, report, item.ClassName)
			table.insert(row, uri)
		end
		table.insert(rows, row)
	end
	addVisual(mesh, {"Color", "Material", "Transparency", "Reflectance", "DoubleSided"})
	for _, item in ipairs(mesh:GetChildren()) do
		if item:IsA("SurfaceAppearance") or item:IsA("Decal") then
			addVisual(item, propertiesByClass[item.ClassName])
		end
	end
	if not report.ok then return nil, report.issues[1] end
	return digestRows(rows)
end

function Package.prepare(model, options)
	local allowHosted = options ~= nil and options.allowHosted == true
	local original = fingerprint(model, allowHosted, false)
	if not original.ok then
		return nil, original
	end
	local copy = model:Clone()
	if not copy then
		issue(original, model:GetFullName(), "could not clone the model.")
		return nil, original
	end
	local report = fingerprint(copy, allowHosted, false)
	if report.digest ~= original.digest then
		issue(report, model:GetFullName(), "clone changed the checked model data.")
	end
	if not report.ok then
		copy:Destroy()
		return nil, report
	end

	-- A file can reorder equal-name siblings. Persist their local identifiers
	-- only on the package copy, and clear them when extracting the payload.
	local members = copy:GetDescendants()
	table.insert(members, copy)
	for _, parent in ipairs(members) do
		local occurrences = {}
		for _, child in ipairs(parent:GetChildren()) do
			local key = siblingKey(child)
			local occurrence = (occurrences[key] or 0) + 1
			occurrences[key] = occurrence
			if occurrence > 1 then
				child:SetAttribute(MEMBER, occurrence)
			end
		end
	end
	local wrapper = Instance.new("Folder")
	wrapper.Name = model.Name .. " Asset Package"
	wrapper:SetAttribute(SCHEMA, VERSION)
	wrapper:SetAttribute(HOSTED, allowHosted)
	wrapper:SetAttribute(DIGEST, original.digest)
	copy.Parent = wrapper
	return wrapper, report
end

function Package.verify(wrapper)
	local report = newReport()
	if not checkEditMode(report) then
		return nil, report
	end
	if typeof(wrapper) ~= "Instance" or not wrapper:IsA("Folder")
		or wrapper:GetAttribute(SCHEMA) ~= VERSION then
		issue(report, "Package", "choose the original v1 asset package Folder.")
		return nil, report
	end
	local models = wrapper:GetChildren()
	local expectedDigest = wrapper:GetAttribute(DIGEST)
	local allowHosted = wrapper:GetAttribute(HOSTED)
	if #models ~= 1 or not models[1]:IsA("Model") or type(allowHosted) ~= "boolean"
		or type(expectedDigest) ~= "string" or #expectedDigest ~= 64
		or not string.match(expectedDigest, "^%x+$") then
		issue(report, wrapper:GetFullName(), "package metadata or its single payload model is missing.")
		return nil, report
	end
	local payload = models[1]
	report = fingerprint(payload, allowHosted, true)
	if report.ok and report.digest ~= expectedDigest then
		issue(report, wrapper:GetFullName(), "the imported model differs from its recorded fingerprint.")
	end
	return if report.ok then payload else nil, report
end

function Package.extract(wrapper)
	local payload, report = Package.verify(wrapper)
	if not payload then
		return nil, report
	end
	local copy = payload:Clone()
	local copyReport = fingerprint(copy, wrapper:GetAttribute(HOSTED), true)
	if copyReport.digest ~= report.digest then
		issue(copyReport, payload:GetFullName(), "extracting changed the checked model data.")
	end
	if not copyReport.ok then
		copy:Destroy()
		return nil, copyReport
	end
	for _, member in ipairs(copy:GetDescendants()) do
		if member:GetAttribute(MEMBER) ~= nil then
			member:SetAttribute(MEMBER, nil)
		end
	end
	return copy, report
end

return Package
