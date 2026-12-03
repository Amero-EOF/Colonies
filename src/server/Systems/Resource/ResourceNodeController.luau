--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const ServerStorage = game:GetService("ServerStorage")

const ResourceData = require(ReplicatedStorage.Shared.Resources.ResourceData)
const WildAreaData = require(ReplicatedStorage.Shared.Wilds.WildAreaData)
const WildTerrain = require(ReplicatedStorage.Shared.Wilds.WildTerrain)

type NodeId = ResourceData.NodeId
type NodeInfo = ResourceData.NodeInfo
type WildAreaInfo = WildAreaData.WildAreaInfo
type NodeRule = WildAreaData.NodeRule
type Layout = WildTerrain.Layout

type PartSpec = {
	Shape: Enum.PartType,
	Size: Vector3,
	-- Height of the part's centre above the node's base
	Height: number,
	Color: Color3,
	Material: Enum.Material,
}

type Placed = {
	X: number,
	Z: number,
	Spacing: number,
}

const SEED = 1
-- Candidate spots for nodes sit on a jittered grid this many studs apart
const CANDIDATE_STEP = 6
-- Nodes never grow this close to water, or this close to the border hills (fraction of their width)
const WATER_CLEARANCE = 3
const EDGE_CLEARANCE = 0.6
-- Nodes sink this far into the ground so slopes don't leave them floating.
-- Trees already have root flare below their pivot, so they barely sink.
const SINK = 0.6
const TREE_SINK = 0.3
const TREE_IDS = { Tree = true, BigTree = true }
-- Random size of each node
const SCALE_RANGE = { Min = 0.85, Max = 1.2 }
-- Terrain is written in square chunks of this many studs (WriteVoxels has a size cap)
const CHUNK_SIZE = 256
const VOXEL = 4
-- Steepness where the ground turns to slate, then bare rock
const SLATE_SLOPE = 0.55
const ROCK_SLOPE = 0.85
-- Spatial hash cell for spacing checks
const HASH_SIZE = 16
-- Directions sampled around a spot when looking for rocky ground nearby
const ROCK_DIRECTIONS = 8

const PLACEHOLDERS: { [NodeId]: { PartSpec } } = {
	Tree = {
		{
			Shape = Enum.PartType.Block,
			Size = Vector3.new(3, 14, 3),
			Height = 7,
			Color = Color3.fromRGB(105, 64, 40),
			Material = Enum.Material.Wood,
		},
		{
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(12, 12, 12),
			Height = 16,
			Color = Color3.fromRGB(58, 125, 21),
			Material = Enum.Material.Grass,
		},
	},
	Rock = {
		{
			Shape = Enum.PartType.Block,
			Size = Vector3.new(8, 6, 8),
			Height = 3,
			Color = Color3.fromRGB(120, 120, 120),
			Material = Enum.Material.Slate,
		},
	},
	OreRock = {
		{
			Shape = Enum.PartType.Block,
			Size = Vector3.new(7, 6, 7),
			Height = 3,
			Color = Color3.fromRGB(90, 80, 75),
			Material = Enum.Material.Slate,
		},
		{
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(3, 3, 3),
			Height = 6,
			Color = Color3.fromRGB(214, 125, 48),
			Material = Enum.Material.Metal,
		},
	},
	Bush = {
		{
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(6, 6, 6),
			Height = 2.5,
			Color = Color3.fromRGB(76, 140, 50),
			Material = Enum.Material.Grass,
		},
	},
	BigTree = {
		{
			Shape = Enum.PartType.Block,
			Size = Vector3.new(6, 26, 6),
			Height = 13,
			Color = Color3.fromRGB(86, 56, 36),
			Material = Enum.Material.Wood,
		},
		{
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(22, 22, 22),
			Height = 30,
			Color = Color3.fromRGB(40, 100, 30),
			Material = Enum.Material.Grass,
		},
	},
	Boulder = {
		{
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(13, 13, 13),
			Height = 4,
			Color = Color3.fromRGB(110, 108, 104),
			Material = Enum.Material.Slate,
		},
	},
	RichOre = {
		{
			Shape = Enum.PartType.Block,
			Size = Vector3.new(9, 8, 9),
			Height = 4,
			Color = Color3.fromRGB(70, 62, 60),
			Material = Enum.Material.Basalt,
		},
		{
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(3, 3, 3),
			Height = 8,
			Color = Color3.fromRGB(255, 150, 60),
			Material = Enum.Material.Neon,
		},
		{
			Shape = Enum.PartType.Ball,
			Size = Vector3.new(2.4, 2.4, 2.4),
			Height = 5,
			Color = Color3.fromRGB(255, 150, 60),
			Material = Enum.Material.Neon,
		},
	},
	Cache = {
		{
			Shape = Enum.PartType.Block,
			Size = Vector3.new(4, 3, 3),
			Height = 1.5,
			Color = Color3.fromRGB(140, 96, 52),
			Material = Enum.Material.WoodPlanks,
		},
		{
			Shape = Enum.PartType.Block,
			Size = Vector3.new(4.2, 0.6, 3.2),
			Height = 2.6,
			Color = Color3.fromRGB(212, 170, 60),
			Material = Enum.Material.Metal,
		},
	},
}

