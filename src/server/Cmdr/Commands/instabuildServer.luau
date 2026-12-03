--!strict

const ServerScriptService = game:GetService("ServerScriptService")

const ColonyController = require(ServerScriptService.Server.Systems.Colony.ColonyController)

return function(context: any, enabled: boolean?): string
	local executor: Player? = context.Executor
	if not executor then
		return "Run this from a player's console."
	end
	local on = if enabled == nil then not ColonyController.IsInstaBuild(executor) else enabled
	local finished = ColonyController.SetInstaBuild(executor, on)
	if not on then
		return "Insta build off"
	end
	return `Insta build on (finished {finished} pending work order(s))`
end
