--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared
const Systems = script.Parent.Parent.Parent.Parent

const BuildingData = require(Shared.Buildings.BuildingData)
const ColonyTypes = require(Shared.Colony.ColonyTypes)
const InventoryTypes = require(Shared.Inventory.InventoryTypes)
const ItemsList = require(Shared.Inventory.ItemsList)
const MineData = require(Shared.Mine.MineData)
const DayCycle = require(Shared.Time.DayCycle)
const WeatherData = require(Shared.Weather.WeatherData)
const BehaviorTree = require(script.Parent.Parent.BehaviorTree5)
const Agent = require(script.Parent.Parent.Agent)
const Tasks = require(script.Parent.Parent.Tasks)
const Bag = require(Systems.Inventory.Components.Bag)
const Mailbox = require(Systems.Colony.Components.Mailbox)

type Agent = Agent.Agent
type SavedBuilding = ColonyTypes.SavedBuilding

-- Seconds spent at the Mine storing what he brought up
const STORE_TIME = 1.5
const IDLE_TIME = 5

-- The Miner rides the Mine's cart down the adit (MineData), stays out of sight underground for
-- part of the day, comes back up with a random load of Stone and Ore and stores it in the Mine's
-- own storage, where the player (or a Courier) collects it. He only goes down when the trip
-- ends before nightfall and the storage has room; a trip cut short (night, job change) brings
-- nothing back.
const Miner = {}

-- His workplace, when it is a Mine (it has worker storage to fill)
local function getMine(agent: Agent): SavedBuilding?
	local mine = Tasks.GetBuilding(agent, agent.Colonist.Workplace)
	return if mine and BuildingData[mine.Id].Components.WorkerStorage then mine else nil
end

local function getStorage(agent: Agent): InventoryTypes.Bag?
	local mine = getMine(agent)
	return if mine then agent.Context.Data.HutStorage[mine.Id] else nil
end

-- What a trip yields that he carries (item id -> count), and how many in total
local function getCarried(agent: Agent): ({ [number]: number }, number)
	local carried: { [number]: number } = {}
	local total = 0
	for _, yield in MineData.YIELDS do
		local id = ItemsList.GetItemId(yield.Item)
		local count = if id then Bag.CountItem(agent.Colonist.Carried, id) else 0
		if id and count > 0 and not carried[id] then
			carried[id] = count
			total += count
		end
	end
	return carried, total
end

-- Moves an item from one bag to another; anything that doesn't fit stays where it was
local function move(
	from: InventoryTypes.Bag,
	to: InventoryTypes.Bag,
	id: number,
	amount: number
): number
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

-- Items that fit nowhere go to the Town Hall mailbox
local function mailLeftovers(agent: Agent, mine: SavedBuilding, id: number, quantity: number)
	if quantity <= 0 then
		return
	end
	Mailbox.Notify(
		agent.Context.Player,
		Mailbox.Send(agent.Context.Data, {
			From = "Lost & Found",
			Title = `{BuildingData[mine.Id].Name} full`,
			Body = "Your Miner had no room for this.",
			Items = { { UniqueID = id, Quantity = quantity } },
		})
	)
end

-- "Stone", "Ore and Stone": what he carries up
local function describeCarried(agent: Agent): string
	local names = {}
	for id in getCarried(agent) do
		table.insert(names, ItemsList.GetDisplayName(id) or "goods")
	end
	if #names == 0 then
		return "goods"
	end
	table.sort(names)
	return table.concat(names, " and ")
end

-- The storage has room for any of what a trip can bring
local function hasRoom(agent: Agent): boolean
	local storage = getStorage(agent)
	if not storage then
		return false
	end
	for _, yield in MineData.YIELDS do
		local id = ItemsList.GetItemId(yield.Item)
		if id and Bag.GetSpaceFor(storage, id) > 0 then
			return true
		end
	end
	return false
end

local function formatClock(serverTime: number): string
	local clock = DayCycle.GetClockTime(serverTime)
	local hours = math.floor(clock)
	local minutes = math.floor((clock - hours) * 60)
	return string.format("%02d:%02d", hours, minutes)
end

-------- Steps --------

-- Carrying something the storage has room for
local function shouldHaul(agent: Agent): boolean
	local storage = getStorage(agent)
	if not storage then
		return false
	end
	for id in getCarried(agent) do
		if Bag.GetSpaceFor(storage, id) > 0 then
			return true
		end
	end
	return false
