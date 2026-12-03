--!strict

const ServerScriptService = game:GetService("ServerScriptService")

const WeatherController = require(ServerScriptService.Server.Systems.Weather.WeatherController)

return function(_context: any, weather: string): string
	if weather == "status" then
		return WeatherController.Describe()
	end
	local _, message = WeatherController.Set(weather)
	return `{message}\n{WeatherController.Describe()}`
end
