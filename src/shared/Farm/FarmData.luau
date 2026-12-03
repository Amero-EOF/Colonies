--!strict

-- Farmer's Hut field ("fan"): the hut stands in a centre circle, ringed by 6 wedge-shaped crop plots
-- split by straight paths (spokes). All geometry is in the hut's local space: studs, pivot at the base
-- centre, front = -Z. The Blockbench model and the code both follow these numbers.

const WeatherData = require(script.Parent.Parent.Weather.WeatherData)

export type CropId = "Wheat" | "Carrot" | "Potato"

export type CropInfo = {
	Id: CropId,
	Name: string,
	-- Item the player hands over to plant it (consumed once; the crop then regrows forever)
	SeedItem: string,
	-- Item a harvest yields
	ProduceItem: string,
	-- Produce per harvest of one wedge
	Yield: number,
	-- Seconds per growth stage; stage 1 at planting, ripe (stage STAGES) after (STAGES - 1) * StageTime
	StageTime: number,
}

-- Saved per wedge in the hut's field state
export type Plot = {
	Crop: CropId?,
	-- Server time the current growth started (planted or last harvested). Weather changes rebase
	-- it (see getElapsed), so it's "when growth started" as if crops always grew at rate 1.
	PlantedAt: number?,
}

-- Growth stages before ripe (1 = sprout, 2 = growing, 3 = ripe)
const STAGES = 3
-- workspace attribute: server time the current weather's growth rate took effect. The server sets
-- it with the Weather attribute and rebases every loaded plot's PlantedAt at that moment.
const GROWTH_SINCE_ATTRIBUTE = "GrowthSince"

const CROPS: { [CropId]: CropInfo } = {
	Wheat = {
		Id = "Wheat",
		Name = "Wheat",
		SeedItem = "WheatSeeds",
		ProduceItem = "Wheat",
		Yield = 4,
		StageTime = 20,
	},
	Carrot = {
		Id = "Carrot",
		Name = "Carrot",
		SeedItem = "CarrotSeeds",
		ProduceItem = "Carrot",
		Yield = 3,
		StageTime = 25,
	},
	Potato = {
		Id = "Potato",
		Name = "Potato",
		SeedItem = "PotatoSeeds",
		ProduceItem = "Potato",
		Yield = 3,
		StageTime = 30,
	},
}

const CROP_ORDER: { CropId } = { "Wheat", "Carrot", "Potato" }

-- Whole field: a circle of this radius (footprint 2 * OUTER_RADIUS square)
const OUTER_RADIUS = 48
-- Centre circle holding the hut (hut model fits inside a 24 x 24 square)
const HUT_RADIUS = 18
-- Tilled soil runs from SOIL_INNER to SOIL_OUTER; the rings outside it are the circular path and border
const SOIL_INNER = 20
const SOIL_OUTER = 46
-- Top of the soil between ridges; crops stand on the crest of each row.
const SOIL_HEIGHT = 0.5
const ROW_HEIGHT = 0.68
const ROWS_PER_WEDGE = 8
-- Studs between plants along a row; one seed fills the whole row visually
const PLANT_SPACING = 2
-- Width of each straight path between wedges (and of the front entry path)
const PATH_WIDTH = 3
const WEDGE_COUNT = 6
-- Hut level that unlocks each wedge (index = wedge), one per level: front-left, front-right,
-- then the sides, then the back
const WEDGE_UNLOCK_LEVEL = { 1, 3, 5, 6, 4, 2 }

-- Angles are radians measured from the front (-Z) toward +X: direction = (sin a, 0, -cos a).
-- Spokes (paths) sit at 0, 60, 120 ... degrees; wedge i is centred at 30 + 60 * (i - 1) degrees.
local function getWedgeAngle(wedge: number): number
	return math.rad(30 + 60 * (wedge - 1))
end

-- Unit direction from the hut centre toward angle `a`, in hut-local space
local function getDirection(angle: number): Vector3
	return Vector3.new(math.sin(angle), 0, -math.cos(angle))
end

local function getRowRadius(row: number): number
	return SOIL_INNER + (row - 0.5) * (SOIL_OUTER - SOIL_INNER) / ROWS_PER_WEDGE
end

-- Plant positions (hut-local, y = 0) evenly along row `row` of wedge `wedge`, clear of the paths
local function getRowSpots(wedge: number, row: number): { Vector3 }
	local radius = getRowRadius(row)
	local halfSpan = math.pi / WEDGE_COUNT - math.asin((PATH_WIDTH / 2 + 1) / radius)
	local count = math.max(1, math.floor(2 * halfSpan * radius / PLANT_SPACING) + 1)
	local angle = getWedgeAngle(wedge)
	local spots = table.create(count)
	for index = 1, count do
		local t = if count == 1 then 0 else (index - 1) / (count - 1) * 2 - 1
		spots[index] = getDirection(angle + halfSpan * t) * radius
	end
	return spots
end

-- Wedges unlocked at a hut level (level 6 and above keep all 6)
local function getUnlockedWedges(level: number): { number }
	local list = {}
	for wedge, unlock in WEDGE_UNLOCK_LEVEL do
		if level >= unlock then
			table.insert(list, wedge)
		end
	end
	return list
end

local function isUnlocked(wedge: number, level: number): boolean
	local unlock = WEDGE_UNLOCK_LEVEL[wedge]
	return unlock ~= nil and level >= unlock
end