end

-- At the Mine: puts what he brought up in its storage. What doesn't fit stays in his pack.
local function store(agent: Agent): boolean
	local storage = getStorage(agent)
	if not storage then
		return false
	end
	local stored = 0
	for id, count in getCarried(agent) do
		stored += move(agent.Colonist.Carried, storage, id, count)
	end
	agent.Context.SyncColony()
	return stored > 0
end

-- Empty-handed, with room in the storage and the whole trip ending before nightfall
local function canGoDown(agent: Agent, now: number): boolean
	local _, total = getCarried(agent)
	return getMine(agent) ~= nil
		and total == 0
		and hasRoom(agent)
		and (
			WeatherData.GetCurrent().WorkAtNight
			or not DayCycle.IsNight(now + MineData.GetTripTime())
		)
end

-- Back up: rolls the load into his pack; past his pack into the storage, past that the mailbox
local function bringUp(agent: Agent): boolean
	local mine = getMine(agent)
	if not mine then
		return false
	end
	local storage = getStorage(agent)
	for item, count in MineData.RollYields(agent.Context.Random, mine.Level) do
		local id = ItemsList.GetItemId(item)
		if not id then
			continue
		end
		local left = Bag.AddItem(agent.Colonist.Carried, id, count)
		if left > 0 and storage then
			left = Bag.AddItem(storage, id, left)
		end
		mailLeftovers(agent, mine, id, left)
	end
	agent.Context.SyncColony()
	return true
end

-- Rides down and stays underground (Action "Mine": the owner's client runs the cart and hides
-- him, MineData.GetRide) until the trip is over
local function trip()
	return BehaviorTree.Task({
		start = function(agent: Agent, now: number)
			-- A pickaxe gets the haul in sooner
			local back = now + MineData.GetTripTime() / Tasks.UseTool(agent, "Pickaxe")
			agent.Blackboard.MineBackAt = back
			agent.Status = `Down in the mine until {formatClock(back)}`
			-- A fresh motion every trip: its StartTime is when the ride starts on the client
			if agent.Motion.Action == "Mine" then
				Agent.SetAction(agent, "Idle", agent.Motion.LookAt, now)
			end
			Agent.SetAction(agent, "Mine", agent.Motion.LookAt, now)
		end,
		run = function(agent: Agent, now: number)
			return if now >= agent.Blackboard.MineBackAt then Tasks.SUCCESS else Tasks.RUNNING
		end,
	})
end

-------- Status --------

local function getWaitStatus(agent: Agent, now: number): string
	local mine = getMine(agent)
	if not mine then
		return "Waiting at work"
	end
	local _, total = getCarried(agent)
	if total > 0 or not hasRoom(agent) then
		return `The {BuildingData[mine.Id].Name} storage is full`
	end
	if
		not WeatherData.GetCurrent().WorkAtNight and DayCycle.IsNight(now + MineData.GetTripTime())
	then
		return "Too late to go down today"
	end
	return "Resting at the mine"
end

function Miner.Node()
	return BehaviorTree.Selector({
		nodes = {
			-- Store what he brought up
			BehaviorTree.Sequence({
				nodes = {
					Tasks.Do(shouldHaul),
					Tasks.MoveTo(Tasks.StorageSpot, function(agent: Agent)
						return `Hauling {describeCarried(agent)} to the mine storage`
					end),
					Tasks.Wait(STORE_TIME, STORE_TIME, "Carry", function(agent: Agent)
						return `Storing {describeCarried(agent)}`
					end),
					Tasks.Do(store),
				},
			}),
			-- Ride the cart down, stay below, come back up with a load
			BehaviorTree.Sequence({
				nodes = {
					Tasks.Do(canGoDown),
					Tasks.MoveTo(Tasks.WorkSpot, "Heading for the mine cart"),
					Tasks.Do(canGoDown),
					trip(),
					Tasks.Do(bringUp),
				},
			}),
			-- Storage full, or too late in the day: wait by the storage
			BehaviorTree.Sequence({
				nodes = {
					Tasks.MoveTo(Tasks.StorageSpot, function(agent: Agent)
						return getWaitStatus(agent, workspace:GetServerTimeNow())
					end),
					Tasks.Wait(IDLE_TIME, IDLE_TIME, "Wait", function(agent: Agent)
						return getWaitStatus(agent, workspace:GetServerTimeNow())
					end),
				},
			}),
		},
	})
end

return Miner
