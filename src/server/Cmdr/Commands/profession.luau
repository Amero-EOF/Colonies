--!strict

return {
	Name = "profession",
	Aliases = { "prof" },
	Description = "Learns, unlearns (no scroll needed), adds XP to or unlocks research of a profession, for testing.",
	Group = "Testing",
	Args = {
		{
			Type = "professionAction",
			Name = "Action",
			Description = "learn, unlearn, xp, research (unlocks the given research id, or a random locked one) or status.",
		},
		{
			Type = "profession",
			Name = "Profession",
			Description = "Which profession (ignored by status).",
		},
		{
			Type = "string",
			Name = "Value",
			Description = "xp: the amount (default 100). research: a research id (default random).",
			Optional = true,
		},
		{
			Type = "players",
			Name = "Players",
			Description = "Whose professions (defaults to you).",
			Optional = true,
		},
	},
}
