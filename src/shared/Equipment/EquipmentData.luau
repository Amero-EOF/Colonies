--!strict

-- Tools and armor: every tunable number lives here. ItemsList builds the items and RecipeData
-- the Workshop recipes from these tables.
--
-- Item ids (contract with the art in ReplicatedStorage.Assets.Equipment.<ItemType>):
--   tools {Wooden,Stone,Copper}{Pickaxe,Axe,Scythe,Sword}
--   armor {Wool,Leather,Wooden,Bone,ReinforcedClay,Copper}{Helmet,Chestplate,Leggings,Boots}
-- UniqueIDs come from the order of the lists below, so only ever append to them.

export type ArmorSlot = "Helmet" | "Chestplate" | "Leggings" | "Boots"
export type ToolKind = "Pickaxe" | "Axe" | "Scythe" | "Sword" | "Rod"

export type ToolInfo = {
	ItemType: string,
	UniqueID: number,
	DisplayName: string,
	Kind: ToolKind,
	Tier: number,
	-- Work speed (colonist jobs, player gathering) or attack speed (Sword) multiplier
	Speed: number,
	Durability: number,
	-- Per swing against raiders while held by a player
	Damage: number,
	-- ReplicatedStorage.Assets.Animations.<Animation> while working with it
	Animation: string,
}

export type ArmorInfo = {
	ItemType: string,
	UniqueID: number,
	DisplayName: string,
	Slot: ArmorSlot,
	-- Equipment bag slot it goes in (ARMOR_SLOTS index)
	SlotIndex: number,
	Material: string,
	Tier: number,
	Durability: number,
	-- Fraction of incoming damage this piece blocks (pieces add up, capped at MAX_DEFENSE)
	Defense: number,
}

export type Ingredient = { Item: string, Count: number }

-------- Slots --------

-- Equipment bag slots 1-4; colonists also have TOOL_SLOT for their job's tool (players hold
-- tools from the hotbar instead)
const ARMOR_SLOTS: { ArmorSlot } = { "Helmet", "Chestplate", "Leggings", "Boots" }
const TOOL_SLOT = 5
-- Label of every equipment slot, for empty slots in the UI
const SLOT_NAMES: { string } = { "Helmet", "Chestplate", "Leggings", "Boots", "Tool" }
-- A player's fifth equipment slot only holds a sword (players gather with tools kept in the backpack)
const PLAYER_SLOT_NAMES: { string } = { "Helmet", "Chestplate", "Leggings", "Boots", "Sword" }

-------- Tools --------

const TOOL_KINDS: { ToolKind } = { "Pickaxe", "Axe", "Scythe", "Sword" }

const TOOL_KIND_INFO: { [string]: { Damage: number, Animation: string, Head: number } } = {
	-- Damage: base damage as a weapon; Head: material for the tool head in its recipe
	Pickaxe = { Damage = 3, Animation = "SwingPickaxe", Head = 3 },
	Axe = { Damage = 4, Animation = "SwingAxe", Head = 3 },
	Scythe = { Damage = 3, Animation = "SwingScythe", Head = 3 },
	Sword = { Damage = 5, Animation = "SwordSlash", Head = 2 },
}

-- Each tier is faster, lasts longer and hits harder. Material: recipe item for the head.
const TOOL_TIERS = {
	{
		Name = "Wooden",
		Display = "Wooden",
		Material = "Wood",
		Speed = 1.25,
		Durability = 60,
		DamageBonus = 0,
	},
	{
		Name = "Stone",
		Display = "Stone",
		Material = "Stone",
		Speed = 1.5,
		Durability = 130,
		DamageBonus = 2,
	},
	{
		Name = "Copper",
		Display = "Copper",
		Material = "Copper",
		Speed = 2,
		Durability = 260,
		DamageBonus = 4,
	},
}

-- Wood for the handle of every tool
const TOOL_HANDLE_WOOD = 2

-- Which tool speeds up which job (job names from BuildingData Workplace.Jobs)
const JOB_TOOLS: { [string]: ToolKind } = {
	Miner = "Pickaxe",
	Forester = "Axe",
	Farmer = "Scythe",
	Guard = "Sword",
}

-------- Armor --------

