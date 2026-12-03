--!strict

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const vide = require(ReplicatedStorage.Packages.vide)

const cleanup = vide.cleanup
const source = vide.source

const player = Players.LocalPlayer

-- True while the local character holds a Tool of `itemType` (equipped from the hotbar; Tools
-- carry the ItemType attribute). Call inside a stable scope: its connections are cleaned up with it.
local function heldToolSource(itemType: string): () -> boolean
	local holding = source(false)
	local characterConnections: { RBXScriptConnection } = {}

	local function isHeld(child: Instance): boolean
		return if child:IsA("Tool") then child:GetAttribute("ItemType") == itemType else false
	end

	local function watch(character: Model?)
		for _, connection in characterConnections do
			connection:Disconnect()
		end
		table.clear(characterConnections)
		if not character then
			holding(false)
			return
		end

		local function refresh()
			local found = false
			for _, child in character:GetChildren() do
				if isHeld(child) then
					found = true
					break
				end
			end
			holding(found)
		end
		table.insert(characterConnections, character.ChildAdded:Connect(refresh))
		table.insert(characterConnections, character.ChildRemoved:Connect(refresh))
		refresh()
	end

	local characterAdded = player.CharacterAdded:Connect(watch)
	watch(player.Character)
	cleanup(function()
		characterAdded:Disconnect()
		watch(nil)
	end)

	return holding
end

return heldToolSource
