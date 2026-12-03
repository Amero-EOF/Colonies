--!strict

const BagSizes = require(script.Parent.Parent.Inventory.BagSizes)
const ColonistData = require(script.Parent.Parent.Colonist.ColonistData)

-- Storage racks in the Warehouse model per level (1x1 tiles at level 1, 2x1 at level 2, 3x2 from level 3)
const WAREHOUSE_RACKS = { 2, 3, 5, 7, 9, 11 }
const SLOTS_PER_RACK = 6

-- Numbers for the Warehouse and its Couriers, shared so the server, models and UI agree
const LogisticsData = {
	COURIER_JOB = "Courier",
	COURIER_HUT = "CourierHut",
	WAREHOUSE = "Warehouse",
	WAREHOUSE_RACKS = WAREHOUSE_RACKS,
	SLOTS_PER_RACK = SLOTS_PER_RACK,
	COURIERS_PER_LEVEL = 2,
	-- Courier run speed = walk speed x (RUN_BASE + RUN_PER_AGILITY x Agility)
	RUN_BASE = 1.2,
	RUN_PER_AGILITY = 0.04,
	-- Huts visited per trip = 1 + Adaptability / ADAPTABILITY_PER_STOP (rounded down)
	ADAPTABILITY_PER_STOP = 4,
}

local function pick(list: { number }, level: number): number
	return if level < 1 then 0 else list[math.min(level, #list)]
end

-- Slots a Warehouse of this level adds to colony storage (0 while unbuilt)
function LogisticsData.GetWarehouseSlots(level: number): number
	return pick(WAREHOUSE_RACKS, level) * SLOTS_PER_RACK
end

-- Colony storage slots: the Town Hall's own plus the Warehouse's racks
function LogisticsData.GetStorageSlots(warehouseLevel: number): number
	return BagSizes.TownHallStorage + LogisticsData.GetWarehouseSlots(warehouseLevel)
end

-- Couriers a Warehouse of this level serves
function LogisticsData.GetMaxCouriers(warehouseLevel: number): number
	return math.max(warehouseLevel, 0) * LogisticsData.COURIERS_PER_LEVEL
end

-- A Courier's inventory: the usual pack plus one slot per level of his hut
function LogisticsData.GetPackSlots(hutLevel: number): number
	return BagSizes.ColonistPack + math.max(hutLevel, 0)
end

function LogisticsData.GetRunSpeed(skills: { [string]: number }): number
	local agility = skills.Agility or 0
	return ColonistData.WALK_SPEED
		* (LogisticsData.RUN_BASE + LogisticsData.RUN_PER_AGILITY * agility)
end

function LogisticsData.GetMaxStops(skills: { [string]: number }): number
	return 1 + (skills.Adaptability or 0) // LogisticsData.ADAPTABILITY_PER_STOP
end

return LogisticsData