const ResourceNodeController = {}

local nodesFolder: Folder? = nil

-- Random variant among ServerStorage.ResourceModels.<NodeId>, <NodeId>2, <NodeId>3...
local function pickTemplate(folder: Instance?, id: NodeId, rng: Random): Instance?
	if not folder then
		return nil
	end
	local variants = {}
	for _, child in folder:GetChildren() do
		if child.Name == id or child.Name:match("^" .. id .. "%d+$") then
			table.insert(variants, child)
		end
	end
	return if #variants > 0 then variants[rng:NextInteger(1, #variants)] else nil
end

-- Clone of a ResourceModels variant (pivot at its base), or a placeholder
local function createModel(id: NodeId, baseCFrame: CFrame, scale: number, rng: Random): Model
	local template = pickTemplate(ServerStorage:FindFirstChild("ResourceModels"), id, rng)

	local model: Model
	if template and template:IsA("Model") then
		model = template:Clone()
	else
		model = Instance.new("Model")
		for _, spec in PLACEHOLDERS[id] do
			local part = Instance.new("Part")
			part.Anchored = true
			part.Shape = spec.Shape
			part.Size = spec.Size
			part.Color = spec.Color
			part.Material = spec.Material
			part.CFrame = CFrame.new(0, spec.Height, 0)
			part.Parent = model
		end
		model.WorldPivot = CFrame.new()
	end

	model.Name = id
	model:SetAttribute("NodeId", id)
	model:ScaleTo(scale)
	model:PivotTo(baseCFrame)

	return model
end

-- Surface material for a column of ground
local function getMaterial(layout: Layout, x: number, z: number, height: number): Enum.Material
	local terrain = layout.Info.Terrain
	local shore = WildTerrain.GetWater(terrain, x, z)
	if shore < 0 then
		return Enum.Material.Mud
	elseif shore < 6 and height < terrain.WaterLevel + 2 then
		return Enum.Material.Sand
	end

	local slope = WildTerrain.GetSlope(layout, x, z)
	if slope > ROCK_SLOPE then
		return Enum.Material.Rock
	elseif slope > SLATE_SLOPE then
		return Enum.Material.Slate
	end
	return if math.noise(x / 40, z / 40, 4.2) > 0.15
		then Enum.Material.LeafyGrass
		else Enum.Material.Grass
end

