--!strict

return {
	Name = "instabuild",
	Aliases = { "freebuild" },
	Description = "Toggles instant, free building for you: placements and upgrades finish at once with no materials. Turning it on also finishes pending work orders.",
	Group = "Testing",
	Args = {
		{
			Type = "boolean",
			Name = "Enabled",
			Description = "On or off (omit to toggle).",
			Optional = true,
		},
	},
}
