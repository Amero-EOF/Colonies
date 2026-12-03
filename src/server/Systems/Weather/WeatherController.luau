--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared
const Systems = script.Parent.Parent

const FarmData = require(Shared.Farm.FarmData)
const DayCycle = require(Shared.Time.DayCycle)
const WeatherData = require(Shared.Weather.WeatherData)
const ColonyController = require(Systems.Colony.ColonyController)
const Notifications = require(Systems.Colony.Components.Notifications)
const FarmController = require(Systems.Farm.FarmController)

type WeatherId = WeatherData.WeatherId

const TICK = 1

-- Server-wide weather: a weighted roll every in-game morning and dusk, picking only weathers whose
-- Time allows that phase (WeatherData.AllowedAt). At dusk a "Both" weather keeps going through the
-- night unless the roll lands on a Night-only weather. Written to workspace attributes (Weather +
-- FarmData's GrowthSince) that server and clients read. A forced weather (command) lasts until the
-- next morning's roll.
const WeatherController = {}

local started = false
local rolledPhase = -1
local forced = false
local random = Random.new()

-- Two phases per day: day * 2 at morning, day * 2 + 1 at dusk
local function getPhase(now: number): number
	return DayCycle.GetDay(now) * 2 + (if DayCycle.IsNight(now) then 1 else 0)
end

local function roll(isNight: boolean): WeatherId
	local total = 0
	for _, id in WeatherData.ORDER do
		if WeatherData.AllowedAt(id, isNight) then
			total += math.max(WeatherData.Get(id).Weight, 0)
		end
	end
	if total <= 0 then
		return "Clear"
	end
	local pick = random:NextNumber() * total
	for _, id in WeatherData.ORDER do
		if WeatherData.AllowedAt(id, isNight) then
			pick -= math.max(WeatherData.Get(id).Weight, 0)
			if pick < 0 then
				return (id :: any) :: WeatherId
			end
		end
	end
	return "Clear"
end

local function describeEffect(id: string): string
	local info = WeatherData.Get(id)
	if info.Stormboat then
		return "crops grow incredibly fast and the Stormboat trader is coming"
	elseif info.WorkAtNight then
		return "colonists will skip sleep and work through the night"
	elseif info.Growth <= 0 then
		return "crops won't grow today"
	elseif info.Growth > 1 then
		return "crops grow faster"
	elseif info.Growth < 1 then
		return "crops grow slower"
	end
	return "a fine day"
end

-- Switches the weather now; crop progress is rebased so it's kept across the rate change
local function apply(id: string)
	local previous = WeatherData.GetCurrent()
	local now = workspace:GetServerTimeNow()
	FarmController.RebaseGrowth(now, function()
		workspace:SetAttribute(FarmData.GROWTH_SINCE_ATTRIBUTE, now)
		workspace:SetAttribute(WeatherData.ATTRIBUTE, id)
	end)
	if previous.Id == id then
		return
	end
	local info = WeatherData.Get(id)
	for _, player in ColonyController.GetLoadedPlayers() do
		Notifications.Send(player, "ColonyEvent", `Weather: {info.Name} - {describeEffect(id)}`)
		if info.Stormboat and not previous.Stormboat then
			Notifications.Send(
				player,
				"Merchant",
				"The Stormboat trader is flying in to your Town Hall"
			)
		elseif previous.Stormboat and not info.Stormboat then
			Notifications.Send(player, "Merchant", "The Stormboat trader has flown away")
		end
	end
end

local function tick()
	local now = workspace:GetServerTimeNow()
	local phase = getPhase(now)
	if phase == rolledPhase then
		return
	end
	local firstRoll = rolledPhase < 0
	rolledPhase = phase
	local isNight = DayCycle.IsNight(now)
	if not isNight then
		forced = false
		apply(roll(false))
		return
	end
	-- Dusk: a forced weather lasts until morning
	if forced then
		return
	end
	local current = WeatherData.GetCurrent()
	local picked = roll(true)
	local keep = not firstRoll and current.Time == "Both" and WeatherData.Get(picked).Time == "Both"
	if not keep then
		apply(picked)
	end
end

-- Server time of the next roll (dusk by day, morning by night)
local function getNextRoll(now: number): number
	if DayCycle.IsNight(now) then
		return DayCycle.GetNextMorning(now)
	end
	local dayHours = DayCycle.NIGHT_START - DayCycle.NIGHT_END
	return DayCycle.GetTimeAtHours(DayCycle.GetDay(now) * 24 + dayHours)
end

-- Forces the weather now until the next morning's roll (testing). Returns ok and a message.
function WeatherController.Set(id: unknown): (boolean, string)
	if not WeatherData.IsWeatherId(id) then
		return false, `Unknown weather {tostring(id)}`
	end
	local weatherId = (id :: any) :: WeatherId
	rolledPhase = getPhase(workspace:GetServerTimeNow())
	forced = true
	apply(weatherId)
	return true, `Weather set to {WeatherData.Get(weatherId).Name} until next morning`
end

function WeatherController.Get(): WeatherId
	return WeatherData.GetCurrent().Id
end

-- e.g. "Rain (rolled): crops grow faster; growth x1.75; next roll in 412s"
function WeatherController.Describe(): string
	local info = WeatherData.GetCurrent()
	local now = workspace:GetServerTimeNow()
	local nextRoll = math.ceil(getNextRoll(now) - now)
	return `{info.Name} ({if forced then "forced" else "rolled"}): {describeEffect(info.Id)}; growth x{info.Growth}; next roll in {nextRoll}s`
end

function WeatherController.Start()
	if started then
		return
	end
	started = true

	tick()
	task.spawn(function()
		while true do
			task.wait(TICK)
			tick()
		end
	end)
end

return WeatherController
