--!strict

const Players = game:GetService("Players")
const PhysicsService = game:GetService("PhysicsService")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")
const TextService = game:GetService("TextService")
const ServerScriptService = game:GetService("ServerScriptService")

const Shared = ReplicatedStorage.Shared
const Packages = ReplicatedStorage.Packages
const ServerPackages = ServerScriptService.ServerPackages
const Systems = script.Parent.Parent

const ProfileStore = require(ServerPackages.profilestore)
const Net = require(Packages.Net)
const BuildingData = require(Shared.Buildings.BuildingData)
const BuildingModels = require(Shared.Buildings.BuildingModels)
const BuildingPlacement = require(Shared.Buildings.BuildingPlacement)
const BuildingUnlocks = require(Shared.Buildings.BuildingUnlocks)
const ColonyDataConfig = require(Shared.Colony.ColonyData)
const ColonyTypes = require(Shared.Colony.ColonyTypes)
const Currency = require(Shared.Currency.Currency)
const LogisticsData = require(Shared.Colony.LogisticsData)
const BagMoves = require(Shared.Inventory.BagMoves)
const InventoryTypes = require(Shared.Inventory.InventoryTypes)
const ItemsList = require(Shared.Inventory.ItemsList)
const FarmData = require(Shared.Farm.FarmData)
const YardData = require(Shared.Yard.YardData)
const PlotData = require(Shared.Plot.PlotData)
const SpireData = require(Shared.Spire.SpireData)
const Bag = require(Systems.Inventory.Components.Bag)
const Equipment = require(Systems.Equipment.Components.Equipment)
const EquipmentController = require(Systems.Equipment.EquipmentController)
const Inventory = require(Systems.Inventory.Components.Inventory)
const InventoryController = require(Systems.Inventory.InventoryController)
const ToolController = require(Systems.Tools.ToolController)
const ColonyLog = require(script.Parent.Components.ColonyLog)
const Mailbox = require(script.Parent.Components.Mailbox)
const Notifications = require(script.Parent.Components.Notifications)
const WorkOrders = require(script.Parent.Components.WorkOrders)

type ColonyData = ColonyTypes.ColonyData
type Placement = ColonyTypes.Placement
type SavedBuilding = ColonyTypes.SavedBuilding

type Colony = {
	Player: Player,
	Profile: any,
}

const storageItem = ItemsList.GetItemByItemType("TownHallStorage")
assert(storageItem, "TownHallStorage item missing")

const PROFILE_TEMPLATE: ColonyData = {
	-- New colonies start with only the Spire (STARTING_BUILDINGS, added by migrate). The first
	-- building is the Builder's Hut, then the Town Hall (BuildingUnlocks.IsUnlocked).
	Buildings = {},
	Inventory = Inventory.new(),
	-- Armor the player wears (EquipmentData.ARMOR_SLOTS)
	Equipment = Equipment.NewPlayer(),
	Storage = Bag.new(storageItem),
	HutStorage = {},
	PrivateStorage = {},
	Fields = {},
	Yards = {},
	Events = {},
	WorkOrders = {},
	NextWorkOrderId = 1,
	Colonists = {},
	Departed = {},
	NextColonistId = 1,
	Disease = 0,
	LastDay = -1,
	Merchant = { NextArrival = 0, LeavesAt = 0 },
	Mail = {},
	NextMailId = 1,
	Professions = {},
	Coins = 0,
}

-- Buildings every colony starts with already placed (they can still be moved)
const STARTING_BUILDINGS: { [string]: Placement } = {
	Spire = { X = 0, Z = -48, Rotation = 0 },
}

const TELEPORT_HEIGHT = 5
const TELEPORT_CLEARANCE = 8
-- Studs past a building's footprint its prompts reach (server allows some lag on top)
const USE_REACH = 16
const CHARACTER_GROUP = "Characters"
-- Save format (ColonyData.Version). 2: the Builder's Hut comes first and the Town Hall is
-- built like any other building (level 0 = construction site, no more built Tier 0)
const SAVE_VERSION = 2

-- Studio uses ProfileStore's mock store so testing never touches real saves
const RealStore = ProfileStore.New("Colonies", PROFILE_TEMPLATE)
const ColonyStore = if RunService:IsStudio() then RealStore.Mock else RealStore

const ColonyController = {}

const colonies: { [Player]: Colony } = {}
-- Testing: players whose work orders finish the moment they're ordered, at no cost (`instabuild`)
const instaBuild: { [Player]: true } = {}
local started = false

local function isFiniteNumber(value: unknown): boolean
	return typeof(value) == "number" and value == value and math.abs(value) ~= math.huge
