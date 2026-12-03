--!strict

const BuildingCostData = require(script.Parent.BuildingCostData)
const BuildingTypes = require(script.Parent.BuildingTypes)

type BuildingId = BuildingTypes.BuildingId

export type Cost = { [string]: number }

-- Materials for building `id` at `level` (a new building is level 1). Spire is never built.
const OVERRIDES: { [string]: (level: number) -> Cost } = {
	Spire = function()
		return {}
	end,
	BuilderHut = function(level)
		local cost: Cost = { Wood = 24 + 24 * (level - 1), Stone = 12 + 12 * (level - 1) }
		-- Tier 3 adds the brick workshop
		if level >= 3 then
			cost.BakedClay = 16 * (level - 2)
		end
		return cost
	end,
	FarmerHut = function(level)
		local cost: Cost = { Wood = 32 + 32 * (level - 1), Stone = 16 + 16 * (level - 1) }
		-- Tier 3 swaps the shingle roofs for fired clay tiles
		if level >= 3 then
			cost.BakedClay = 16 * (level - 2)
		end
		return cost
	end,
	-- The Crafting Bench is free to place (it's ready at once); its upgrades cost as usual
	Workshop = function(level)
		if level <= 1 then
			return {}
		end
		return { Wood = 32 * (level - 1), Stone = 16 * (level - 1) }
	end,
	TownHall = function(level)
		return { Wood = 48 * level, Stone = 32 * level }
	end,
}

const BuildingCosts = {}

-- Formula cost, ignoring the plugin-edited table in BuildingCostData
function BuildingCosts.GetDefault(id: BuildingId, level: number): Cost
	local override = OVERRIDES[id]
	if override then
		return override(level)
	end
	return { Wood = 32 + 32 * (level - 1), Stone = 16 + 16 * (level - 1) }
end

function BuildingCosts.Get(id: BuildingId, level: number): Cost
	local levels = BuildingCostData[id]
	local custom = levels and levels[level]
	if custom then
		return table.clone(custom)
	end
	return BuildingCosts.GetDefault(id, level)
end

return BuildingCosts
