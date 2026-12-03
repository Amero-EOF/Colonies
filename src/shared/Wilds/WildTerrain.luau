--!strict

-- The shape of a wild area: rolling hills, rocky mesas with cliff sides, rivers, lakes and hills
-- along the border. Pure maths over WildAreaData so the server builds the terrain, grows nodes,
-- places arrivals and checks fishing casts from the same numbers.
-- Local x/z are studs from the area's centre; heights are studs above its floor.

const WildAreaData = require(script.Parent.WildAreaData)

type WildAreaInfo = WildAreaData.WildAreaInfo
type TerrainInfo = WildAreaData.TerrainInfo
type RiverInfo = WildAreaData.RiverInfo

-- Where a wild area sits in the world, measured from the parts in its Ground folder
export type Layout = {
	Info: WildAreaInfo,
	-- Centre of the area at floor height (top of the ground parts)
	Centre: Vector3,
	-- Half the area's size on X and Z
	Half: Vector2,
}

-- Noise offsets so each layer gets its own pattern
const HILL_SEED = 3.17
const DETAIL_SEED = 8.41
const MESA_SEED = 12.93
-- Mesa noise level where cliffs rise, and how sharply
const MESA_LEVEL = 0.22
const MESA_SHARPNESS = 0.1
-- Studs over which the land eases down to a river or lake
const BANK_WIDTH = 14
-- Studs over which the camp clearing blends back into the hills
const CAMP_BLEND = 30
-- Water is at least this deep right at the shore
const SHORE_DEPTH = 1.5
-- Step used to measure slope
const SLOPE_STEP = 2
const TAU = 2 * math.pi

const layouts: { [string]: Layout } = {}

local function smoothstep(t: number): number
	local x = math.clamp(t, 0, 1)
	return x * x * (3 - 2 * x)
end

local function lerp(a: number, b: number, t: number): number
	return a + (b - a) * t
end

local function riverCentre(river: RiverInfo, along: number): number
	return river.Offset + river.Amplitude * math.sin(along * TAU / river.Wavelength)
end

-- Studs from a point to a river's centreline (its ends are rounded)
local function riverDistance(rivers: { RiverInfo }, index: number, x: number, z: number): number
	local river = rivers[index]
	local along = if river.Axis == "X" then x else z
	local across = if river.Axis == "X" then z else x
	local start = river.Start or -math.huge
	local stop = river.Stop or math.huge

	-- A tributary runs until it reaches the centreline of the river it joins
	local joined = if river.Joins then rivers[river.Joins] else nil
	if joined and joined.Axis ~= river.Axis then
		local join = riverCentre(joined, river.Offset)
		if start < join then
			stop = math.min(stop, join)
		else
			start = math.max(start, join)
		end
	end

	local clamped = math.clamp(along, start, stop)
	local slope = river.Amplitude
		* TAU
		/ river.Wavelength
		* math.cos(clamped * TAU / river.Wavelength)
	local acrossDistance = (across - riverCentre(river, clamped)) / math.sqrt(1 + slope * slope)
	local alongDistance = along - clamped

	return math.sqrt(acrossDistance * acrossDistance + alongDistance * alongDistance)
end

local WildTerrain = {}

-- Measures the area from workspace.Wilds.<Id>.Ground; nil until its ground exists
function WildTerrain.GetLayout(info: WildAreaInfo): Layout?
	local cached = layouts[info.Id]
	if cached then
		return cached
	end

	local wilds = workspace:FindFirstChild("Wilds")
	local area = wilds and wilds:FindFirstChild(info.Id)
	local ground = area and area:FindFirstChild("Ground")
	if not ground then
		return nil
	end

	local min = Vector3.one * math.huge
	local max = -min
	for _, part in ground:GetDescendants() do
		if part:IsA("BasePart") then
			local half = part.Size / 2
			min = min:Min(part.Position - half)
			max = max:Max(part.Position + half)
		end
	end
	if min.X > max.X then
		return nil
	end

	local layout: Layout = {
		Info = info,
		Centre = Vector3.new((min.X + max.X) / 2, max.Y, (min.Z + max.Z) / 2),
		Half = Vector2.new(max.X - min.X, max.Z - min.Z) / 2,
	}
	layouts[info.Id] = layout
	return layout
end

-- Studs from a point to the nearest shore (negative in the water), and how deep the water is
-- there as a fraction of MaxDepth (0 on land)
function WildTerrain.GetWater(terrain: TerrainInfo, x: number, z: number): (number, number)
	local shore = math.huge
	local depth = 0

	for index, river in terrain.Rivers do
		local halfWidth = river.Width / 2
		local distance = riverDistance(terrain.Rivers, index, x, z)
		if distance - halfWidth < shore then
			shore = distance - halfWidth
			depth = 1 - (distance / halfWidth) ^ 2
		end
	end

	for _, lake in terrain.Lakes do
		local dx, dz = x - lake.X, z - lake.Z
		local distance = math.sqrt(dx * dx + dz * dz)
		if distance - lake.Radius < shore then
			shore = distance - lake.Radius
			depth = 1 - (distance / lake.Radius) ^ 2
		end
	end

	return shore, math.max(depth, 0)
