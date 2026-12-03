--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const ServerScriptService = game:GetService("ServerScriptService")

const ProfessionData = require(ReplicatedStorage.Shared.Profession.ProfessionData)
const ColonyController = require(ServerScriptService.Server.Systems.Colony.ColonyController)
const ProfessionController =
	require(ServerScriptService.Server.Systems.Profession.ProfessionController)

const DEFAULT_XP = 100

-- "Fishing 3 (20/150 XP, 1 research)", one per learned profession
local function describe(player: Player): string
	const data = ColonyController.GetData(player)
	if not data then
		return "colony not loaded"
	end
	const parts = {}
	for _, id in ProfessionData.ORDER do
		const progress = data.Professions[id]
		if progress then
			table.insert(
				parts,
				`{id} {progress.Level} ({progress.Xp}/{ProfessionData.XpToNext(progress.Level)} XP, {#progress.Research} research)`
			)
		end
	end
	return if #parts == 0 then "no professions" else table.concat(parts, "; ")
end

return function(
	context: any,
	action: string,
	profession: string,
	value: string?,
	players: { Player }?
): string
	local lines = {}
	local targets: { Player } = players or { context.Executor }
	for _, player in targets do
		local message: string
		if action == "learn" then
			local _, text = ProfessionController.Learn(player, profession)
			message = text
		elseif action == "unlearn" then
			local _, text = ProfessionController.Unlearn(player, profession, true)
			message = text
		elseif action == "xp" then
			const amount = tonumber(value) or DEFAULT_XP
			const data = ColonyController.GetData(player)
			if not data or not data.Professions[profession] then
				message = `doesn't know {profession}`
			else
				const levels = ProfessionController.AddXp(player, profession, amount)
				ColonyController.Sync(player)
				message = `+{amount} {profession} XP ({levels} level(s) gained)`
			end
		elseif action == "research" then
			local _, text = ProfessionController.UnlockResearch(player, profession, value)
			message = text
		else
			message = describe(player)
		end
		table.insert(lines, `{player.Name}: {message}`)
	end
	return table.concat(lines, "\n")
end
