--!strict

return {
	Name = "fishcatch",
	Aliases = { "forcefish" },
	Description = "Forces the next fish your Fisher catches (Salmon, Pike or Bass).",
	Group = "Testing",
	Args = {
		{ Type = "string", Name = "Fish", Description = "Salmon, Pike or Bass." },
		{
			Type = "players",
			Name = "Players",
			Description = "Whose Fisher (defaults to you).",
			Optional = true,
		},
	},
}
