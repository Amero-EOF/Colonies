--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const ServerScriptService = game:GetService("ServerScriptService")

const ColonyController = require(ServerScriptService.Server.Systems.Colony.ColonyController)
const Currency = require(ReplicatedStorage.Shared.Currency.Currency)

return function(context: any, action: string, amountText: string): string
	local executor: Player? = context.Executor
	if not executor then
		return "Run this from a player's console."
	end
	local amount = Currency.Parse(amountText)
	if not amount then
		return `Can't read the amount "{amountText}" (try 250 or 3g 50s)`
	end

	action = string.lower(action)
	local ok
	if action == "add" then
		ok = ColonyController.AddCoins(executor, amount)
	elseif action == "take" then
		ok = ColonyController.AddCoins(executor, -amount)
	elseif action == "set" then
		ok = ColonyController.SetCoins(executor, amount)
	else
		return "Action must be add, take or set"
	end
	if not ok then
		return if action == "take" then "Not enough money" else "Your colony hasn't loaded yet"
	end
	return `You now have {Currency.Format(ColonyController.GetCoins(executor))}`
end
