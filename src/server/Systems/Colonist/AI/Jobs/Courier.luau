--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared
const AI = script.Parent.Parent
const Systems = AI.Parent.Parent

const BuildingBlueprint = require(Shared.Buildings.BuildingBlueprint)
const BuildingData = require(Shared.Buildings.BuildingData)
const BuildingUnlocks = require(Shared.Buildings.BuildingUnlocks)
const ColonyTypes = require(Shared.Colony.ColonyTypes)
const FarmData = require(Shared.Farm.FarmData)
const InventoryTypes = require(Shared.Inventory.InventoryTypes)
const ItemsList = require(Shared.Inventory.ItemsList)
const LogisticsData = require(Shared.Colony.LogisticsData)
const BehaviorTree = require(AI.BehaviorTree5)
const Agent = require(AI.Agent)
const Tasks = require(AI.Tasks)
const Bag = require(Systems.Inventory.Components.Bag)

type Agent = Agent.Agent
type BagData = InventoryTypes.Bag
type ColonyData = ColonyTypes.ColonyData
type SavedBuilding = ColonyTypes.SavedBuilding
-- Item id -> amount
type Amounts = { [number]: number }
-- One hut of a trip: what is brought to it (loaded at the Warehouse) and whether it has
-- products to take back
type Stop = { HutId: string, Deliver: Amounts, Pickup: boolean }

const SUCCESS, FAIL, RUNNING = Tasks.SUCCESS, Tasks.FAIL, Tasks.RUNNING

const WAREHOUSE = LogisticsData.WAREHOUSE
-- Seconds spent loading/unloading at the Warehouse and at each hut
const HANDLE_TIME = 1.5
const IDLE_TIME = 5
-- A hut with nothing to receive is only visited once it holds this many products
const MIN_PICKUP = 8
-- Kept in the pack: what the player gave him to eat
const FOOD_ID = ItemsList.GetItemId("Food")

-- The Courier runs between the Warehouse (colony storage) and the worker huts that have their
-- own storage: he loads what their workers are short of, drops it at each hut, takes the huts'
-- products and brings them back. Agility makes him run faster, Adaptability lets him visit more
-- huts per trip, and his hut's level adds pack slots (LogisticsData). Without a built Warehouse,
-- or beyond the couriers it serves, he waits at his hut.
const Courier = {}

local function getWarehouse(agent: Agent): SavedBuilding?
	local saved = Tasks.GetBuilding(agent, WAREHOUSE)
	return if saved and BuildingUnlocks.IsBuilt(saved.Id, saved.Level) then saved else nil
end

-- Why he can't work, or nil when he can
local function getBlocker(agent: Agent): string?
	local warehouse = getWarehouse(agent)
	if not warehouse then
		return "Needs a Warehouse to work"
	end
	-- The Warehouse serves its first couriers (by id) up to its limit
	local rank = 1
	for _, other in agent.Context.Data.Colonists do
		if other.Job == LogisticsData.COURIER_JOB and other.Id < agent.Colonist.Id then
			rank += 1
		end
	end
	if rank > LogisticsData.GetMaxCouriers(warehouse.Level) then
		return "The Warehouse can't take more Couriers"
	end
	return nil
end

local function add(amounts: Amounts, itemType: string, amount: number)
	local id = ItemsList.GetItemId(itemType)
	if id then
		amounts[id] = (amounts[id] or 0) + amount
	end
end

-- What a hut's worker needs in total, by item id; `keepAll` huts never give anything back
local function getNeeds(data: ColonyData, hut: SavedBuilding): (Amounts, boolean)
	local needs: Amounts = {}
	if hut.Id == "BuilderHut" then
		-- Everything the oldest work order still takes
		local oldest: ColonyTypes.WorkOrder? = nil
		for _, order in data.WorkOrders do
			if not oldest or order.Id < oldest.Id then
				oldest = order
			end
		end
		if oldest then
			local cost = BuildingBlueprint.GetRemainingCost(
				oldest.BuildingId,
				oldest.TargetLevel,
				oldest.Progress
			)
			for itemType, amount in cost do
				add(needs, itemType, amount)
			end
		end
		return needs, true
	end

	local field = data.Fields[hut.Id]
	if field and BuildingData[hut.Id].Components.Field then
		-- A seed per furrow (FarmData.ROWS_PER_WEDGE) for every wedge waiting to be planted;
		-- other seeds stay in the hut
		for _, info in FarmData.CROPS do
			add(needs, info.SeedItem, 0)
		end
		for wedge, plot in field do
			local info = FarmData.GetCrop(plot.Crop)
			if info and not plot.PlantedAt and FarmData.IsUnlocked(wedge, hut.Level) then
				add(needs, info.SeedItem, FarmData.ROWS_PER_WEDGE)
			end
		end
	end
	return needs, false
