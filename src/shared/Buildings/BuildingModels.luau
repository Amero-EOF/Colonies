--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const BuildingData = require(script.Parent.BuildingData)
const BuildingTypes = require(script.Parent.BuildingTypes)
const FarmData = require(script.Parent.Parent.Farm.FarmData)
const YardData = require(script.Parent.Parent.Yard.YardData)

type BuildingId = BuildingTypes.BuildingId

-- Studs per side of one tile. Buildings are sized in whole tiles (at least 1x1) unless special.
const TILE_SIZE = 24

type PlaceholderStyle = {
	-- Footprint in tiles
	Tiles: Vector2,
	BaseHeight: number,
	HeightPerLevel: number,
	Color: Color3,
	-- Buildings that grow: footprint in tiles per level (levels past the end use the last) and
	-- each level's LayoutOrigin (see GetLayoutOrigin)
	TilesByLevel: { Vector2 }?,
	OriginByLevel: { Vector3 }?,
}

const DEFAULT_STYLE: PlaceholderStyle = {
	Tiles = Vector2.new(1, 1),
	BaseHeight = 0,
	HeightPerLevel = 6,
	Color = Color3.fromRGB(163, 162, 165),
}

-- Placeholder looks that differ from the default grey block
const STYLES: { [string]: PlaceholderStyle } = {
	Barbershop = {
		Tiles = Vector2.new(2, 2),
		BaseHeight = 0,
		HeightPerLevel = 8,
		Color = Color3.fromRGB(170, 120, 120),
	},
	Spire = {
		Tiles = Vector2.new(1, 1),
		BaseHeight = 30,
		HeightPerLevel = 10,
		Color = Color3.fromRGB(120, 90, 200),
	},
	-- 1x1, then 2x1 growing east (+X), then 2x2 growing back (+Z); the first tile stays put
	Residence = {
		Tiles = Vector2.new(1, 1),
		BaseHeight = 0,
		HeightPerLevel = 6,
		Color = Color3.fromRGB(163, 162, 165),
		TilesByLevel = { Vector2.new(1, 1), Vector2.new(2, 1), Vector2.new(2, 2) },
		OriginByLevel = {
			Vector3.zero,
			Vector3.new(-TILE_SIZE / 2, 0, 0),
			Vector3.new(-TILE_SIZE / 2, 0, -TILE_SIZE / 2),
		},
	},
	-- 1x1, then 2x1 growing east (+X), then 3x2 growing east (+X) and back (+Z); the first tile stays put
	Warehouse = {
		Tiles = Vector2.new(1, 1),
		BaseHeight = 0,
		HeightPerLevel = 6,
		Color = Color3.fromRGB(150, 120, 90),
		TilesByLevel = { Vector2.new(1, 1), Vector2.new(2, 1), Vector2.new(3, 2) },
		OriginByLevel = {
			Vector3.new(TILE_SIZE / 2, 0, 0),
			Vector3.zero,
			Vector3.new(-TILE_SIZE / 2, 0, -TILE_SIZE / 2),
		},
	},
	-- 2x2 (48x48 studs) at every level; its pond and dock are inside the footprint
	FisherHut = {
		Tiles = Vector2.new(2, 2),
		BaseHeight = 0,
		HeightPerLevel = 6,
		Color = Color3.fromRGB(90, 120, 150),
	},
	Vault = {
		Tiles = Vector2.new(1, 1),
		BaseHeight = 0,
		HeightPerLevel = 8,
		Color = Color3.fromRGB(110, 100, 80),
	},
	-- 2x2 (48x48 studs) at every level
	Bakery = {
		Tiles = Vector2.new(2, 2),
		BaseHeight = 0,
		HeightPerLevel = 8,
		Color = Color3.fromRGB(190, 150, 100),
	},
	-- 3x3 (72x72 studs) at every level
	Hospital = {
		Tiles = Vector2.new(3, 3),
		BaseHeight = 0,
		HeightPerLevel = 8,
		Color = Color3.fromRGB(200, 200, 190),
	},
	-- 3x2 (72x48 studs) at every level
	Tavern = {
		Tiles = Vector2.new(3, 2),
		BaseHeight = 0,
		HeightPerLevel = 8,
		Color = Color3.fromRGB(150, 100, 70),
	},
	-- 2x1 (48x24 studs) at every level
	Workshop = {
		Tiles = Vector2.new(2, 1),
		BaseHeight = 0,
		HeightPerLevel = 6,
		Color = Color3.fromRGB(140, 105, 70),
	},
}

