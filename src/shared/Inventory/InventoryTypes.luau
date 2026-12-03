--!strict

export type ItemMetadata = {
	isBag: boolean?,
	-- Shown instead of ItemType when set (e.g. "Work Scroll")
	DisplayName: string?,
	-- Owning one puts a Roblox Tool in the player's hotbar (ToolController.SyncItems)
	Holdable: boolean?,
	-- Colonists eat it like Food (e.g. Carrot, Potato)
	Edible: boolean?,
	-- Saturation one eaten item restores (default ColonistData.FOOD_SATURATION)
	Saturation: number?,
	-- Walk speed bonus (0.02 = +2%) for ColonistData.FOOD_BOOST_TIME after eating it
	SpeedBoost: number?,
	-- Damage per swing against raiders while held (weapons)
	Damage: number?,
	-- How hard it is to come by, shown to players (e.g. "Super Rare")
	Rarity: string?,
}

export type BagMetadata = {
	Alias: string?,
	-- Slot count of this one bag, instead of its type's BagSizes (colony storage grows with the
	-- Warehouse, a Courier's pack with his hut)
	Slots: number?,
}

-- An entry in ItemsList
export type Item = {
	UniqueID: number,
	ItemType: string,
	Stackable: boolean,
	-- Most of this item one slot holds
	MaxStack: number,
	Category: string | { string },
	Metadata: ItemMetadata,
}

-- One occupied bag slot; plain data so it saves as-is
export type ItemStack = {
	UniqueID: number,
	Quantity: number,
	Slot: number,
	-- Tools and armor only (MaxStack 1): uses left; nil means brand new (EquipmentData)
	Durability: number?,
}

-- Slot count comes from BagSizes by the bag item's ItemType, unless Metadata.Slots is set
-- (BagMoves.GetSlotsCount)
export type Bag = {
	UniqueID: number,
	Items: { ItemStack },
	Metadata: BagMetadata,
}

export type Inventory = {
	Bags: { Bag },
}

return 0