-- Pair per tier: one lasts longer, the other blocks more; every tier beats the one below.
-- Durability is a whole set's base (scaled per slot); Defense is a whole set's damage block.
-- UNOBTAINABLE for now (no source yet, items exist for later): Wool, Leather, Bone.
-- ReinforcedClay and Copper are crafted at the Workshop (MATERIAL_RECIPES).
const ARMOR_MATERIALS = {
	{ Name = "Wool", Display = "Wool", Item = "Wool", Tier = 1, Durability = 40, Defense = 0.12 },
	{
		Name = "Leather",
		Display = "Leather",
		Item = "Leather",
		Tier = 1,
		Durability = 60,
		Defense = 0.15,
	},
	{
		Name = "Wooden",
		Display = "Wooden",
		Item = "Wood",
		Tier = 2,
		Durability = 110,
		Defense = 0.2,
	},
	{ Name = "Bone", Display = "Bone", Item = "Bone", Tier = 2, Durability = 80, Defense = 0.24 },
	{
		Name = "ReinforcedClay",
		Display = "Reinforced Clay",
		Item = "ReinforcedClay",
		Tier = 3,
		Durability = 200,
		Defense = 0.3,
	},
	{
		Name = "Copper",
		Display = "Copper",
		Item = "Copper",
		Tier = 3,
		Durability = 150,
		Defense = 0.36,
	},
}

-- Per slot: share of the set's Defense, Durability multiplier, material in its recipe
const ARMOR_SLOT_INFO: { [string]: { DefenseShare: number, DurabilityScale: number, Cost: number } } =
	{
		Helmet = { DefenseShare = 0.2, DurabilityScale = 0.8, Cost = 5 },
		Chestplate = { DefenseShare = 0.35, DurabilityScale = 1.2, Cost = 8 },
		Leggings = { DefenseShare = 0.28, DurabilityScale = 1.1, Cost = 7 },
		Boots = { DefenseShare = 0.17, DurabilityScale = 0.9, Cost = 4 },
	}

