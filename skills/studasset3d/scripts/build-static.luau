local function isGridVector(vector)
	return typeof(vector) == "Vector3"
		and math.abs(vector.X) <= 1e6 and vector.X % 1 == 0
		and math.abs(vector.Y) <= 1e6 and vector.Y % 1 == 0
		and math.abs(vector.Z) <= 1e6 and vector.Z % 1 == 0
end

local function buildStaticModel(spec)
	assert(type(spec) == "table", "Expected a model spec")
	assert(type(spec.name) == "string" and spec.name:match("%S"), "Expected a model name")
	assert(type(spec.cell) == "number" and spec.cell >= 0.05 and spec.cell <= 2048, "Invalid grid size")
	assert(type(spec.blocks) == "table" and #spec.blocks > 0, "Expected a nonempty block array")

	local blockCount = 0
	local usedNames = {}
	for index, block in pairs(spec.blocks) do
		assert(type(index) == "number" and index % 1 == 0 and index >= 1 and index <= #spec.blocks,
			"Blocks must form a dense array")
		blockCount += 1
		assert(type(block) == "table", "Expected a block record")
		assert(type(block.name) == "string" and block.name:match("%S"), "Expected a block name")
		assert(not usedNames[block.name], "Duplicate block name: " .. block.name)
		usedNames[block.name] = true
		assert(isGridVector(block.min) and isGridVector(block.size), "Block coordinates must use integer cells")
		local size = block.size * spec.cell
		assert(size.X >= 0.05 and size.Y >= 0.05 and size.Z >= 0.05
			and size.X <= 2048 and size.Y <= 2048 and size.Z <= 2048, "Invalid block size: " .. block.name)
		assert(typeof(block.color) == "Color3", "Expected a Color3: " .. block.name)
		assert(block.studs == nil or type(block.studs) == "boolean" or block.studs == "all", "Invalid studs setting: " .. block.name)
		assert(block.collide == nil or type(block.collide) == "boolean", "Invalid collision setting: " .. block.name)
	end
	assert(blockCount == #spec.blocks, "Blocks must form a dense array")

	local model = Instance.new("Model")
	model.Name = spec.name
	for _, block in ipairs(spec.blocks) do
		local part = Instance.new("Part")
		part.Name = block.name
		part.Shape = Enum.PartType.Block
		part.Size = block.size * spec.cell
		part.CFrame = CFrame.new((block.min + block.size / 2) * spec.cell)
		part.Color = block.color
		part.Material = Enum.Material.Plastic
		part.TopSurface = if block.studs == false then Enum.SurfaceType.Smooth else Enum.SurfaceType.Studs
		local sideSurface = if block.studs == "all" then Enum.SurfaceType.Studs else Enum.SurfaceType.Smooth
		part.BottomSurface = sideSurface
		part.FrontSurface = sideSurface
		part.BackSurface = sideSurface
		part.LeftSurface = sideSurface
		part.RightSurface = sideSurface
		part.CanCollide = block.collide == true
		part.Anchored = true
		part.Parent = model
	end
	model.WorldPivot = CFrame.identity
	return model
end

return buildStaticModel
