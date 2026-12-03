--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared
const Systems = script.Parent.Parent.Parent

const EquipmentData = require(Shared.Equipment.EquipmentData)
const InventoryTypes = require(Shared.Inventory.InventoryTypes)
const ItemsList = require(Shared.Inventory.ItemsList)
const Bag = require(Systems.Inventory.Components.Bag)

type BagData = InventoryTypes.Bag
type ItemStack = InventoryTypes.ItemStack
type ToolInfo = EquipmentData.ToolInfo
type ToolKind = EquipmentData.ToolKind

-- Armor and tool slots of a player or colonist: a Bag whose slots follow EquipmentData
-- (BagMoves.Accepts). Durability is kept on each stack.
const Equipment = {}

function Equipment.new(bagType: string): BagData
	local item = ItemsList.GetItemByItemType(bagType)
	assert(item, `{bagType} item missing`)
	return Bag.new(item)
end

function Equipment.NewPlayer(): BagData
	return Equipment.new(EquipmentData.PLAYER_BAG.ItemType)
end

function Equipment.NewColonist(): BagData
	return Equipment.new(EquipmentData.COLONIST_BAG.ItemType)
end

function Equipment.GetDurability(stack: ItemStack): number
	return stack.Durability
		or EquipmentData.GetMaxDurability(ItemsList.GetItemName(stack.UniqueID))
		or 0
end

-- Takes durability off a stack; a worn-out one is removed from the bag. Returns the item
-- type when it broke.
function Equipment.Wear(bag: BagData, stack: ItemStack, amount: number): string?
	stack.Durability = Equipment.GetDurability(stack) - amount
	if (stack.Durability :: number) > 0 then
		return nil
	end
	local index = table.find(bag.Items, stack)
	if index then
		table.remove(bag.Items, index)
	end
	return ItemsList.GetItemName(stack.UniqueID)
end

-- The tool in the tool slot when it is of `kind` (any kind when nil)
function Equipment.GetTool(bag: BagData?, kind: ToolKind?): (ItemStack?, ToolInfo?)
	local stack = if bag then Bag.GetStack(bag, EquipmentData.TOOL_SLOT) else nil
	local info = if stack then EquipmentData.GetTool(ItemsList.GetItemName(stack.UniqueID)) else nil
	if not stack or not info or (kind and info.Kind ~= kind) then
		return nil, nil
	end
	return stack, info
end

-- Share of damage the worn armor blocks (0..MAX_DEFENSE)
function Equipment.GetDefense(bag: BagData?): number
	local defense = 0
	if bag then
		for _, stack in bag.Items do
			local armor = EquipmentData.GetArmor(ItemsList.GetItemName(stack.UniqueID))
			if armor then
				defense += armor.Defense
			end
		end
	end
	return math.min(defense, EquipmentData.MAX_DEFENSE)
end

-- A hit on the wearer: returns the damage left after armor, and the item types that broke
-- (every worn piece loses ARMOR_WEAR_PER_HIT)
function Equipment.AbsorbHit(bag: BagData?, damage: number): (number, { string })
	local broken = {}
	if not bag or damage <= 0 then
		return damage, broken
	end
	local reduced = damage * (1 - Equipment.GetDefense(bag))
	for i = #bag.Items, 1, -1 do
		local stack = bag.Items[i]
		if EquipmentData.GetArmor(ItemsList.GetItemName(stack.UniqueID)) then
			local itemType = Equipment.Wear(bag, stack, EquipmentData.ARMOR_WEAR_PER_HIT)
			if itemType then
				table.insert(broken, itemType)
			end
		end
	end
	return reduced, broken
end

-- The best stack in `from` that `accept` takes: highest tier, then most durability left
local function findBest(from: BagData, accept: (itemType: string) -> number?): ItemStack?
	local best, bestScore = nil, -math.huge
	for _, stack in from.Items do
		local itemType = ItemsList.GetItemName(stack.UniqueID)
		local tier = itemType and accept(itemType)
		if tier then
			local score = tier * 100000 + Equipment.GetDurability(stack)
			if score > bestScore then
				best, bestScore = stack, score
			end
		end
	end
	return best
end

-- Moves a whole stack (keeping its durability) into an empty slot of `to`
local function moveStack(from: BagData, stack: ItemStack, to: BagData, slot: number)
	local index = table.find(from.Items, stack)
	if index then
		table.remove(from.Items, index)
	end
	stack.Slot = slot
	table.insert(to.Items, stack)
end

-- Puts the best tool of `kind` from `from` in the empty tool slot; returns its item type
function Equipment.TakeTool(bag: BagData, from: BagData, kind: ToolKind): string?
	if Bag.GetStack(bag, EquipmentData.TOOL_SLOT) then
		return nil
	end
	local stack = findBest(from, function(itemType: string): number?
		local info = EquipmentData.GetTool(itemType)
		return if info and info.Kind == kind then info.Tier else nil
	end)
	if not stack then
		return nil
	end
	moveStack(from, stack, bag, EquipmentData.TOOL_SLOT)
	return ItemsList.GetItemName(stack.UniqueID)
end

-- Fills every empty armor slot with the best fitting piece from `from`; returns the item types
function Equipment.TakeArmor(bag: BagData, from: BagData): { string }
	local taken = {}
	for slot in EquipmentData.ARMOR_SLOTS do
		if Bag.GetStack(bag, slot) then
			continue
		end
		local stack = findBest(from, function(itemType: string): number?
			local armor = EquipmentData.GetArmor(itemType)
			return if armor and armor.SlotIndex == slot then armor.Tier else nil
		end)
		if stack then
			moveStack(from, stack, bag, slot)
			table.insert(taken, ItemsList.GetItemName(stack.UniqueID) or "")
		end
	end
	return taken
end

-- One use of the equipped tool of `kind` (fetched from `sources` first when the slot is
-- empty). Returns the speed multiplier (1 without one) and the item type if it broke.
function Equipment.UseTool(bag: BagData?, kind: ToolKind, sources: { BagData }): (number, string?)
	if not bag then
		return 1, nil
	end
	if not Equipment.GetTool(bag, kind) and not Bag.GetStack(bag, EquipmentData.TOOL_SLOT) then
		for _, source in sources do
			if Equipment.TakeTool(bag, source, kind) then
				break
			end
		end
	end
	local stack, info = Equipment.GetTool(bag, kind)
	if not stack or not info then
		return 1, nil
	end
	return info.Speed, Equipment.Wear(bag, stack, EquipmentData.TOOL_WEAR_PER_USE)
end

-- A player's held tool lives in the backpack: wears the first stack of `itemType` there.
-- Returns the item type when it broke.
function Equipment.WearHeld(backpack: BagData?, itemType: string): string?
	local id = ItemsList.GetItemId(itemType)
	if not backpack or not id or not EquipmentData.GetTool(itemType) then
		return nil
	end
	local found: ItemStack? = nil
	for _, stack in backpack.Items do
		if stack.UniqueID == id and (not found or stack.Slot < found.Slot) then
			found = stack
		end
	end
	return if found then Equipment.Wear(backpack, found, EquipmentData.TOOL_WEAR_PER_USE) else nil
end

return table.freeze(Equipment)
