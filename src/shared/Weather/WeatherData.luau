--!strict

-- Shared weather contract (FROZEN: server, client and commands all read this).
-- Weather is server-wide: the server rolls one weather per in-game day at morning and
-- writes it to workspace:GetAttribute(ATTRIBUTE). Clients only read the attribute.

export type WeatherId = "Clear" | "Rain" | "Drought" | "Snow" | "Storm" | "SolarWind"
-- When a weather can be rolled: at morning (Day), at dusk (Night) or both
export type WeatherTime = "Day" | "Night" | "Both"

export type WeatherInfo = {
	Id: WeatherId,
	Name: string,
	-- Relative roll chance against the other weathers allowed at that time (rarity)
	Weight: number,
	-- Rolled at morning, dusk or both (edited by the Weather Studio plugin, tools/weather)
	Time: WeatherTime,
	-- Crop growth speed multiplier (0 = crops don't grow)
	Growth: number,
	-- Colonists skip sleep and keep working through the night
	WorkAtNight: boolean,
	-- The Stormboat trader visits while this weather lasts
	Stormboat: boolean,
}

const ATTRIBUTE = "Weather"

const WEATHER: { [WeatherId]: WeatherInfo } = table.freeze({
	Clear = {
		Id = "Clear",
		Name = "Clear",
		Weight = 50,
		Time = "Both",
		Growth = 1,
		WorkAtNight = false,
		Stormboat = false,
	},
	Rain = {
		Id = "Rain",
		Name = "Rain",
		Weight = 18,
		Time = "Both",
		Growth = 1.75,
		WorkAtNight = false,
		Stormboat = false,
	},
	Drought = {
		Id = "Drought",
		Name = "Drought",
		Weight = 10,
		Time = "Both",
		Growth = 0.5,
		WorkAtNight = false,
		Stormboat = false,
	},
	Snow = {
		Id = "Snow",
		Name = "Snow",
		Weight = 10,
		Time = "Both",
		Growth = 0,
		WorkAtNight = false,
		Stormboat = false,
	},
	Storm = {
		Id = "Storm",
		Name = "Storm",
		Weight = 6,
		Time = "Both",
		Growth = 4,
		WorkAtNight = false,
		Stormboat = true,
	},
	SolarWind = {
		Id = "SolarWind",
		Name = "Solar Wind",
		Weight = 6,
		Time = "Both",
		Growth = 1,
		WorkAtNight = true,
		Stormboat = false,
	},
} :: any)

const ORDER: { WeatherId } =
	table.freeze({ "Clear", "Rain", "Drought", "Snow", "Storm", "SolarWind" } :: { WeatherId })

const WEATHER_BY_ID: { [string]: WeatherInfo } = WEATHER :: any

-- Info for any value (Clear when it isn't a weather id)
local function get(id: unknown): WeatherInfo
	return (if typeof(id) == "string" then WEATHER_BY_ID[id] else nil) or WEATHER_BY_ID.Clear
end

-- Whether a weather can be rolled at morning (isNight false) or dusk (isNight true)
local function allowedAt(id: unknown, isNight: boolean): boolean
	local time = get(id).Time
	return time == "Both" or time == (if isNight then "Night" else "Day")
end

local function isWeatherId(id: unknown): boolean
	return typeof(id) == "string" and WEATHER_BY_ID[id] ~= nil
end

-- Current server-wide weather (works on server and client)
local function getCurrent(): WeatherInfo
	return get(workspace:GetAttribute(ATTRIBUTE))
end

return {
	ATTRIBUTE = ATTRIBUTE,
	WEATHER = WEATHER,
	ORDER = ORDER,
	Get = get,
	AllowedAt = allowedAt,
	IsWeatherId = isWeatherId,
	GetCurrent = getCurrent,
}
