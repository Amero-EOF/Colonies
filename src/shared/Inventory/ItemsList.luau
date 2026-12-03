--!strict
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared
const Packages = ReplicatedStorage.Packages

const EquipmentData = require(Shared.Equipment.EquipmentData)
const InventoryTypes = require(Shared.Inventory.InventoryTypes)
const TableUtil = require(Packages.TableUtil)

type Item = InventoryTypes.Item
type ItemMetadata = InventoryTypes.ItemMetadata

const MAX_STACK = 64

-- for unique items like skins, you could add the differences to the metadata
const items: { Item } = {
	{
		UniqueID = 1,
		ItemType = "Backpack",
		Metadata = { isBag = true },
		Stackable = false,
		MaxStack = 1,
		Category = { "Bag" },
	},
	{
		UniqueID = 2,
		ItemType = "TownHallStorage",
		Metadata = { isBag = true },
		Stackable = false,
		MaxStack = 1,
		Category = { "Bag" },
	},
	{
		UniqueID = 3,
		ItemType = "Wood",
		Metadata = {},
		Stackable = true,
		MaxStack = MAX_STACK,
		Category = "Resource",
	},
	{
		UniqueID = 4,
		ItemType = "Stone",
		Metadata = {},
		Stackable = true,
		MaxStack = MAX_STACK,
		Category = "Resource",
	},
	{
		UniqueID = 5,
		ItemType = "Ore",
		Metadata = {},
		Stackable = true,
		MaxStack = MAX_STACK,
		Category = "Resource",
	},
	{
		UniqueID = 6,
		ItemType = "Food",
		Metadata = {},
		Stackable = true,
		MaxStack = MAX_STACK,
		Category = "Resource",
	},
	-- A colonist's 5-slot inventory
	{
		UniqueID = 7,
		ItemType = "ColonistPack",
		Metadata = { isBag = true },
		Stackable = false,
		MaxStack = 1,
		Category = { "Bag" },
	},
	{
		UniqueID = 8,
		ItemType = "BuilderHutStorage",
		Metadata = { isBag = true },
		Stackable = false,
		MaxStack = 1,
		Category = { "Bag" },
	},
	-- Sold by the travelling merchant; held from the hotbar
	{
		UniqueID = 9,
		ItemType = "LandscapingShovel",
		Metadata = { DisplayName = "Landscaping Shovel", Holdable = true },
		Stackable = false,
		MaxStack = 1,
		Category = "Tool",
	},
	{
		UniqueID = 10,
		ItemType = "WorkScroll",
		Metadata = { DisplayName = "Work Scroll", Holdable = true },
		Stackable = false,
		MaxStack = 1,
		Category = "Tool",
	},
	-- Sold by the travelling merchant; held from the hotbar to find which storages have an item
	{
		UniqueID = 42,
		ItemType = "ItemCompass",
		Metadata = { DisplayName = "Item Compass", Holdable = true },
		Stackable = false,
		MaxStack = 1,
		Category = "Tool",
	},
	-- Weapon against raiders (RaidData): held from the hotbar, click a raider to strike it
	{
		UniqueID = 30,
		ItemType = "Sword",
		Metadata = { Holdable = true, Damage = 6 },
		Stackable = false,
		MaxStack = 1,
		Category = "Tool",
	},
	-- Building material from Tier 3 up
	{
		UniqueID = 11,
		ItemType = "BakedClay",
		Metadata = { DisplayName = "Baked Clay" },
		Stackable = true,
		MaxStack = MAX_STACK,
		Category = "Resource",
	},
	-- Seeds handed to the Farmer (or put in his hut) to plant a crop (FarmData.CROPS)
	{
		UniqueID = 12,
		ItemType = "WheatSeeds",
		Metadata = { DisplayName = "Wheat Seeds" },
		Stackable = true,
		MaxStack = MAX_STACK,
		Category = "Seed",
	},
	{
		UniqueID = 13,
		ItemType = "CarrotSeeds",
		Metadata = { DisplayName = "Carrot Seeds" },
		Stackable = true,
		MaxStack = MAX_STACK,
		Category = "Seed",
	},
	{
		UniqueID = 14,
		ItemType = "PotatoSeeds",
		Metadata = { DisplayName = "Potato Seeds" },
		Stackable = true,
		MaxStack = MAX_STACK,
		Category = "Seed",
	},
	-- Crops the Farmer harvests, also eaten like Food. Wheat: fastest to grow, least filling, no
	-- boost; Carrot fills more (+2% speed); Potato fills most (+3% speed)
	{
		UniqueID = 15,
		ItemType = "Wheat",
		Metadata = { Edible = true, Saturation = 2, SpeedBoost = 0 },
		Stackable = true,
		MaxStack = MAX_STACK,
		Category = "Crop",
	},
	{
		UniqueID = 16,
		ItemType = "Carrot",
		Metadata = { Edible = true, Saturation = 3, SpeedBoost = 0.02 },
		Stackable = true,
		MaxStack = MAX_STACK,
		Category = "Crop",
	},
	{
		UniqueID = 17,
		ItemType = "Potato",
		Metadata = { Edible = true, Saturation = 4, SpeedBoost = 0.03 },
		Stackable = true,
		MaxStack = MAX_STACK,
		Category = "Crop",
	},
	{
		UniqueID = 18,
		ItemType = "FarmerHutStorage",
		Metadata = { isBag = true },
		Stackable = false,
		MaxStack = 1,
		Category = { "Bag" },
	},
	-- Storage of the yard huts (YardData): what their workers gather
	{
		UniqueID = 40,
		ItemType = "ForesterHutStorage",
		Metadata = { isBag = true },
		Stackable = false,
		MaxStack = 1,
		Category = { "Bag" },
	},
	{
		UniqueID = 41,
		ItemType = "MineStorage",
		Metadata = { isBag = true },
		Stackable = false,
		MaxStack = 1,
		Category = { "Bag" },
	},
	-- Fish the Fisher catches (FishData); colonists eat them like Food
	{
		UniqueID = 43,
		ItemType = "Salmon",
		Metadata = { Edible = true },
		Stackable = true,
		MaxStack = MAX_STACK,
		Category = "Fish",
	},
	{
		UniqueID = 44,
		ItemType = "Pike",
		Metadata = { Edible = true },
		Stackable = true,
		MaxStack = MAX_STACK,
		Category = "Fish",
	},
	{
		UniqueID = 45,
		ItemType = "Bass",
		Metadata = { Edible = true },
		Stackable = true,
		MaxStack = MAX_STACK,
		Category = "Fish",
	},
	{
		UniqueID = 46,
		ItemType = "FisherHutStorage",
		Metadata = { isBag = true },
		Stackable = false,
		MaxStack = 1,
		Category = { "Bag" },
	},
	-- The Royal Vault's bag (PrivateStorage): only the player uses it
	{
		UniqueID = 47,
		ItemType = "VaultStorage",
		Metadata = { isBag = true },
		Stackable = false,
		MaxStack = 1,
		Category = { "Bag" },
	},
	-- Research scrolls (ProfessionData ScrollItem): super rare, found in chests; used from the Professions tab
	{
		UniqueID = 20,
		ItemType = "FishingResearchScroll",
		Metadata = { DisplayName = "Fishing Research Scroll", Rarity = "Super Rare" },
		Stackable = true,
		MaxStack = 16,
		Category = "Scroll",
	},
	{
		UniqueID = 21,
		ItemType = "HerbalismResearchScroll",
		Metadata = { DisplayName = "Herbalism Research Scroll", Rarity = "Super Rare" },
		Stackable = true,
		MaxStack = 16,
		Category = "Scroll",
	},
	{
		UniqueID = 22,
		ItemType = "SmithingResearchScroll",
		Metadata = { DisplayName = "Smithing Research Scroll", Rarity = "Super Rare" },
		Stackable = true,
		MaxStack = 16,
		Category = "Scroll",
	},
	{
		UniqueID = 23,
		ItemType = "LockpickingResearchScroll",
		Metadata = { DisplayName = "Lockpicking Research Scroll", Rarity = "Super Rare" },
		Stackable = true,
		MaxStack = 16,
		Category = "Scroll",
	},
	-- Sold by the travelling merchant; removes a profession and its progress (Professions tab)
	{
		UniqueID = 24,
		ItemType = "UnlearnScroll",
		Metadata = { DisplayName = "Unlearn Scroll" },
		Stackable = true,
		MaxStack = 16,
		Category = "Scroll",
	},
}

