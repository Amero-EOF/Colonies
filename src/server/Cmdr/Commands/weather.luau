--!strict

return {
	Name = "weather",
	Description = "Forces the server-wide weather now (until the next morning's roll), or shows it, for testing.",
	Group = "Testing",
	Args = {
		{
			Type = "weather",
			Name = "Weather",
			Description = "Clear, Rain, Drought, Snow, Storm (brings the Stormboat), SolarWind or status.",
		},
	},
}