-- Sculpts smooth terrain (hills, mesas, rivers and lakes) over the area's ground
local function buildTerrain(layout: Layout)
	local terrain = layout.Info.Terrain
	local centre = layout.Centre
	local floorY = centre.Y
	local waterY = WildTerrain.GetWaterY(layout)
	-- Tallest the land can get
	local top = floorY
		+ terrain.LandHeight
		+ terrain.HillHeight
		+ terrain.RidgeHeight
		+ terrain.EdgeHeight
		+ VOXEL
	local bottomY = math.floor(floorY / VOXEL) * VOXEL
	local layers = math.ceil((top - bottomY) / VOXEL)

	local minX = centre.X - layout.Half.X
	local minZ = centre.Z - layout.Half.Y
	for chunkX = minX, centre.X + layout.Half.X - 1, CHUNK_SIZE do
		for chunkZ = minZ, centre.Z + layout.Half.Y - 1, CHUNK_SIZE do
			local startX = math.floor(chunkX / VOXEL) * VOXEL
			local startZ = math.floor(chunkZ / VOXEL) * VOXEL
			local columnsX =
				math.ceil(math.min(CHUNK_SIZE, centre.X + layout.Half.X - startX) / VOXEL)
			local columnsZ =
				math.ceil(math.min(CHUNK_SIZE, centre.Z + layout.Half.Y - startZ) / VOXEL)

			local materials = table.create(columnsX)
			local occupancies = table.create(columnsX)
			for ix = 1, columnsX do
				local materialPlane = table.create(layers)
				local occupancyPlane = table.create(layers)
				for iy = 1, layers do
					materialPlane[iy] = table.create(columnsZ, Enum.Material.Air)
					occupancyPlane[iy] = table.create(columnsZ, 0)
				end
				materials[ix] = materialPlane
				occupancies[ix] = occupancyPlane

				local x = startX + (ix - 0.5) * VOXEL - centre.X
				for iz = 1, columnsZ do
					local z = startZ + (iz - 0.5) * VOXEL - centre.Z
					local height = WildTerrain.GetHeight(layout, x, z)
					local groundY = floorY + height
					local surface = getMaterial(layout, x, z, height)
					for iy = 1, layers do
						local y = bottomY + (iy - 1) * VOXEL
						-- Terrain renders a voxel's surface half a voxel above its occupancy fill,
						-- so offset by half a voxel to keep the visible ground on GetHeight
						local solid = math.clamp((groundY - y) / VOXEL - 0.5, 0, 1)
						if solid >= 0.5 or y >= waterY then
							if solid > 0 then
								materialPlane[iy][iz] = if groundY - y > VOXEL * 2
									then Enum.Material.Ground
									else surface
								occupancyPlane[iy][iz] = solid
							end
						else
							materialPlane[iy][iz] = Enum.Material.Water
							occupancyPlane[iy][iz] = math.clamp((waterY - y) / VOXEL, 0, 1)
						end
					end
				end
			end

			local region = Region3.new(
				Vector3.new(startX, bottomY, startZ),
				Vector3.new(
					startX + columnsX * VOXEL,
					bottomY + layers * VOXEL,
					startZ + columnsZ * VOXEL
				)
			)
			workspace.Terrain:WriteVoxels(region, VOXEL, materials, occupancies)
			task.wait()
		end
	end
end

-- 0..1 cluster strength of a node type at a local point
local function getCluster(rule: NodeRule, index: number, x: number, z: number): number
	local noise = math.noise(x / rule.ClusterScale, z / rule.ClusterScale, SEED + index * 17.3)
	return math.clamp(0.5 + noise * 1.4, 0, 1)
end

-- True when slate/rock ground lies within `radius` studs (spot itself, then two rings)
local function isNearRock(layout: Layout, x: number, z: number, radius: number): boolean
	if WildTerrain.GetSlope(layout, x, z) > SLATE_SLOPE then
		return true
	end
	for ring = 1, 2 do
		local distance = radius * ring / 2
		for i = 1, ROCK_DIRECTIONS do
			local angle = (i + ring * 0.5) / ROCK_DIRECTIONS * 2 * math.pi
			local sx, sz = x + math.cos(angle) * distance, z + math.sin(angle) * distance
			if WildTerrain.GetSlope(layout, sx, sz) > SLATE_SLOPE then
				return true
			end
		end
	end
	return false
end

local function fits(rule: NodeRule, layout: Layout, x: number, z: number, richness: number): boolean
	if rule.MinRichness and richness < rule.MinRichness then
		return false
	end

	local shore = WildTerrain.GetWater(layout.Info.Terrain, x, z)
	if shore < WATER_CLEARANCE or (rule.NearWater and shore > rule.NearWater) then
		return false
	end

	if rule.MinSlope or rule.MaxSlope then
		local slope = WildTerrain.GetSlope(layout, x, z)
		if
			(rule.MinSlope and slope < rule.MinSlope) or (rule.MaxSlope and slope > rule.MaxSlope)
		then
			return false
		end
	end

	if rule.NearRock and not isNearRock(layout, x, z, rule.NearRock) then
		return false
	end

	return true
end