end

-- What to bring to a hut (needs minus what the hut and its worker hold) and how many products
-- wait there
local function getStop(data: ColonyData, hut: SavedBuilding, storage: BagData): (Amounts, number)
	local needs, keepAll = getNeeds(data, hut)
	local deliver: Amounts = {}
	for id, amount in needs do
		local have = Bag.CountItem(storage, id)
		for _, colonist in data.Colonists do
			if colonist.Workplace == hut.Id then
				have += Bag.CountItem(colonist.Carried, id)
			end
		end
		if amount > have then
			deliver[id] = amount - have
		end
	end

	local products = 0
	if not keepAll then
		for _, stack in storage.Items do
			if not needs[stack.UniqueID] then
				products += stack.Quantity
			end
		end
	end
	return deliver, products
end

-- Huts worth a visit, those waiting for a delivery first
local function findStops(agent: Agent): { Stop }
	local data = agent.Context.Data
	local stops: { Stop } = {}
	for _, hut in data.Buildings do
		local storage = data.HutStorage[hut.Id]
		if not storage or not hut.Placement or not BuildingUnlocks.IsBuilt(hut.Id, hut.Level) then
			continue
		end
		local deliver, products = getStop(data, hut, storage)
		-- Only what the Warehouse actually has
		for id in deliver do
			deliver[id] = math.min(deliver[id], Bag.CountItem(data.Storage, id))
			if deliver[id] <= 0 then
				deliver[id] = nil
			end
		end
		local stop: Stop = { HutId = hut.Id, Deliver = deliver, Pickup = products > 0 }
		if next(deliver) then
			table.insert(stops, 1, stop)
		elseif products >= MIN_PICKUP then
			table.insert(stops, stop)
		end
	end
	return stops
end

-- Moves an item from one bag to another; anything that doesn't fit stays where it was
local function move(from: BagData, to: BagData, id: number, amount: number): number
	local count = math.min(amount, Bag.CountItem(from, id), Bag.GetSpaceFor(to, id))
	if count <= 0 then
		return 0
	end
	local removed = Bag.RemoveItem(from, id, count)
	local left = Bag.AddItem(to, id, removed)
	if left > 0 then
		Bag.AddItem(from, id, left)
	end
	return removed - left
end

-- Item ids in a bag (so stacks can be moved while looping)
local function getIds(bag: BagData): { number }
	local ids = {}
	for _, stack in bag.Items do
		if not table.find(ids, stack.UniqueID) then
			table.insert(ids, stack.UniqueID)
		end
	end
	return ids
end

-- Carries something the Warehouse has room for
local function hasCargo(agent: Agent): boolean
	local storage = agent.Context.Data.Storage
	for _, stack in agent.Colonist.Carried.Items do
		if stack.UniqueID ~= FOOD_ID and Bag.GetSpaceFor(storage, stack.UniqueID) > 0 then
			return true
		end
	end
	return false
end

-- Empties his pack into the Warehouse (all but his own food)
local function unload(agent: Agent): boolean
	local pack = agent.Colonist.Carried
	local moved = 0
	for _, id in getIds(pack) do
		if id ~= FOOD_ID then
			moved += move(pack, agent.Context.Data.Storage, id, math.huge)
		end
	end
	if moved > 0 then
		agent.Context.SyncColony()
	end
	return true
end

-- At the Warehouse: unloads, then loads the next trip's deliveries. Fails with no trip to make.
local function loadTrip(agent: Agent): boolean
	unload(agent)
	local board = agent.Blackboard
	local pack = agent.Colonist.Carried
	local limit = LogisticsData.GetMaxStops(agent.Colonist.Skills)
	local trip: { Stop } = {}
	for _, stop in findStops(agent) do
		if #trip >= limit then
			break
		end
		local loaded: Amounts = {}
		for id, amount in stop.Deliver do
			local count = move(agent.Context.Data.Storage, pack, id, amount)
			if count > 0 then
				loaded[id] = count
			end
		end
		stop.Deliver = loaded
		if next(loaded) or stop.Pickup then
			table.insert(trip, stop)
		end
	end
	board.Stops = trip
	board.StopIndex = 1
	if #trip > 0 then
		agent.Context.SyncColony()
	end
	return #trip > 0
end