-- Most damage worn armor can block, whatever it is made of
const MAX_DEFENSE = 0.8
-- Durability every worn piece loses when its wearer is hit
const ARMOR_WEAR_PER_HIT = 1
-- Durability a tool loses per use (a job's work step, a gather, a swing)
const TOOL_WEAR_PER_USE = 1

-------- Materials --------

-- Material items armor/tools need beyond the existing resources, in UniqueID order
const MATERIALS: { { ItemType: string, UniqueID: number, DisplayName: string?, Unobtainable: boolean? } } =
	{
		{ ItemType = "Wool", UniqueID = 50, Unobtainable = true },
		{ ItemType = "Leather", UniqueID = 51, Unobtainable = true },
		{ ItemType = "Bone", UniqueID = 52, Unobtainable = true },
		{ ItemType = "ReinforcedClay", UniqueID = 53, DisplayName = "Reinforced Clay" },
		{ ItemType = "Copper", UniqueID = 54 },
	}

-- Workshop recipes for the craftable materials
const MATERIAL_RECIPES = {
	{
		Output = "ReinforcedClay",
		Count = 2,
		Tier = 3,
		Inputs = { { Item = "BakedClay", Count = 2 }, { Item = "Stone", Count = 1 } },
	},
	{ Output = "Copper", Count = 1, Tier = 3, Inputs = { { Item = "Ore", Count = 3 } } },
}

-- Bag items for equipment (BagSizes has their slot counts)
const PLAYER_BAG = { ItemType = "PlayerEquipment", UniqueID = 55 }
const COLONIST_BAG = { ItemType = "ColonistEquipment", UniqueID = 56 }

const FIRST_TOOL_ID = 60
const FIRST_ARMOR_ID = 72
const FISHING_ROD_ID = 100
const FISHING_ROD_DURABILITY = 60
const FISHING_ROD_WOOD = 6

-- Animation names in ReplicatedStorage.Assets.Animations
const ANIMATIONS = table.freeze({
	Equip = "Equip",
	Idle = "ToolIdle",
	SwingPickaxe = "SwingPickaxe",
	SwingAxe = "SwingAxe",
	SwingScythe = "SwingScythe",
	SwordSlash = "SwordSlash",
})

-------- Built tables --------

const TOOLS: { [string]: ToolInfo } = {}
const ARMOR: { [string]: ArmorInfo } = {}
const RECIPES: { { Output: string, Count: number, Tier: number, Inputs: { Ingredient } } } = {}
-- Every tool and armor piece, in UniqueID order
const ORDER: { string } = {}

local function addIngredient(list: { Ingredient }, item: string, count: number)
	for _, ingredient in list do
		if ingredient.Item == item then
			ingredient.Count += count
			return
		end
	end
	table.insert(list, { Item = item, Count = count })
end

for tierIndex, tier in TOOL_TIERS do
	for kindIndex, kind in TOOL_KINDS do
		local kindInfo = TOOL_KIND_INFO[kind]
		local itemType = tier.Name .. kind
		const info: ToolInfo = {
			ItemType = itemType,
			UniqueID = FIRST_TOOL_ID + (tierIndex - 1) * #TOOL_KINDS + kindIndex - 1,
			DisplayName = `{tier.Display} {kind}`,
			Kind = kind :: ToolKind,
			Tier = tierIndex,
			Speed = tier.Speed,
			Durability = tier.Durability,
			Damage = kindInfo.Damage + tier.DamageBonus,
			Animation = kindInfo.Animation,
		}
		TOOLS[itemType] = table.freeze(info)
		table.insert(ORDER, itemType)

		local inputs: { Ingredient } = {}
		addIngredient(inputs, tier.Material, kindInfo.Head)
		addIngredient(inputs, "Wood", TOOL_HANDLE_WOOD)
		table.insert(RECIPES, { Output = itemType, Count = 1, Tier = tierIndex, Inputs = inputs })
	end
end

for materialIndex, material in ARMOR_MATERIALS do
	for slotIndex, slot in ARMOR_SLOTS do
		local slotInfo = ARMOR_SLOT_INFO[slot]
		local itemType = material.Name .. slot
		const info: ArmorInfo = {
			ItemType = itemType,
			UniqueID = FIRST_ARMOR_ID + (materialIndex - 1) * #ARMOR_SLOTS + slotIndex - 1,
			DisplayName = `{material.Display} {slot}`,
			Slot = slot :: ArmorSlot,
			SlotIndex = slotIndex,
			Material = material.Name,
			Tier = material.Tier,
			Durability = math.round(material.Durability * slotInfo.DurabilityScale),
			Defense = material.Defense * slotInfo.DefenseShare,
		}
		ARMOR[itemType] = table.freeze(info)
		table.insert(ORDER, itemType)
		table.insert(RECIPES, {
			Output = itemType,
			Count = 1,
			Tier = material.Tier,
			Inputs = { { Item = material.Item, Count = slotInfo.Cost } },
		})
	end
end

-- Fishing Rod: a one-off tool kept in the backpack to fish (its own id so tool ids don't shift)
do
	const itemType = "FishingRod"
	const info: ToolInfo = {
		ItemType = itemType,
		UniqueID = FISHING_ROD_ID,
		DisplayName = "Fishing Rod",
		Kind = "Rod",
		Tier = 1,
		Speed = 1,
		Durability = FISHING_ROD_DURABILITY,
		Damage = 0,
		Animation = ANIMATIONS.Idle,
	}
	TOOLS[itemType] = table.freeze(info)
	table.insert(ORDER, itemType)
	table.insert(RECIPES, {
		Output = itemType,
		Count = 1,
		Tier = 1,
		Inputs = { { Item = "Wood", Count = FISHING_ROD_WOOD } },
	})
end

for _, recipe in MATERIAL_RECIPES do
	table.insert(RECIPES, recipe)
end

const EquipmentData = {
	ARMOR_SLOTS = table.freeze(ARMOR_SLOTS),
	TOOL_SLOT = TOOL_SLOT,
	SLOT_NAMES = table.freeze(SLOT_NAMES),
	PLAYER_SLOT_NAMES = table.freeze(PLAYER_SLOT_NAMES),
	TOOL_KINDS = table.freeze(TOOL_KINDS),
	JOB_TOOLS = table.freeze(JOB_TOOLS),
	MAX_DEFENSE = MAX_DEFENSE,
	ARMOR_WEAR_PER_HIT = ARMOR_WEAR_PER_HIT,
	TOOL_WEAR_PER_USE = TOOL_WEAR_PER_USE,
	MATERIALS = table.freeze(MATERIALS),
	PLAYER_BAG = table.freeze(PLAYER_BAG),
	COLONIST_BAG = table.freeze(COLONIST_BAG),
	ANIMATIONS = ANIMATIONS,
	TOOLS = table.freeze(TOOLS),
	ARMOR = table.freeze(ARMOR),
	ORDER = table.freeze(ORDER),
	RECIPES = table.freeze(RECIPES),
}

function EquipmentData.GetTool(itemType: string?): ToolInfo?
	return if itemType then TOOLS[itemType] else nil
end

function EquipmentData.GetArmor(itemType: string?): ArmorInfo?
	return if itemType then ARMOR[itemType] else nil
end

-- Durability of a fresh tool or armor piece; nil for anything else
function EquipmentData.GetMaxDurability(itemType: string?): number?
	local info: { Durability: number }? = EquipmentData.GetTool(itemType)
		or EquipmentData.GetArmor(itemType)
	return if info then info.Durability else nil
end

-- The tool kind a job works faster with, if any
function EquipmentData.GetJobTool(job: string?): ToolKind?
	return if job then JOB_TOOLS[job] else nil
end

-- Whether `itemType` may sit in equipment bag slot `slot` (armor in its own slot, a tool in
-- TOOL_SLOT)
function EquipmentData.Fits(slot: number, itemType: string?, isPlayer: boolean?): boolean
	local armor = EquipmentData.GetArmor(itemType)
	if armor then
		return armor.SlotIndex == slot
	end
	local tool = EquipmentData.GetTool(itemType)
	if isPlayer then
		return slot == TOOL_SLOT and tool ~= nil and tool.Kind == "Sword"
	end
	return slot == TOOL_SLOT and tool ~= nil
end

return table.freeze(EquipmentData)
