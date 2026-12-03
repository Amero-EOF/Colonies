--!strict

return {
	Name = "coins",
	Aliases = { "money" },
	Description = 'Adds, takes or sets your money. Amounts are copper ("250") or tiers ("1p 20g 5s 3c"; 100c = 1s, 100s = 1g, 1000g = 1p).',
	Group = "Testing",
	Args = {
		{
			Type = "string",
			Name = "Action",
			Description = "add, take or set",
		},
		{
			Type = "string",
			Name = "Amount",
			Description = "e.g. 250 or 3g 50s",
		},
	},
}
