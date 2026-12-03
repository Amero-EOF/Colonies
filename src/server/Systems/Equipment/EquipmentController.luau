--!strict

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared

const EquipmentVisuals = require(Shared.Equipment.EquipmentVisuals)
const InventoryTypes = require(Shared.Inventory.InventoryTypes)
const ItemsList = require(Shared.Inventory.ItemsList)
const Equipment = require(script.Parent.Components.Equipment)

type BagData = InventoryTypes.Bag

-- The player's armor: welded onto their character, and blocking part of any damage their
-- Humanoid takes (wearing the pieces down). ColonyController hands over the bag on every sync.
const EquipmentController = {}

local started = false

const armorBags: { [Player]: BagData } = {}
-- Item types last dressed on each player's character, to skip rebuilding when nothing changed
const dressed: { [Player]: string } = {}
local onChanged: ((player: Player) -> ())? = nil

local function getItemTypes(bag: BagData?): { string }
	local list = {}
	if bag then
		for _, stack in bag.Items do
			local itemType = ItemsList.GetItemName(stack.UniqueID)
			if itemType then
				table.insert(list, itemType)
			end
		end
	end
	table.sort(list)
	return list
end

local function dress(player: Player, force: boolean?)
	local character = player.Character
	if not character then
		return
	end
	local itemTypes = getItemTypes(armorBags[player])
	local key = table.concat(itemTypes, ",")
	if not force and dressed[player] == key then
		return
	end
	dressed[player] = key
	EquipmentVisuals.DressCharacter(character, itemTypes)
end

local function watchHealth(player: Player, character: Model)
	local humanoid = character:WaitForChild("Humanoid", 10)
	if not humanoid or not humanoid:IsA("Humanoid") then
		return
	end
	local last = humanoid.Health
	local refunding = false
	humanoid.HealthChanged:Connect(function(health: number)
		if refunding then
			last = health
			return
		end
		local lost = last - health
		last = health
		local bag = armorBags[player]
		if lost <= 0 or health <= 0 or not bag then
			return
		end
		local left, broken = Equipment.AbsorbHit(bag, lost)
		if left < lost then
			refunding = true
			humanoid.Health = math.min(health + lost - left, humanoid.MaxHealth)
			refunding = false
		end
		if #broken > 0 then
			dress(player)
		end
		if onChanged then
			onChanged(player)
		end
	end)
end

local function onCharacterAdded(player: Player, character: Model)
	dressed[player] = nil
	task.spawn(watchHealth, player, character)
	-- Body parts are in place once the character is in the world
	task.defer(dress, player, true)
end

-- Called with the player's armor bag whenever their colony state is synced
function EquipmentController.SyncPlayer(player: Player, bag: BagData?)
	if bag then
		armorBags[player] = bag
	end
	dress(player)
end

-- Runs after armor wore down from damage, so the state can be re-sent
function EquipmentController.OnChanged(callback: (player: Player) -> ())
	onChanged = callback
end

function EquipmentController.Start()
	if started then
		return
	end
	started = true

	local function onPlayerAdded(player: Player)
		player.CharacterAdded:Connect(function(character)
			onCharacterAdded(player, character)
		end)
		if player.Character then
			onCharacterAdded(player, player.Character)
		end
	end
	Players.PlayerAdded:Connect(onPlayerAdded)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
	Players.PlayerRemoving:Connect(function(player)
		armorBags[player] = nil
		dressed[player] = nil
	end)
end

return EquipmentController