const BuildingModels = {}

BuildingModels.TILE_SIZE = TILE_SIZE

const footprints: { [string]: Vector2 } = {}

const MIN_HEIGHT = 6
const FLOOR_THICKNESS = 1
const ROOF_THICKNESS = 1
const WALL_THICKNESS = 1
const WALL_ROW_HEIGHT = 3
-- Footprints this small become a stacked pillar instead of a walled box
const PILLAR_SIZE = 12
const PILLAR_BLOCK_HEIGHT = 4
-- The placeholder's paths are static. FieldView supplies tier-dependent soil and grass.
const FIELD_PATH_HEIGHT = 0.4
const FIELD_PATH_COLOR = Color3.fromRGB(165, 135, 95)
const FIELD_MATERIAL = "Soil"

local function addPart(
	model: Model,
	name: string,
	size: Vector3,
	position: Vector3,
	color: Color3,
	material: Enum.Material
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.Color = color
	part.Material = material
	part.Size = size
	part.CFrame = CFrame.new(position)
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = model
	return part
end

-- Path disc under the tier-dependent field sections.
local function addFieldBase(model: Model)
	local base = addPart(
		model,
		"FieldBase",
		Vector3.new(FIELD_PATH_HEIGHT, FarmData.OUTER_RADIUS * 2, FarmData.OUTER_RADIUS * 2),
		Vector3.new(0, FIELD_PATH_HEIGHT / 2, 0),
		FIELD_PATH_COLOR,
		Enum.Material.Ground
	)
	base.Shape = Enum.PartType.Cylinder
	base.CFrame = CFrame.new(0, FIELD_PATH_HEIGHT / 2, 0) * CFrame.Angles(0, 0, math.pi / 2)
	base:SetAttribute("BuildMaterial", FIELD_MATERIAL)
end

-- Flat ground under a resource yard (YardData geometry): a disc of YARD_RADIUS the nodes stand
-- on. Costs no materials, like the field.
local function addYardBase(model: Model, info: YardData.YardInfo)
	local base = addPart(
		model,
		"YardBase",
		Vector3.new(YardData.GROUND_HEIGHT, YardData.YARD_RADIUS * 2, YardData.YARD_RADIUS * 2),
		Vector3.new(0, YardData.GROUND_HEIGHT / 2, 0),
		info.GroundColor,
		info.GroundMaterial
	)
	base.Shape = Enum.PartType.Cylinder
	base.CFrame = CFrame.new(0, YardData.GROUND_HEIGHT / 2, 0) * CFrame.Angles(0, 0, math.pi / 2)
	base:SetAttribute("BuildMaterial", FIELD_MATERIAL)
end

-- A placeholder made of many parts (floor, wall rows, roof) so Builders can raise it bottom-up.
-- Stone: floor, bottom wall row, pillar blocks. Wood: upper wall rows and roof.
-- Buildings with a Field component stand in the middle of a flat crop field.
local function createPlaceholder(id: BuildingId, level: number): Model
	local style = STYLES[id] or DEFAULT_STYLE
	local height = math.max(style.BaseHeight + level * style.HeightPerLevel, MIN_HEIGHT)
	local byLevel = style.TilesByLevel
	local tiles = if byLevel then byLevel[math.min(level, #byLevel)] else style.Tiles
	local width, depth = tiles.X * TILE_SIZE, tiles.Y * TILE_SIZE
	local stoneColor = style.Color:Lerp(Color3.fromRGB(120, 120, 120), 0.5)

	local model = Instance.new("Model")
	local labelPart: BasePart
	if BuildingData[id].Components.Field then
		addFieldBase(model)
	end
	local yard = BuildingData[id].Components.Yard
	local yardInfo = yard and YardData.GetInfo(yard.Kind)
	if yardInfo then
		addYardBase(model, yardInfo)
	end

	if math.max(width, depth) <= PILLAR_SIZE then
		local blocks = math.max(math.round(height / PILLAR_BLOCK_HEIGHT), 1)
		local blockHeight = height / blocks
		for i = 1, blocks do
			labelPart = addPart(
				model,
				`Block{i}`,
				Vector3.new(width, blockHeight, depth),
				Vector3.new(0, blockHeight * (i - 0.5), 0),
				style.Color,
				Enum.Material.Cobblestone
			)
		end
	else
		labelPart = addPart(
			model,
			"Floor",
			Vector3.new(width, FLOOR_THICKNESS, depth),
			Vector3.new(0, FLOOR_THICKNESS / 2, 0),
			stoneColor,
			Enum.Material.Cobblestone
		)

		local wallHeight = height - FLOOR_THICKNESS - ROOF_THICKNESS
		local rows = math.max(math.round(wallHeight / WALL_ROW_HEIGHT), 1)
		local rowHeight = wallHeight / rows
		for row = 1, rows do
			local y = FLOOR_THICKNESS + rowHeight * (row - 0.5)
			local isStone = row == 1
			local color = if isStone then stoneColor else style.Color
			local material = if isStone then Enum.Material.Cobblestone else Enum.Material.WoodPlanks
			local innerDepth = depth - WALL_THICKNESS * 2
			addPart(
				model,
				`WallN{row}`,
				Vector3.new(width, rowHeight, WALL_THICKNESS),
				Vector3.new(0, y, -(depth - WALL_THICKNESS) / 2),
				color,
				material
			)
			addPart(
				model,
				`WallS{row}`,
				Vector3.new(width, rowHeight, WALL_THICKNESS),
				Vector3.new(0, y, (depth - WALL_THICKNESS) / 2),
				color,
				material
			)
			addPart(
				model,
				`WallW{row}`,
				Vector3.new(WALL_THICKNESS, rowHeight, innerDepth),
				Vector3.new(-(width - WALL_THICKNESS) / 2, y, 0),
				color,
				material
			)
			addPart(
				model,
				`WallE{row}`,
				Vector3.new(WALL_THICKNESS, rowHeight, innerDepth),
				Vector3.new((width - WALL_THICKNESS) / 2, y, 0),
				color,
				material
			)
		end

		addPart(
			model,
			"Roof",
			Vector3.new(width, ROOF_THICKNESS, depth),
			Vector3.new(0, height - ROOF_THICKNESS / 2, 0),
			style.Color:Lerp(Color3.fromRGB(110, 70, 40), 0.6),
			Enum.Material.WoodPlanks
		)
	end

	local billboard = Instance.new("BillboardGui")
	billboard.Name = "Label"
	billboard.Size = UDim2.fromOffset(200, 50)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, height + 4 - labelPart.Position.Y, 0)
	billboard.AlwaysOnTop = true
	billboard.Parent = labelPart

	local label = Instance.new("TextLabel")
	label.Size = UDim2.fromScale(1, 1)
	label.BackgroundTransparency = 1
	label.TextScaled = true
	label.TextColor3 = Color3.new(1, 1, 1)
	label.Text = `{BuildingData[id].Name} (Lv {level})`
	label.Parent = billboard

	-- Pivot at the base centre, like the real models
	model.WorldPivot = CFrame.new()
	local origins = style.OriginByLevel
	if origins then
		model:SetAttribute("LayoutOrigin", origins[math.min(level, #origins)])
	end

	return model
end

-- Returns an unparented clone of ReplicatedStorage.BuildingModels.<Id>.Level<N>
-- (its pivot must be at the base centre; see GetLayoutOrigin for levels that grow off-centre),
-- falling back to the highest lower level that has a model, or a labelled placeholder block.
-- Level 0 draws level 1.
function BuildingModels.Create(id: BuildingId, level: number): Model
	level = math.max(level, 1)
	local folder = ReplicatedStorage:FindFirstChild("BuildingModels")
	local levels = folder and folder:FindFirstChild(id)
	-- Levels without their own model reuse the highest modelled level below them
	local template: Instance? = nil
	if levels then
		for l = level, 1, -1 do
			template = levels:FindFirstChild(`Level{l}`)
			if template then
				break
			end
		end
	end

	local model = if template and template:IsA("Model")
		then template:Clone()
		else createPlaceholder(id, level)
	-- Legacy Farmer's Hut exports merged sections in pairs. Keep the hut, paths and border,
	-- and let FieldView draw the six individual sections using the actual tier.
	if BuildingData[id].Components.Field then
		for _, group in model:GetChildren() do
			if group.Name:match("^Soil%w+ %[") or group.Name:match("^Grass%w+ %[") then
				group:Destroy()
			end
		end
	end
	model.Name = id

	return model
end

-- True when ReplicatedStorage.BuildingModels.<Id>.Level<N> exists (not a fallback or placeholder)
function BuildingModels.HasModel(id: BuildingId, level: number): boolean
	local folder = ReplicatedStorage:FindFirstChild("BuildingModels")
	local levels = folder and folder:FindFirstChild(id)
	local template = levels and levels:FindFirstChild(`Level{level}`)
	return template ~= nil and template:IsA("Model")
end

-- Whether `level` has a look of its own: a model, or a placeholder level of a growing building
function BuildingModels.HasLevel(id: BuildingId, level: number): boolean
	if BuildingModels.HasModel(id, level) then
		return true
	end
	local byLevel = (STYLES[id] or DEFAULT_STYLE).TilesByLevel
	return byLevel ~= nil and level >= 1 and level <= #byLevel
end

-- Unrotated X/Z size of the model, cached per id and level. Unbuilt sites (level 0) use level 1.
function BuildingModels.GetFootprint(id: BuildingId, level: number): Vector2
	level = math.max(level, 1)
	local key = `{id}_{level}`
	local cached = footprints[key]
	if cached then
		return cached
	end

	local model = BuildingModels.Create(id, level)
	local size = model:GetExtentsSize()
	model:Destroy()

	local footprint = Vector2.new(size.X, size.Z)
	footprints[key] = footprint
	return footprint
end

-- Levels of one building can have different base centres (a Town Hall that grows to one side).
-- A level model's optional LayoutOrigin attribute (Vector3, relative to its pivot) marks a point
-- that stays put across levels: parts shared by two levels sit at the same spot relative to it.
function BuildingModels.GetLayoutOrigin(model: Model): Vector3
	local origin = model:GetAttribute("LayoutOrigin")
	return if typeof(origin) == "Vector3" then origin else Vector3.zero
end

-- The model's layout frame: its pivot moved to LayoutOrigin. Compare parts across levels in it.
function BuildingModels.GetLayoutFrame(model: Model): CFrame
	return model:GetPivot() * CFrame.new(BuildingModels.GetLayoutOrigin(model))
end

const layoutOrigins: { [string]: Vector3 } = {}

-- Where the pivot (base centre) of level `toLevel` sits relative to the pivot of `fromLevel`, so
-- the two levels' shared parts line up. Zero when the levels share a base centre.
function BuildingModels.GetLevelOffset(id: BuildingId, fromLevel: number, toLevel: number): Vector3
	local function getOrigin(level: number): Vector3
		level = math.max(level, 1)
		local key = `{id}_{level}`
		local cached = layoutOrigins[key]
		if cached then
			return cached
		end
		local model = BuildingModels.Create(id, level)
		local origin = BuildingModels.GetLayoutOrigin(model)
		model:Destroy()
		layoutOrigins[key] = origin
		return origin
	end
	return getOrigin(fromLevel) - getOrigin(toLevel)
end

return BuildingModels