end

-- Studs from a point to the area's border
function WildTerrain.GetEdgeDistance(layout: Layout, x: number, z: number): number
	return math.min(layout.Half.X - math.abs(x), layout.Half.Y - math.abs(z))
end

-- Ground height above the floor at a local point
function WildTerrain.GetHeight(layout: Layout, x: number, z: number): number
	local info = layout.Info
	local terrain = info.Terrain

	local hillScale = terrain.HillScale
	local hills = math.noise(x / hillScale, z / hillScale, HILL_SEED)
		+ 0.4 * math.noise(x * 2.7 / hillScale, z * 2.7 / hillScale, DETAIL_SEED)
	local height = terrain.LandHeight + terrain.HillHeight * math.clamp(0.5 + hills, 0, 1)

	local ridgeScale = terrain.RidgeScale
	local mesa = math.noise(x / ridgeScale, z / ridgeScale, MESA_SEED)
	height += terrain.RidgeHeight * smoothstep((mesa - MESA_LEVEL) / MESA_SHARPNESS)

	-- The camp is a flat clearing
	local campDistance = (Vector2.new(x, z) - info.Camp).Magnitude
	height =
		lerp(terrain.LandHeight, height, smoothstep((campDistance - info.CampRadius) / CAMP_BLEND))

	-- Rivers and lakes cut in, with banks easing down to the water
	local shore, depth = WildTerrain.GetWater(terrain, x, z)
	if shore < 0 then
		height = terrain.WaterLevel - SHORE_DEPTH - (terrain.MaxDepth - SHORE_DEPTH) * depth
	else
		height = lerp(terrain.WaterLevel + 0.5, height, smoothstep(shore / BANK_WIDTH))
	end

	-- Hills rise along the border (rivers end in them rather than running off the edge)
	local edge = math.clamp(1 - WildTerrain.GetEdgeDistance(layout, x, z) / terrain.EdgeWidth, 0, 1)
	height += terrain.EdgeHeight * edge * edge

	return height
end

-- Rise per stud of the ground at a local point
function WildTerrain.GetSlope(layout: Layout, x: number, z: number): number
	local dx = WildTerrain.GetHeight(layout, x + SLOPE_STEP, z)
		- WildTerrain.GetHeight(layout, x - SLOPE_STEP, z)
	local dz = WildTerrain.GetHeight(layout, x, z + SLOPE_STEP)
		- WildTerrain.GetHeight(layout, x, z - SLOPE_STEP)
	return math.sqrt(dx * dx + dz * dz) / (2 * SLOPE_STEP)
end

-- 0 at the camp, 1 at the far reaches; deeper means richer nodes and rarer fish
function WildTerrain.GetRichness(layout: Layout, x: number, z: number): number
	local info = layout.Info
	local farthest = 0
	for _, corner in
		{ Vector2.new(1, 1), Vector2.new(1, -1), Vector2.new(-1, 1), Vector2.new(-1, -1) }
	do
		farthest = math.max(farthest, (layout.Half * corner - info.Camp).Magnitude)
	end
	local distance = (Vector2.new(x, z) - info.Camp).Magnitude - info.CampRadius
	return math.clamp(distance / (farthest * 0.75), 0, 1)
end

function WildTerrain.ToLocal(layout: Layout, position: Vector3): Vector2
	return Vector2.new(position.X - layout.Centre.X, position.Z - layout.Centre.Z)
end

-- World position of the ground surface at a local point
function WildTerrain.ToWorld(layout: Layout, x: number, z: number): Vector3
	local centre = layout.Centre
	return Vector3.new(centre.X + x, centre.Y + WildTerrain.GetHeight(layout, x, z), centre.Z + z)
end

-- World height of the water surface
function WildTerrain.GetWaterY(layout: Layout): number
	return layout.Centre.Y + layout.Info.Terrain.WaterLevel
end

-- The wild area a world position is inside, if any
function WildTerrain.Find(position: Vector3): Layout?
	for _, info in WildAreaData.AREAS do
		local layout = WildTerrain.GetLayout(info)
		if layout then
			local point = WildTerrain.ToLocal(layout, position)
			if math.abs(point.X) <= layout.Half.X and math.abs(point.Y) <= layout.Half.Y then
				return layout
			end
		end
	end
	return nil
end

return WildTerrain
