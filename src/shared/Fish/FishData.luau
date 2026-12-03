--!strict

-- What the Fisher's Hut catches. The Fisher stands at its FishSpot attachment (end of the dock,
-- facing the water), casts towards BobberSpot (on the water) and lands one fish per catch.
export type FishId = "Salmon" | "Pike" | "Bass"

export type Chance = {
	Fish: FishId,
	-- Relative weight; a level's weights add up to 100
	Weight: number,
}

-- Seconds from cast to catch
const CATCH_TIME = 12
-- Seconds to reel in and cast again
const CAST_TIME = 2
-- Fish he carries before hauling them to the hut's storage
const CARRY_LIMIT = 5
-- Hut-local fallbacks when the model has no FishSpot / BobberSpot: in front of the hut's
-- footprint (local +Z), the bobber this far ahead of him
const BOBBER_DISTANCE = 8

-- Odds per hut level (levels past the end use the last); rarer fish at higher levels
const ODDS_BY_LEVEL: { { Chance } } = {
	{
		{ Fish = "Salmon", Weight = 70 },
		{ Fish = "Pike", Weight = 25 },
		{ Fish = "Bass", Weight = 5 },
	},
	{
		{ Fish = "Salmon", Weight = 60 },
		{ Fish = "Pike", Weight = 30 },
		{ Fish = "Bass", Weight = 10 },
	},
	{
		{ Fish = "Salmon", Weight = 50 },
		{ Fish = "Pike", Weight = 35 },
		{ Fish = "Bass", Weight = 15 },
	},
}

const FISH: { FishId } = { "Salmon", "Pike", "Bass" }

const FishData = {
	CATCH_TIME = CATCH_TIME,
	CAST_TIME = CAST_TIME,
	CARRY_LIMIT = CARRY_LIMIT,
	BOBBER_DISTANCE = BOBBER_DISTANCE,
	-- Attachment names in the FisherHut level models (BuildingSpots)
	FISH_SPOT = "FishSpot",
	BOBBER_SPOT = "BobberSpot",
	-- Player attribute (set by the `fishcatch` Cmdr command) that forces the next catch
	DEBUG_ATTRIBUTE = "DebugFishCatch",
	FISH = FISH,
}

function FishData.GetOdds(level: number): { Chance }
	return ODDS_BY_LEVEL[math.clamp(level, 1, #ODDS_BY_LEVEL)]
end

function FishData.IsFish(name: string): boolean
	return table.find(FISH, name :: any) ~= nil
end

-- A fish for a hut of `level`; `roll` is in [0, 1)
function FishData.Pick(level: number, roll: number): FishId
	local odds = FishData.GetOdds(level)
	local total = 0
	for _, chance in odds do
		total += chance.Weight
	end
	local target = roll * total
	for _, chance in odds do
		target -= chance.Weight
		if target < 0 then
			return chance.Fish
		end
	end
	return odds[#odds].Fish
end

return FishData