-- Grows clustered nodes (groves, outcrops, ore veins, berry patches) over the area's terrain
local function generate(area: WildAreaInfo, layout: Layout, folder: Folder)
	local rng = Random.new(SEED)
	local hash: { [Vector2]: { Placed } } = {}
	local maxSpacing = 0
	for _, rule in area.Nodes do
		maxSpacing = math.max(maxSpacing, rule.Spacing)
	end
	local reach = math.ceil(maxSpacing / HASH_SIZE)

	local function isClear(x: number, z: number, spacing: number): boolean
		local cellX, cellZ = math.floor(x / HASH_SIZE), math.floor(z / HASH_SIZE)
		for dx = -reach, reach do
			for dz = -reach, reach do
				local cell: { Placed } = hash[Vector2.new(cellX + dx, cellZ + dz)] or {}
				for _, other in cell do
					local gap = (spacing + other.Spacing) / 2
					local ox, oz = other.X - x, other.Z - z
					if ox * ox + oz * oz < gap * gap then
						return false
					end
				end
			end
		end
		return true
	end

	local function place(x: number, z: number, spacing: number)
		local key = Vector2.new(math.floor(x / HASH_SIZE), math.floor(z / HASH_SIZE))
		local cell = hash[key]
		if not cell then
			cell = {}
			hash[key] = cell
		end
		table.insert(cell, { X = x, Z = z, Spacing = spacing })
	end

	local jitter = CANDIDATE_STEP / 2
	local edgeClearance = area.Terrain.EdgeWidth * EDGE_CLEARANCE
	local count = 0
	for index, rule in area.Nodes do
		for gridX = -layout.Half.X, layout.Half.X, CANDIDATE_STEP do
			for gridZ = -layout.Half.Y, layout.Half.Y, CANDIDATE_STEP do
				local x = gridX + rng:NextNumber(-jitter, jitter)
				local z = gridZ + rng:NextNumber(-jitter, jitter)
				local roll = rng:NextNumber()

				local cluster = getCluster(rule, index, x, z)
				if cluster < rule.Threshold then
					continue
				end
				-- Densest in the heart of a cluster, thinning towards its rim
				local strength =
					math.clamp((cluster - rule.Threshold) / (1 - rule.Threshold) * 2, 0, 1)
				if roll >= rule.Density * strength then
					continue
				end
				if WildTerrain.GetEdgeDistance(layout, x, z) < edgeClearance then
					continue
				end
				if (Vector2.new(x, z) - area.Camp).Magnitude < area.CampRadius then
					continue
				end

				local richness = WildTerrain.GetRichness(layout, x, z)
				if not fits(rule, layout, x, z, richness) or not isClear(x, z, rule.Spacing) then
					continue
				end

				place(x, z, rule.Spacing)
				local sink = if TREE_IDS[rule.Id] then TREE_SINK else SINK
				local base = WildTerrain.ToWorld(layout, x, z) - Vector3.new(0, sink, 0)
				local scale = rng:NextNumber(SCALE_RANGE.Min, SCALE_RANGE.Max)
				local model = createModel(
					rule.Id,
					CFrame.new(base) * CFrame.Angles(0, rng:NextNumber(0, 2 * math.pi), 0),
					scale,
					rng
				)
				model:SetAttribute("Richness", math.round(richness * 100) / 100)
				model.Parent = folder
				count += 1
			end
			-- Spread the work over frames
			task.wait()
		end
	end

	return count
end

-- Info for a node that is currently gatherable, otherwise nil
function ResourceNodeController.GetInfo(node: Instance): NodeInfo?
	if not nodesFolder or node.Parent ~= nodesFolder then
		return nil
	end

	local id = node:GetAttribute("NodeId")
	if typeof(id) ~= "string" then
		return nil
	end

	return ResourceData.NODES[id :: any]
end

-- Hides the node until its respawn time has passed
function ResourceNodeController.Deplete(node: Instance)
	local info = ResourceNodeController.GetInfo(node)
	local folder = nodesFolder
	if not info or not folder then
		return
	end

	node.Parent = nil
	task.delay(info.RespawnTime, function()
		node.Parent = folder
	end)
end

function ResourceNodeController.Start()
	if nodesFolder then
		return
	end

	local wilds = workspace:WaitForChild("Wilds")
	local folder = Instance.new("Folder")
	folder.Name = "Nodes"
	folder.Parent = wilds
	nodesFolder = folder

	for _, area in WildAreaData.AREAS do
		task.spawn(function()
			wilds:WaitForChild(area.Id):WaitForChild("Ground")
			local layout = WildTerrain.GetLayout(area)
			if not layout then
				warn(`[ResourceNodes] {area.Id} has no ground parts`)
				return
			end
			buildTerrain(layout)
			generate(area, layout, folder)
		end)
	end
end

return ResourceNodeController