-- Tools, armor, their materials and equipment bags, all from EquipmentData
for _, bag in { EquipmentData.PLAYER_BAG, EquipmentData.COLONIST_BAG } do
	table.insert(items, {
		UniqueID = bag.UniqueID,
		ItemType = bag.ItemType,
		Metadata = { isBag = true },
		Stackable = false,
		MaxStack = 1,
		Category = { "Bag" },
	})
end
for _, material in EquipmentData.MATERIALS do
	table.insert(items, {
		UniqueID = material.UniqueID,
		ItemType = material.ItemType,
		Metadata = { DisplayName = material.DisplayName },
		Stackable = true,
		MaxStack = MAX_STACK,
		Category = "Resource",
	})
end
for _, itemType in EquipmentData.ORDER do
	local tool = EquipmentData.GetTool(itemType)
	local armor = EquipmentData.GetArmor(itemType)
	if tool then
		table.insert(items, {
			UniqueID = tool.UniqueID,
			ItemType = itemType,
			-- Kept in the backpack to gather (swords go in the sword slot); a colonist works faster
			-- with his job's one equipped
			Metadata = { DisplayName = tool.DisplayName, Holdable = true, Damage = tool.Damage },
			Stackable = false,
			MaxStack = 1,
			Category = "Tool",
		})
	elseif armor then
		table.insert(items, {
			UniqueID = armor.UniqueID,
			ItemType = itemType,
			Metadata = { DisplayName = armor.DisplayName },
			Stackable = false,
			MaxStack = 1,
			Category = "Armor",
		})
	end
