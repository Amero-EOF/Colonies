--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared

const DayCycle = require(Shared.Time.DayCycle)

-- One item a mining trip can bring back: a random count from Min to Max, rolled with Chance
export type Yield = { Item: string, Min: number, Max: number, Chance: number }

-- Where the miner is along a trip (MineData.GetRide)
export type Phase = "Board" | "Down" | "Under" | "Up" | "Leave" | "Done"

-------- Tuning --------

-- Total trip time, including the ride, as a fraction of a full day cycle (daytime + night).
-- 0.25 = a quarter of a day. Clamped to MIN..MAX: below MIN the cart barely gets in and out,
-- above MAX a trip no longer fits in one daytime (daytime is 0.8 of the cycle).
const TRIP_FRACTION = 0.25
const MIN_TRIP_FRACTION = 0.1
const MAX_TRIP_FRACTION = 0.75

-- What one trip brings back (ItemsList item types). Each roll is scaled by the Mine's level.
const YIELDS: { Yield } = {
	{ Item = "Stone", Min = 4, Max = 8, Chance = 1 },
	{ Item = "Ore", Min = 1, Max = 3, Chance = 0.5 },
}
-- Extra share of every roll per Mine level above 1 (level 3: x1.5 at 0.25)
const LEVEL_BONUS = 0.25

-------- Cart ride (model-local, from Assets/Models/MineScripts 10_mine.js) --------

-- Movables in the Mine model (every level): the cart and its two wheel sets (Axis "X")
const CART = "Cart1"
const WHEELS = { "Cart1WheelsF", "Cart1WheelsB" }
-- The cart rests at z -4.6 on the track (x -1.5); the adit runs into the rock from z 2 to 10.5.
-- It rolls +Z this far, stopping short of the tunnel end with the whole cart inside the dark.
const RIDE_DISTANCE = 13
const WHEEL_RADIUS = 0.527
-- Where he stands in the tub, above the cart pivot (the tub floor is at 1.75, rim 3.2)
const RIDER_HEIGHT = 0.4
-- Where he climbs in: beside the cart on the yard side (+X), on the ground
const BOARD_SIDE = 2.6
-- Seconds to walk from his work spot to the cart and climb in (and back out)
const BOARD_TIME = 2
-- Seconds the cart takes to roll in or out of the adit
const RIDE_TIME = 4

const MineData = {}

MineData.CART = CART
MineData.WHEELS = WHEELS
MineData.WHEEL_RADIUS = WHEEL_RADIUS
MineData.RIDER_HEIGHT = RIDER_HEIGHT
MineData.BOARD_SIDE = BOARD_SIDE
MineData.YIELDS = YIELDS

-- Seconds from climbing in to standing back at the work spot: the stay below plus the ride
-- in and out; always long enough for both rides
function MineData.GetTripTime(): number
	local fraction = math.clamp(TRIP_FRACTION, MIN_TRIP_FRACTION, MAX_TRIP_FRACTION)
	return math.max(DayCycle.DAY_LENGTH * fraction, 2 * (BOARD_TIME + RIDE_TIME) + 1)
end

local function ease(alpha: number): number
	return alpha * alpha * (3 - 2 * alpha)
end

-- Where a trip is `elapsed` seconds in: its phase, how far the cart has rolled into the adit
-- (model-local +Z) and, while boarding or leaving, how far he is from his spot to the cart (0..1)
function MineData.GetRide(elapsed: number, total: number): (Phase, number, number)
	local downEnd = BOARD_TIME + RIDE_TIME
	local upStart = total - BOARD_TIME - RIDE_TIME
	local leaveStart = total - BOARD_TIME
	if elapsed < 0 then
		return "Board", 0, 0
	elseif elapsed < BOARD_TIME then
		return "Board", 0, elapsed / BOARD_TIME
	elseif elapsed < downEnd then
		return "Down", RIDE_DISTANCE * ease((elapsed - BOARD_TIME) / RIDE_TIME), 1
	elseif elapsed < upStart then
		return "Under", RIDE_DISTANCE, 1
	elseif elapsed < leaveStart then
		return "Up", RIDE_DISTANCE * (1 - ease((elapsed - upStart) / RIDE_TIME)), 1
	elseif elapsed < total then
		return "Leave", 0, 1 - (elapsed - leaveStart) / BOARD_TIME
	end
	return "Done", 0, 0
end

-- Rolls what one trip brings back: item type -> count (only items that came up)
function MineData.RollYields(random: Random, level: number): { [string]: number }
	local scale = 1 + math.max(level - 1, 0) * LEVEL_BONUS
	local found: { [string]: number } = {}
	for _, yield in YIELDS do
		if random:NextNumber() >= yield.Chance then
			continue
		end
		local count = math.round(random:NextInteger(yield.Min, yield.Max) * scale)
		if count > 0 then
			found[yield.Item] = (found[yield.Item] or 0) + count
		end
	end
	return found
end

return table.freeze(MineData)
