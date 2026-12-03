--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const ProfessionData = require(ReplicatedStorage.Shared.Profession.ProfessionData)

-- "professionAction": what the `profession` command does; "profession": any ProfessionId
return function(registry: any)
	registry:RegisterType(
		"professionAction",
		registry.Cmdr.Util.MakeEnumType(
			"ProfessionAction",
			{ "learn", "unlearn", "xp", "research", "status" }
		)
	)
	registry:RegisterType(
		"profession",
		registry.Cmdr.Util.MakeEnumType("Profession", table.clone(ProfessionData.ORDER))
	)
end