-- The growth clock (same on server and client): crops grow at the current weather's Growth rate
-- since GrowthSince, and at rate 1 before it (offline time, other servers, old saves)
local function getGrowthClock(): (number, number)
	local since = workspace:GetAttribute(GROWTH_SINCE_ATTRIBUTE)
	return (if typeof(since) == "number" then since else 0), WeatherData.GetCurrent().Growth
end

-- Growth seconds (at rate 1) a plot has had by `now`
local function getElapsed(plot: Plot, now: number): number
	local plantedAt = plot.PlantedAt
	if not plantedAt then
		return 0
	end
	local since, rate = getGrowthClock()
	if plantedAt >= since then
		return math.max(now - plantedAt, 0) * rate
	end
	return (since - plantedAt) + math.max(now - since, 0) * rate
end

-- The PlantedAt that gives `elapsed` growth seconds at `now` (inverse of getElapsed)
local function getPlantedAtFor(elapsed: number, now: number): number
	local since, rate = getGrowthClock()
	local sinceGrowth = math.max(now - since, 0) * rate
	if elapsed >= sinceGrowth or rate <= 0 then
		return since + sinceGrowth - elapsed
	end
	return now - elapsed / rate
end

-- Growth stage (0 = empty, 1..STAGES) of a plot at `now`
local function getStage(plot: Plot, now: number): number
	local crop = plot.Crop and CROPS[plot.Crop]
	if not crop or not plot.PlantedAt then
		return 0
	end
	return math.min(math.floor(getElapsed(plot, now) / crop.StageTime) + 1, STAGES)
end

local function isRipe(plot: Plot, now: number): boolean
	return getStage(plot, now) >= STAGES
end

-------- Helpers (code only; the geometry above is shared with the model) --------

-- Side of the square around the hut that colonists path around (the rest of the field is walkable)
const HUT_FOOTPRINT = 24
-- Radius of a wedge's middle, where the Farmer stands to plant and harvest
const WEDGE_MID_RADIUS = (SOIL_INNER + SOIL_OUTER) / 2
-- Looked up by plain strings (saved data, remotes); the checker widens refined CropId locals to string
const CROPS_BY_ID: { [string]: CropInfo } = CROPS :: any

-- A crop's info from any id (nil when it isn't a crop)
local function getCrop(id: unknown): CropInfo?
	return if typeof(id) == "string" then CROPS_BY_ID[id] else nil
end

local function isCropId(value: unknown): boolean
	return getCrop(value) ~= nil
end

-- Seconds from planting (or harvesting) until ripe, matching getStage
local function getGrowTime(crop: string): number
	local info = CROPS_BY_ID[crop]
	return if info then (STAGES - 1) * info.StageTime else 0
end

-- 0..1 growth toward ripe (0 while empty or not planted yet)
local function getProgress(plot: Plot, now: number): number
	local info = getCrop(plot.Crop)
	local plantedAt = plot.PlantedAt
	if not info or not plantedAt then
		return 0
	end
	return math.clamp(getElapsed(plot, now) / ((STAGES - 1) * info.StageTime), 0, 1)
end

-- Real seconds until ripe at the current growth rate (nil while empty or frozen, e.g. Snow)
local function getTimeLeft(plot: Plot, now: number): number?
	local info = getCrop(plot.Crop)
	local _, rate = getGrowthClock()
	if not info or not plot.PlantedAt or rate <= 0 then
		return nil
	end
	return math.max((STAGES - 1) * info.StageTime - getElapsed(plot, now), 0) / rate
end

-- Hut-local point on the ground in the middle of a wedge
local function getWedgeCentre(wedge: number): Vector3
	return getDirection(getWedgeAngle(wedge)) * WEDGE_MID_RADIUS
end

-- A field with every wedge empty
local function newField(): { Plot }
	local field = {}
	for wedge = 1, WEDGE_COUNT do
		field[wedge] = {}
	end
	return field
end

return {
	STAGES = STAGES,
	GROWTH_SINCE_ATTRIBUTE = GROWTH_SINCE_ATTRIBUTE,
	GetElapsed = getElapsed,
	GetPlantedAtFor = getPlantedAtFor,
	GetTimeLeft = getTimeLeft,
	CROPS = CROPS,
	CROP_ORDER = CROP_ORDER,
	OUTER_RADIUS = OUTER_RADIUS,
	HUT_RADIUS = HUT_RADIUS,
	SOIL_INNER = SOIL_INNER,
	SOIL_OUTER = SOIL_OUTER,
	SOIL_HEIGHT = SOIL_HEIGHT,
	ROW_HEIGHT = ROW_HEIGHT,
	ROWS_PER_WEDGE = ROWS_PER_WEDGE,
	PLANT_SPACING = PLANT_SPACING,
	GetRowRadius = getRowRadius,
	GetRowSpots = getRowSpots,
	PATH_WIDTH = PATH_WIDTH,
	WEDGE_COUNT = WEDGE_COUNT,
	WEDGE_UNLOCK_LEVEL = WEDGE_UNLOCK_LEVEL,
	GetWedgeAngle = getWedgeAngle,
	GetDirection = getDirection,
	GetUnlockedWedges = getUnlockedWedges,
	IsUnlocked = isUnlocked,
	GetStage = getStage,
	IsRipe = isRipe,
	HUT_FOOTPRINT = HUT_FOOTPRINT,
	WEDGE_MID_RADIUS = WEDGE_MID_RADIUS,
	GetCrop = getCrop,
	IsCropId = isCropId,
	GetGrowTime = getGrowTime,
	GetProgress = getProgress,
	GetWedgeCentre = getWedgeCentre,
	NewField = newField,
}
