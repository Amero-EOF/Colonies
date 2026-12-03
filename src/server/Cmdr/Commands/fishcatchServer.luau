--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const FishData = require(ReplicatedStorage.Shared.Fish.FishData)

-- Sets the player attribute the Fisher job reads (and clears) on his next catch
return function(context: any, fish: string, players: { Player }?): string
	if not FishData.IsFish(fish) then
		return `Unknown fish {fish} (Salmon, Pike or Bass)`
	end
	local targets: { Player } = players or { context.Executor }
	for _, player in targets do
		player:SetAttribute(FishData.DEBUG_ATTRIBUTE, fish)
	end
	return `Next catch: {fish} ({#targets} player(s))`
end