end

local function find(uniqueID: number): Item?
	for _, item in items do
		if item.UniqueID == uniqueID then
			return item
		end
	end
	return nil
end

local function findByType(itemType: string): Item?
	for _, item in items do
		if item.ItemType == itemType then
			return item
		end
	end
	return nil
end

-- Returns a copy (deep when deepCopy is true) so callers can't edit the list
local function copy(item: Item?, deepCopy: boolean?): Item?
	if not item then
		return nil
	end
	return TableUtil.Copy(item, deepCopy)
end

return {
	MAX_STACK = MAX_STACK,

	GetItemByUniqueID = function(uniqueID: number, deepCopy: boolean?): Item?
		return copy(find(uniqueID), deepCopy)
	end,

	GetItemName = function(uniqueID: number): string?
		local item = find(uniqueID)
		return item and item.ItemType
	end,

	-- Every ItemType, in list order
	GetItemTypes = function(): { string }
		local types = {}
		for _, item in items do
			table.insert(types, item.ItemType)
		end
		return types
	end,

	GetItemId = function(itemType: string): number?
		local item = findByType(itemType)
		return item and item.UniqueID
	end,

	GetItemByItemType = function(itemType: string, deepCopy: boolean?): Item?
		return copy(findByType(itemType), deepCopy)
	end,

	-- Most of an item one slot holds (1 for unknown or non-stackable items)
	GetMaxStack = function(uniqueID: number): number
		local item = find(uniqueID)
		return if item and item.Stackable then item.MaxStack else 1
	end,

	isStackable = function(uniqueID: number): boolean
		local item = find(uniqueID)
		return item ~= nil and item.Stackable
	end,

	GetMetadata = function(uniqueID: number): ItemMetadata
		local item = find(uniqueID)
		return if item then item.Metadata else {}
	end,

	-- Name to show players (DisplayName, falling back to ItemType)
	GetDisplayName = function(uniqueID: number): string?
		local item = find(uniqueID)
		return item and (item.Metadata.DisplayName or item.ItemType)
	end,

	-- Items held from the hotbar as Roblox Tools (they stay in the backpack when depositing)
	IsHoldable = function(uniqueID: number): boolean
		local item = find(uniqueID)
		return item ~= nil and item.Metadata.Holdable == true
	end,

	-- Items colonists eat when hungry: Food first, then anything Edible, in list order
	GetFoodIds = function(): { number }
		local ids = {}
		for _, item in items do
			if item.ItemType == "Food" then
				table.insert(ids, 1, item.UniqueID)
			elseif item.Metadata.Edible then
				table.insert(ids, item.UniqueID)
			end
		end
		return ids
	end,
}