end

local function getSaved(data: ColonyData, id: string): (SavedBuilding?, number?)
	for i, saved in data.Buildings do
		if saved.Id == id then
			return saved, i
		end
	end

	return nil, nil
end

local function getTownHallLevel(data: ColonyData): number
	local townHall = getSaved(data, "TownHall")
	return if townHall then townHall.Level else 0
end

local function getRoot(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- Standing spot just in front of a placed building
local function getSpotBeside(saved: SavedBuilding, placement: Placement): CFrame
	local footprint = BuildingModels.GetFootprint(saved.Id, saved.Level)
	local offset = math.max(footprint.X, footprint.Y) / 2 + TELEPORT_CLEARANCE
	return BuildingPlacement.ToCFrame(placement) * CFrame.new(0, TELEPORT_HEIGHT, offset)
end

-- Beside the Spire, otherwise the plot centre
local function getHomeCFrame(data: ColonyData): CFrame
	local spire = getSaved(data, "Spire")
	if spire and spire.Placement then
		return getSpotBeside(spire, spire.Placement)
	end

	return PlotData.SURFACE * CFrame.new(0, TELEPORT_HEIGHT, 0)
end

-- Everything the owner's client needs to draw the colony and its menus
local function getState(data: ColonyData)
	return {
		Name = data.Name,
		Buildings = data.Buildings,
		Inventory = data.Inventory,
		Equipment = data.Equipment,
		Storage = data.Storage,
		HutStorage = data.HutStorage,
		PrivateStorage = data.PrivateStorage,
		Fields = data.Fields,
		Yards = data.Yards,
		Events = data.Events,
		WorkOrders = data.WorkOrders,
		Mail = data.Mail,
		PreferredFood = data.PreferredFood,
		Professions = data.Professions,
	}
end

-- Gives every built PrivateStorage building (Royal Vault) its bag. Never part of HutStorage or
-- Storage, so colonist jobs, couriers, work orders and food lookups can't reach it.
local function ensurePrivateStorage(data: ColonyData)
	for _, saved in data.Buildings do
		local privateStorage = BuildingData[saved.Id].Components.PrivateStorage
		if
			privateStorage
			and BuildingUnlocks.IsBuilt(saved.Id, saved.Level)
			and not data.PrivateStorage[saved.Id]
		then
			local item = ItemsList.GetItemByItemType(privateStorage.BagItem)
			if item then
				data.PrivateStorage[saved.Id] = Bag.new(item)
			end
		end
	end
end

-- Gives every built worker building with a WorkerStorage component its bag
local function ensureHutStorage(data: ColonyData)
	for _, saved in data.Buildings do
		local workerStorage = BuildingData[saved.Id].Components.WorkerStorage
		if
			workerStorage
			and BuildingUnlocks.IsBuilt(saved.Id, saved.Level)
			and not data.HutStorage[saved.Id]
		then
			local item = ItemsList.GetItemByItemType(workerStorage.BagItem)
			if item then
				data.HutStorage[saved.Id] = Bag.new(item)
			end
		end
	end
	ensurePrivateStorage(data)
end

-- Colony storage holds the Town Hall's slots plus those of the Warehouse's racks
local function ensureStorageSize(data: ColonyData)
	local level = BuildingUnlocks.GetLevel(data.Buildings, "Warehouse")
	-- What no longer fits (Warehouse removed) is mailed back
	local lost = Bag.SetSlots(data.Storage, LogisticsData.GetStorageSlots(level))
	if #lost > 0 then
		local items = {}
		for _, stack in lost do
			table.insert(items, { UniqueID = stack.UniqueID, Quantity = stack.Quantity })
		end
		Mailbox.Send(data, {
			From = "Lost & Found",
			Title = "Storage too small",
			Body = "These no longer fit in your colony storage.",
			Items = items,
		})
	end
end

-- Gives every building with a Field component its crop field (only filling gaps in saved ones)
local function ensureFields(data: ColonyData)
	for _, saved in data.Buildings do
		if not BuildingData[saved.Id].Components.Field then
			continue
		end
		local field = data.Fields[saved.Id] or FarmData.NewField()
		for wedge = 1, FarmData.WEDGE_COUNT do
			field[wedge] = field[wedge] or {}
		end
		data.Fields[saved.Id] = field
	end
end

-- Gives every building with a Yard component its resource nodes (only filling gaps in saved ones)
local function ensureYards(data: ColonyData)
	for _, saved in data.Buildings do
		local yard = BuildingData[saved.Id].Components.Yard
		local info = yard and YardData.GetInfo(yard.Kind)
		if info then
			data.Yards[saved.Id] = YardData.FillNodes(info, data.Yards[saved.Id])
		end
	end
end

local function sync(colony: Colony)
	local data: ColonyData = colony.Profile.Data
	local player = colony.Player

	Net:RemoteEvent("ColonyState"):FireClient(player, getState(data))
	-- Held items (Work Scroll, shovel...) follow what the backpack holds
	ToolController.SyncItems(player, InventoryController.GetBackpack(data), data.Equipment)
	EquipmentController.SyncPlayer(player, data.Equipment)

	local townHall = getSaved(data, "TownHall")
	player:SetAttribute("TownHallLevel", getTownHallLevel(data))
	player:SetAttribute("TownHallPlaced", townHall ~= nil and townHall.Placement ~= nil)
	player:SetAttribute("Coins", data.Coins)
end

-- Stacks a bag can't hold (lost slots, doubled slots, overfull stacks) go to the mailbox
local function rescueGlitchedItems(data: ColonyData)
	local bags: { [string]: InventoryTypes.Bag } = { Storage = data.Storage }
	local backpack = InventoryController.GetBackpack(data)
	if backpack then
		bags.Backpack = backpack
	end
	if data.Equipment then
		bags.Equipment = data.Equipment
	end
	for id, bag in data.HutStorage do
		local info = BuildingData[id :: any]
		bags[if info then `{info.Name} storage` else `{id} storage`] = bag
	end
	for id, bag in data.PrivateStorage do
		local info = BuildingData[id :: any]
		bags[if info then info.Name else id] = bag
	end

	local items = {}
	local where = {}
	for name, bag in bags do
		local taken = Mailbox.TakeGlitched(bag)
		if #taken > 0 then
			table.insert(where, name)
			table.move(taken, 1, #taken, #items + 1, items)
		end
	end
	if #items > 0 then
		table.sort(where)
		Mailbox.Send(data, {
			From = "Lost & Found",
			Title = "Recovered items",
			Body = `These items were stuck in your {table.concat(where, ", ")} and were moved here.`,
			Items = items,
		})
	end
end

-- Saves from before the Builder's Hut came first had a Town Hall from the start, finished at
-- Tier 0. One that was never placed is dropped (it's now built like any other building, once
-- the Builder's Hut stands); one that was placed keeps standing as the first built level (1),
-- and Town Hall orders that level already covers are dropped.
local function migrateTownHall(data: ColonyData)
	-- Version is left out of PROFILE_TEMPLATE on purpose: reconciling would stamp old saves
	-- with the current version before they're migrated
	if (data.Version or 1) >= SAVE_VERSION then
		return
	end
	data.Version = SAVE_VERSION

	local townHall, index = getSaved(data, "TownHall")
	if not townHall or not index then
		return
	end
	if not townHall.Placement then
		table.remove(data.Buildings, index)
		for _, order in table.clone(data.WorkOrders) do
			if order.BuildingId == "TownHall" then
				WorkOrders.Remove(data, order.Id)
			end
		end
		return
	end

	townHall.Level = math.max(townHall.Level, 1)
	for _, order in table.clone(data.WorkOrders) do
		if order.BuildingId == "TownHall" and order.TargetLevel <= townHall.Level then
			WorkOrders.Remove(data, order.Id)
		end
	end
end

-- Fills in missing profession fields; never touches saved values
local function migrateProfessions(data: ColonyData)
	data.Professions = data.Professions or {}
	for _, progress in data.Professions do
		progress.Level = progress.Level or 1
		progress.Xp = progress.Xp or 0
		progress.Research = progress.Research or {}
	end
end

-- Fills in anything older saves are missing
local function migrate(data: ColonyData)
	local old = data :: any
	old.Carried = nil
	old.Stored = nil

	migrateTownHall(data)

	for id, placement in STARTING_BUILDINGS do
		local saved = getSaved(data, id)
		if not saved then
			table.insert(
				data.Buildings,
				{ Id = id :: any, Level = 1, Placement = table.clone(placement) }
			)
		elseif not saved.Placement then
			saved.Placement = table.clone(placement)
		end
	end

	local spire = getSaved(data, "Spire")
	if spire then
		spire.Level = SpireData.GetLevel(getTownHallLevel(data))
	end

	WorkOrders.Migrate(data)
	data.PrivateStorage = data.PrivateStorage or {}
	ensureHutStorage(data)
	ensureStorageSize(data)
	data.Fields = data.Fields or {}
	ensureFields(data)
	data.Yards = data.Yards or {}
	ensureYards(data)
	Mailbox.Migrate(data)
	migrateProfessions(data)
	data.Coins = Currency.Sanitize(data.Coins or 0)
	rescueGlitchedItems(data)
end

-- Moves the character out if a building was just placed on top of them
local function ejectFromBuilding(player: Player, saved: SavedBuilding, placement: Placement)
	local root = getRoot(player)
	local character = player.Character
	if not root or not character then
		return
	end

	local footprint = BuildingModels.GetFootprint(saved.Id, saved.Level)
	local localPosition = BuildingPlacement.ToCFrame(placement):PointToObjectSpace(root.Position)
	local half = math.max(footprint.X, footprint.Y) / 2 + 2
	if math.abs(localPosition.X) <= half and math.abs(localPosition.Z) <= half then
		character:PivotTo(getSpotBeside(saved, placement))
	end
end

-- Places or moves one of the player's buildings on their plot
local function onPlaceBuilding(
	player: Player,
	id: unknown,
	x: unknown,
	z: unknown,
	rotation: unknown
): boolean
	local colony = colonies[player]
	if not colony or typeof(id) ~= "string" then
		return false
	end

	if not isFiniteNumber(x) or not isFiniteNumber(z) or not isFiniteNumber(rotation) then
		return false
	end

	local data: ColonyData = colony.Profile.Data
	local saved = getSaved(data, id)
	local isNew = saved == nil
	if not saved then
		-- Building something new: it must be unlocked (the Builder's Hut first, then the Town
		-- Hall once the hut is built, then the rest by Town Hall level)
		local info = BuildingData[id :: any]
		if not info then
			return false
		end
		local builderHutLevel = BuildingUnlocks.GetLevel(data.Buildings, "BuilderHut")
		local benchLevel = BuildingUnlocks.GetLevel(data.Buildings, "Workshop")
		if
			not BuildingUnlocks.IsUnlocked(
				info.Id,
				getTownHallLevel(data),
				builderHutLevel,
				benchLevel
			)
		then
			return false
		end
		-- One-off buildings (Limit) can't be placed again
		if BuildingUnlocks.IsAtLimit(data.Buildings, info.Id) then
			return false
		end
		saved = { Id = info.Id, Level = 1 }
	end
	assert(saved, "saved is set above")

	-- Placed so every level it can grow to fits (its reach), clear of the other buildings' reach
	local reachSize, reachCentre = BuildingPlacement.GetReach(saved.Id, saved.Level)
	local plotSize = PlotData.GetSize(getTownHallLevel(data))
	local placement = BuildingPlacement.Resolve(
		plotSize,
		reachSize,
		x :: number,
		z :: number,
		rotation :: number,
		reachCentre
	)

	local obstacles =
		BuildingPlacement.GetObstacles(data.Buildings, data.WorkOrders, saved.Id, true)
	if
		not BuildingPlacement.CheckSpace(
			saved.Id,
			saved.Level,
			placement,
			plotSize,
			obstacles,
			true
		)
	then
		return false
	end
	-- Moving a building with an upgrade ordered: the bigger level must fit at the new spot too
	local pending = WorkOrders.GetPending(data, saved.Id)
	if pending and pending.TargetLevel > saved.Level then
		local moved = { Id = saved.Id, Level = saved.Level, Placement = placement }
		if
			not BuildingPlacement.CanGrow(
				moved,
				pending.TargetLevel,
				plotSize,
				data.Buildings,
				data.WorkOrders
			)
		then
			return false
		end
	end

	local newOrder: ColonyTypes.WorkOrder? = nil
	if isNew then
		local info = BuildingData[saved.Id]
		-- New buildings start as construction sites. The Builder's Hut is built by its own
		-- Builder, using materials the player hands to him directly. The Crafting Bench comes
		-- before any builder, so it's ready at once.
		saved.Level = if saved.Id == "Workshop" then 1 else 0
		table.insert(data.Buildings, saved)
		if saved.Level == 0 then
			local order = WorkOrders.CreateBuild(data, saved.Id)
			ColonyLog.Add(data, `Work order #{order.Id}: build the {info.Name}`)
			newOrder = order
		end
		ensureHutStorage(data)
		ensureFields(data)
		ensureYards(data)
	end
	if not saved.Placement then
		ColonyLog.Add(data, `Placed the {BuildingData[saved.Id].Name}`)
	end
	saved.Placement = placement
	-- Completed after placing, so a level that grows to one side moves its placement too
	if newOrder and instaBuild[player] then
		ColonyController.CompleteWorkOrder(player, newOrder.Id)
	end
	ejectFromBuilding(player, saved, saved.Placement or placement)
	sync(colony)

	return true
end

-- Sets the food colonists eat first (nil = none). Needs a built Granary.
local function onSetPreferredFood(player: Player, itemId: unknown)
	local colony = colonies[player]
	if not colony then
		return
	end
	local data: ColonyData = colony.Profile.Data
	local granary = getSaved(data, "Granary")
	if not granary or not BuildingUnlocks.IsBuilt(granary.Id, granary.Level) then
		return
	end
	if itemId ~= nil and not table.find(ItemsList.GetFoodIds(), itemId :: any) then
		return
	end
	local food = itemId :: number?
	if data.PreferredFood == food then
		return
	end
	data.PreferredFood = food
	local name = food and ItemsList.GetDisplayName(food)
	ColonyLog.Add(data, if name then `Preferred food set to {name}` else "Preferred food cleared")
	sync(colony)
end

-- Testing only: free upgrade, no resources yet. Queues a work order for the Builder.
local function onUpgradeBuilding(player: Player, id: unknown)
	local colony = colonies[player]
	if not colony or typeof(id) ~= "string" then
		return
	end

	local data: ColonyData = colony.Profile.Data
	local saved = getSaved(data, id)
	if not saved or not saved.Placement or WorkOrders.GetPending(data, saved.Id) then
		return
	end

	local builderHut = getSaved(data, "BuilderHut")
	local builderHutLevel = if builderHut then builderHut.Level else 0
	if
		not BuildingUnlocks.CanUpgrade(
			saved.Id,
			saved.Level,
			getTownHallLevel(data),
			builderHutLevel
		)
	then
		return
	end

	-- A level with a bigger footprint must have room on the plot
	local plotSize = PlotData.GetSize(getTownHallLevel(data))
	if
		not BuildingPlacement.CanGrow(
			saved,
			saved.Level + 1,
			plotSize,
			data.Buildings,
			data.WorkOrders
		)
	then
		return
	end

	local order = WorkOrders.CreateUpgrade(data, saved.Id, saved.Level + 1)
	local name = BuildingData[saved.Id].Name
	ColonyLog.Add(data, `Work order #{order.Id}: upgrade the {name} to level {order.TargetLevel}`)
	if instaBuild[player] then
		ColonyController.CompleteWorkOrder(player, order.Id)
		return
	end
	sync(colony)
end

-- Applies a finished work order. The plot grows with the Town Hall and the Spire follows it.
-- Returns a milestone to announce to the player, if any.
local function completeWorkOrder(data: ColonyData, order: ColonyTypes.WorkOrder): string?
	local saved = getSaved(data, order.BuildingId)
	if not saved then
		return nil
	end

	local wasBuilt = BuildingUnlocks.IsBuilt(saved.Id, saved.Level)
	local level = math.max(saved.Level, order.TargetLevel)
	-- A level that grows to one side has its base centre elsewhere; move the placement with it so
	-- the parts both levels share don't move
	if saved.Placement and level ~= saved.Level then
		saved.Placement = BuildingPlacement.GetLevelPlacement(saved, level)
	end
	saved.Level = level
	if saved.Id == "TownHall" then
		local spire = getSaved(data, "Spire")
		if spire then
			spire.Level = SpireData.GetLevel(saved.Level)
		end
	end

	ColonyLog.Add(
		data,
		`Builder finished #{order.Id}: {BuildingData[saved.Id].Name} is now level {saved.Level}`
	)

	-- Early progression: Builder's Hut -> Town Hall -> everything else
	if wasBuilt then
		return nil
	end
	local milestone: string? = nil
	if saved.Id == "BuilderHut" and not getSaved(data, "TownHall") then
		milestone = "The Builder's Hut is built! You can now place the Town Hall."
	elseif saved.Id == "TownHall" then
		milestone =
			"The Town Hall is built! Colonists now eat and sleep there, and new buildings are unlocked."
	end
	if milestone then
		ColonyLog.Add(data, milestone)
	end
	return milestone
end

local function onSetColonyName(player: Player, name: unknown): (boolean, string)
	local colony = colonies[player]
	if not colony or typeof(name) ~= "string" then
		return false, "Can't rename"
	end

	local trimmed = string.gsub(name, "^%s*(.-)%s*$", "%1")
	local length = utf8.len(trimmed)
	if not length or length < ColonyDataConfig.NAME_MIN or length > ColonyDataConfig.NAME_MAX then
		return false, `Use {ColonyDataConfig.NAME_MIN}-{ColonyDataConfig.NAME_MAX} characters`
	end

	local ok, filtered = pcall(function(): string
		return TextService:FilterStringAsync(trimmed, player.UserId)
			:GetNonChatStringForBroadcastAsync()
	end)
	if not ok then
		return false, "Couldn't check the name, try again"
	end
	if filtered ~= trimmed then
		return false, "That name isn't allowed"
	end

	local data: ColonyData = colony.Profile.Data
	ColonyLog.Add(
		data,
		if data.Name then `Renamed the colony to {trimmed}` else `Founded {trimmed}`
	)
	data.Name = trimmed
	sync(colony)

	return true, "Saved"
end

-- Where colony storage is reached, for "too far" messages
local function getStorageHint(townHallBuilt: boolean): string
	return if townHallBuilt
		then "Stand next to your Town Hall or Warehouse"
		else "Build your Town Hall to get colony storage"
end

-- True when the player stands within reach of one of their placed buildings
local function isNear(player: Player, saved: SavedBuilding): boolean
	local root = getRoot(player)
	local placement = saved.Placement
	if not root or not placement then
		return false
	end

	local footprint = BuildingModels.GetFootprint(saved.Id, saved.Level)
	local offset = BuildingPlacement.ToCFrame(placement).Position - root.Position
	return Vector2.new(offset.X, offset.Z).Magnitude
		<= math.max(footprint.X, footprint.Y) / 2 + USE_REACH + 4
end

local function onDeposit(player: Player, target: unknown): (boolean, string)
	local colony = colonies[player]
	if not colony then
		return false, "Colony not loaded"
	end

	local data: ColonyData = colony.Profile.Data

	-- Delivering to a worker building's own storage (e.g. Builder's Hut materials) or the
	-- player's Royal Vault
	if typeof(target) == "string" then
		local saved = getSaved(data, target)
		local bag = data.HutStorage[target] or data.PrivateStorage[target]
		local backpack = InventoryController.GetBackpack(data)
		if
			not saved
			or not bag
			or not backpack
			or not BuildingUnlocks.IsBuilt(saved.Id, saved.Level)
		then
			return false, "That building has no storage"
		end
		local name = BuildingData[saved.Id].Name
		if not isNear(player, saved) then
			return false, `Stand next to your {name}`
		end
		local moved = Bag.TransferAll(backpack, bag, ItemsList.IsHoldable)
		if moved > 0 then
			ColonyLog.Add(data, `Delivered {moved} items to the {name}`)
		end
		sync(colony)
		return true,
			if moved > 0 then `Delivered {moved} items to the {name}` else "Nothing to deliver"
	end

	local townHallBuilt = BuildingUnlocks.IsTownHallBuilt(data.Buildings)
	for _, saved in data.Buildings do
		if BuildingUnlocks.IsStorageSpot(saved, townHallBuilt) and isNear(player, saved) then
			local moved = InventoryController.Deposit(data)
			if moved > 0 then
				ColonyLog.Add(data, `Deposited {moved} items`)
			end
			sync(colony)
			return true, if moved > 0 then `Deposited {moved} items` else "Nothing to deposit"
		end
	end

	return false, getStorageHint(townHallBuilt)
end

-- Bags of this colony that MoveItems may change for the player: the backpack anywhere,
-- colony storage beside a Storage building, a worker building's storage beside it
local function syncPlayer(player: Player)
	local colony = colonies[player]
	if colony then
		sync(colony)
	end
end

local function resolveBackpack(player: Player): (InventoryTypes.Bag?, string)
	local colony = colonies[player]
	local backpack = colony and InventoryController.GetBackpack(colony.Profile.Data)
	return backpack, if backpack then "" else "Colony not loaded"
end

local function resolveEquipment(player: Player): (InventoryTypes.Bag?, string)
	local colony = colonies[player]
	local equipment = colony and colony.Profile.Data.Equipment
	return equipment, if equipment then "" else "Colony not loaded"
end

local function resolveStorage(player: Player): (InventoryTypes.Bag?, string)
	local colony = colonies[player]
	if not colony then
		return nil, "Colony not loaded"
	end
	local data: ColonyData = colony.Profile.Data
	local townHallBuilt = BuildingUnlocks.IsTownHallBuilt(data.Buildings)
	for _, saved in data.Buildings do
		if BuildingUnlocks.IsStorageSpot(saved, townHallBuilt) and isNear(player, saved) then
			return data.Storage, ""
		end
	end
	return nil, getStorageHint(townHallBuilt)
end

local function resolveHutStorage(player: Player, id: string?): (InventoryTypes.Bag?, string)
	local colony = colonies[player]
	if not colony or not id then
		return nil, "That building has no storage"
	end
	local data: ColonyData = colony.Profile.Data
	local saved = getSaved(data, id)
	local bag = data.HutStorage[id]
	if not saved or not bag or not BuildingUnlocks.IsBuilt(saved.Id, saved.Level) then
		return nil, "That building has no storage"
	end
	if not isNear(player, saved) then
		return nil, `Stand next to your {BuildingData[saved.Id].Name}`
	end
	return bag, ""
end

-- The Royal Vault: only its owner, standing next to it, ever reads or writes it
local function resolvePrivateStorage(player: Player, id: string?): (InventoryTypes.Bag?, string)
	local colony = colonies[player]
	if not colony or not id then
		return nil, "That building has no storage"
	end
	local data: ColonyData = colony.Profile.Data
	local saved = getSaved(data, id)
	local bag = data.PrivateStorage[id]
	if not saved or not bag or not BuildingUnlocks.IsBuilt(saved.Id, saved.Level) then
		return nil, "That building has no storage"
	end
	if not isNear(player, saved) then
		return nil, `Stand next to your {BuildingData[saved.Id].Name}`
	end
	return bag, ""
end

local function setupCharacter(player: Player, character: Model)
	for _, descendant in character:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.CollisionGroup = CHARACTER_GROUP
		end
	end
	character.DescendantAdded:Connect(function(descendant)
		if descendant:IsA("BasePart") then
			descendant.CollisionGroup = CHARACTER_GROUP
		end
	end)

	-- Respawn beside the Spire once the colony has loaded
	task.defer(function()
		local colony = colonies[player]
		if colony and character.Parent then
			character:PivotTo(getHomeCFrame(colony.Profile.Data))
		end
	end)
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(function(character)
		setupCharacter(player, character)
	end)

	local profile = ColonyStore:StartSessionAsync(`Player_{player.UserId}`, {
		Cancel = function()
			return player.Parent ~= Players
		end,
	})

	if not profile then
		player:Kick("Failed to load your colony, please rejoin.")
		return
	end

	profile:AddUserId(player.UserId)
	profile:Reconcile()
	migrate(profile.Data)

	profile.OnSessionEnd:Connect(function()
		colonies[player] = nil
		player:Kick("Your colony was loaded in another server.")
	end)

	if player.Parent ~= Players then
		profile:EndSession()
		return
	end

	local colony: Colony = { Player = player, Profile = profile }
	colonies[player] = colony
	sync(colony)
	Mailbox.NotifyUnread(player, profile.Data)

	-- Mail sent with ColonyController.SendMessage (developer gifts, works while offline or
	-- in another server); handled once the profile is loaded here
	profile:MessageHandler(function(message: any, processed: () -> ())
		if typeof(message) ~= "table" or message.Kind ~= "Mail" or colonies[player] ~= colony then
			return
		end
		local letter = Mailbox.ToLetter(message.Letter)
		if letter then
			local mail = Mailbox.Send(profile.Data, letter)
			Mailbox.Notify(player, mail)
			sync(colony)
		end
		processed()
	end)

	local character = player.Character
	if character then
		setupCharacter(player, character)
	end
end

local function onPlayerRemoving(player: Player)
	local colony = colonies[player]
	instaBuild[player] = nil
	if colony then
		colonies[player] = nil
		colony.Profile:EndSession()
	end
end

-- The player's saved colony data, once their profile has loaded
function ColonyController.GetData(player: Player): ColonyData?
	local colony = colonies[player]
	return colony and colony.Profile.Data
end

-- The player's money in copper (0 until their profile loads)
function ColonyController.GetCoins(player: Player): number
	local data = ColonyController.GetData(player)
	return if data then data.Coins else 0
end

-- Sets the player's money (whole copper, never below 0); false if their profile isn't loaded
function ColonyController.SetCoins(player: Player, total: number): boolean
	local data = ColonyController.GetData(player)
	if not data then
		return false
	end
	data.Coins = Currency.Sanitize(total)
	player:SetAttribute("Coins", data.Coins)
	return true
end

-- Adds (or with a negative amount, spends) copper; false and unchanged if it can't afford it
function ColonyController.AddCoins(player: Player, amount: number): boolean
	local data = ColonyController.GetData(player)
	if not data or amount ~= amount or math.abs(amount) == math.huge then
		return false
	end
	local total = data.Coins + math.floor(amount)
	if total < 0 then
		return false
	end
	return ColonyController.SetCoins(player, total)
end

-- The player's saved building with this id
function ColonyController.GetBuilding(player: Player, id: string): SavedBuilding?
	local data = ColonyController.GetData(player)
	return if data then (getSaved(data, id)) else nil
end

function ColonyController.IsNear(player: Player, saved: SavedBuilding): boolean
	return isNear(player, saved)
end

function ColonyController.GetTownHallLevel(player: Player): number
	local data = ColonyController.GetData(player)
	return if data then getTownHallLevel(data) else 0
end

-- Where "return home" teleports the player
function ColonyController.GetHomeCFrame(player: Player): CFrame?
	local data = ColonyController.GetData(player)
	return if data then getHomeCFrame(data) else nil
end

-- Re-sends the player's colony after their data changed elsewhere (e.g. gathering)
function ColonyController.Sync(player: Player)
	local colony = colonies[player]
	if colony then
		sync(colony)
	end
end

-- Applies a work order the Builder finished and removes it
function ColonyController.CompleteWorkOrder(player: Player, orderId: number)
	local data = ColonyController.GetData(player)
	local order = data and WorkOrders.GetById(data, orderId)
	if not data or not order then
		return
	end

	WorkOrders.Remove(data, orderId)
	local milestone = completeWorkOrder(data, order)
	ensureHutStorage(data)
	ensureStorageSize(data)
	ensureFields(data)
	ensureYards(data)
	ColonyController.Sync(player)
	if milestone then
		Notifications.Send(player, "ColonyEvent", milestone)
	end
end

-- Testing: turns instant, free building on or off for a player. Turning it on also finishes
-- every pending work order. Returns how many orders were finished.
function ColonyController.SetInstaBuild(player: Player, enabled: boolean): number
	if enabled then
		instaBuild[player] = true
	else
		instaBuild[player] = nil
	end
	local data = ColonyController.GetData(player)
	if not enabled or not data then
		return 0
	end
	local ids = {}
	for _, order in data.WorkOrders do
		table.insert(ids, order.Id)
	end
	for _, id in ids do
		ColonyController.CompleteWorkOrder(player, id)
	end
	return #ids
end

function ColonyController.IsInstaBuild(player: Player): boolean
	return instaBuild[player] == true
end

-- Players whose colony has loaded
function ColonyController.GetLoadedPlayers(): { Player }
	local players = {}
	for player in colonies do
		table.insert(players, player)
	end
	return players
end

-- Queues a ProfileStore message for a player's colony, online or not (yields). Messages are
-- handled when the profile is active (see MessageHandler in onPlayerAdded); e.g.
-- { Kind = "Mail", Letter = { From = "...", Title = "...", Items = { ... } } }
function ColonyController.SendMessage(userId: number, message: { [string]: any }): boolean
	local ok, result = pcall(function(): boolean
		return ColonyStore:MessageAsync(`Player_{userId}`, message)
	end)
	if not ok then
		warn(`[Colony] Message to {userId} failed: {result}`)
	end
	return ok and result == true
end

function ColonyController.Start()
	if started then
		return
	end
	started = true

	PhysicsService:RegisterCollisionGroup(CHARACTER_GROUP)
	PhysicsService:CollisionGroupSetCollidable(CHARACTER_GROUP, CHARACTER_GROUP, false)

	Net:RemoteEvent("ColonyState")
	Net:Handle("GetColonyState", function(player: Player): any
		local colony = colonies[player]
		if not colony then
			return nil
		end

		return getState(colony.Profile.Data)
	end)
	Net:Handle("PlaceBuilding", onPlaceBuilding)
	Net:Handle("Deposit", onDeposit)
	Net:Connect("UpgradeBuilding", onUpgradeBuilding)
	Net:Connect("SetPreferredFood", onSetPreferredFood)
	Net:Handle("SetColonyName", onSetColonyName)

	InventoryController.RegisterBag(
		BagMoves.BACKPACK,
		{ Resolve = resolveBackpack, Sync = syncPlayer }
	)
	InventoryController.RegisterBag(
		BagMoves.STORAGE,
		{ Resolve = resolveStorage, Sync = syncPlayer }
	)
	InventoryController.RegisterBag(
		BagMoves.EQUIPMENT,
		{ Resolve = resolveEquipment, Sync = syncPlayer }
	)
	InventoryController.RegisterBag("Hut", { Resolve = resolveHutStorage, Sync = syncPlayer })
	-- Armor worn down by damage
	EquipmentController.OnChanged(ColonyController.Sync)
	InventoryController.RegisterBag("Vault", { Resolve = resolvePrivateStorage, Sync = syncPlayer })

	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(onPlayerRemoving)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
end

return ColonyController
