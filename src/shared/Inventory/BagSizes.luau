--!strict

-- Slots per bag item type
const bagSizes: { [string]: number } = {
	Backpack = 10,
	TownHallStorage = 30,
	ColonistPack = 5,
	BuilderHutStorage = 30,
	FarmerHutStorage = 30,
	ForesterHutStorage = 30,
	MineStorage = 30,
	FisherHutStorage = 30,
	VaultStorage = 27,
	-- Armor slots (EquipmentData.ARMOR_SLOTS); colonists also get the tool slot
	PlayerEquipment = 5,
	ColonistEquipment = 5,
}

return bagSizes
