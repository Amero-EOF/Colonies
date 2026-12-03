--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const WeatherData = require(ReplicatedStorage.Shared.Weather.WeatherData)

-- "weather": a WeatherId to force, or "status"
return function(registry: any)
	local values = (table.clone(WeatherData.ORDER) :: any) :: { string }
	table.insert(values, "status")
	registry:RegisterType("weather", registry.Cmdr.Util.MakeEnumType("Weather", values))
end
