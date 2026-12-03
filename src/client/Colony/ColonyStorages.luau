--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared

const BuildingData = require(Shared.Buildings.BuildingData)
const BuildingTypes = require(Shared.Buildings.BuildingTypes)
const InventoryTypes = require(Shared.Inventory.InventoryTypes)
const ColonyStore = require(script.Parent.ColonyStore)

export type Storage = {
	Name: string,
	-- Buildings that make up the storage (colony storage: the Town Hall and the Warehouse)
	BuildingIds: { BuildingTypes.BuildingId },
	Bag: InventoryTypes.Bag,
}

-- Every storage the colony owns: colony storage (Town Hall + Warehouse) first, then the worker
-- buildings' own storage by name. Reads ColonyStore sources, so it is reactive.
local function list(): { Storage }
	local storages: { Storage } = {}
	local colony = ColonyStore.Storage()
	if colony then
		table.insert(
			storages,
			{ Name = "Colony Storage", BuildingIds = { "TownHall", "Warehouse" }, Bag = colony }
		)
	end

	local huts: { Storage } = {}
	for id, bag in ColonyStore.HutStorage() do
		local info = BuildingData[id :: any]
		if info then
			table.insert(huts, { Name = info.Name, BuildingIds = { info.Id }, Bag = bag })
		end
	end
	table.sort(huts, function(a, b)
		return a.Name < b.Name
	end)
	table.move(huts, 1, #huts, #storages + 1, storages)
	return storages
end

-- Item counts by UniqueID in one bag
local function count(bag: InventoryTypes.Bag): { [number]: number }
	local counts: { [number]: number } = {}
	for _, stack in bag.Items do
		counts[stack.UniqueID] = (counts[stack.UniqueID] or 0) + stack.Quantity
	end
	return counts
end

return {
	List = list,
	Count = count,
}