-- At a hut: drops what he brought for it, then takes its products
local function handleStop(agent: Agent, stop: Stop)
	local data = agent.Context.Data
	local hut = Tasks.GetBuilding(agent, stop.HutId)
	local storage = data.HutStorage[stop.HutId]
	if not hut or not storage then
		return
	end
	local pack = agent.Colonist.Carried
	for id, amount in stop.Deliver do
		move(pack, storage, id, amount)
	end
	local needs, keepAll = getNeeds(data, hut)
	if not keepAll then
		for _, id in getIds(storage) do
			if not needs[id] then
				move(storage, pack, id, math.huge)
			end
		end
	end
	agent.Context.SyncColony()
end

local function getName(id: string): string
	local info = (BuildingData :: any)[id]
	return if info then info.Name else id
end

local function warehouseSpot(agent: Agent): (Vector3?, Vector3?)
	return Tasks.SpotOf(agent, WAREHOUSE, "StorageStand")
end

-- Tasks.MoveTo at his running speed
local function runTo(getTarget: (agent: Agent) -> (Vector3?, Vector3?), status: string)
	return BehaviorTree.Task({
		start = function(agent: Agent, now: number)
			local target, lookAt = getTarget(agent)
			agent.Blackboard.MoveOk = target ~= nil
			if target then
				agent.Status = status
				local speed = LogisticsData.GetRunSpeed(agent.Colonist.Skills)
				Agent.RunTo(agent, target, speed, "Idle", lookAt, now)
			end
		end,
		run = function(agent: Agent, now: number)
			if not agent.Blackboard.MoveOk then
				return FAIL
			end
			return if Agent.HasArrived(agent, now) then SUCCESS else RUNNING
		end,
	})
end

-- Heads for the trip's current stop, skipping huts that are gone; false when none is left
local function startStop(agent: Agent, now: number): boolean
	local board = agent.Blackboard
	local stops: { Stop } = board.Stops or {}
	while stops[board.StopIndex] do
		local stop = stops[board.StopIndex]
		local target, lookAt = Tasks.SpotOf(agent, stop.HutId, "StorageStand")
		if target then
			board.HandleAt = nil
			agent.Status = if next(stop.Deliver)
				then `Delivering to the {getName(stop.HutId)}`
				else `Collecting from the {getName(stop.HutId)}`
			local speed = LogisticsData.GetRunSpeed(agent.Colonist.Skills)
			Agent.RunTo(agent, target, speed, "Idle", lookAt, now)
			return true
		end
		board.StopIndex += 1
	end
	return false
end

-- Visits every stop of the trip in turn
local function visitStops()
	return BehaviorTree.Task({
		start = function(agent: Agent, now: number)
			agent.Blackboard.Visiting = startStop(agent, now)
		end,
		run = function(agent: Agent, now: number)
			local board = agent.Blackboard
			if not board.Visiting then
				return SUCCESS
			end
			if not Agent.HasArrived(agent, now) then
				return RUNNING
			end
			if not board.HandleAt then
				board.HandleAt = now + HANDLE_TIME
				Agent.SetAction(agent, "Work", agent.Motion.LookAt, now)
				return RUNNING
			end
			if now < board.HandleAt then
				return RUNNING
			end
			handleStop(agent, board.Stops[board.StopIndex])
			board.StopIndex += 1
			board.Visiting = startStop(agent, now)
			return if board.Visiting then RUNNING else SUCCESS
		end,
	})
end

function Courier.Node()
	return BehaviorTree.Selector({
		nodes = {
			-- A trip: Warehouse -> huts -> Warehouse
			BehaviorTree.Sequence({
				nodes = {
					Tasks.Do(function(agent: Agent)
						return getBlocker(agent) == nil
							and (hasCargo(agent) or #findStops(agent) > 0)
					end),
					runTo(warehouseSpot, "Running to the Warehouse"),
					Tasks.Wait(HANDLE_TIME, HANDLE_TIME, "Work", "Loading at the Warehouse"),
					Tasks.Do(loadTrip),
					visitStops(),
					runTo(warehouseSpot, "Returning to the Warehouse"),
					Tasks.Wait(HANDLE_TIME, HANDLE_TIME, "Work", "Unloading at the Warehouse"),
					Tasks.Do(unload),
				},
			}),
			-- Nothing to carry: wait at his hut
			BehaviorTree.Sequence({
				nodes = {
					Tasks.MoveTo(Tasks.WorkSpot, "Going to work"),
					Tasks.Wait(IDLE_TIME, IDLE_TIME, "Wait", function(agent: Agent)
						return getBlocker(agent) or "Waiting for deliveries"
					end),
				},
			}),
		},
	})
end

return Courier
