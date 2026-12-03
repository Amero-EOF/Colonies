--!strict

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared
const Systems = script.Parent.Parent.Parent.Parent

const BuildingData = require(Shared.Buildings.BuildingData)
const ColonyTypes = require(Shared.Colony.ColonyTypes)
const FishData = require(Shared.Fish.FishData)
const InventoryTypes = require(Shared.Inventory.InventoryTypes)
const ItemsList = require(Shared.Inventory.ItemsList)
const BehaviorTree = require(script.Parent.Parent.BehaviorTree5)
const Agent = require(script.Parent.Parent.Agent)
const Tasks = require(script.Parent.Parent.Tasks)
const Bag = require(Systems.Inventory.Components.Bag)
const Navigation = require(script.Parent.Parent.Parent.Components.Navigation)

type Agent = Agent.Agent
type SavedBuilding = ColonyTypes.SavedBuilding

-- Seconds spent at the hut storing the catch
const STORE_TIME = 1.5
const IDLE_TIME = 5

-- The Fisher stands at his hut's FishSpot (end of its dock, facing the pond), casts, waits
-- FishData.CATCH_TIME and lands one fish (odds by hut level). With a full pack he hauls the
-- catch to the hut's own storage (WorkerStorage), where the player collects it.
const Fisher = {}

local function getHut(agent: Agent): SavedBuilding?
	local hut = Tasks.GetBuilding(agent, agent.Colonist.Workplace)
	return if hut and BuildingData[hut.Id].Components.WorkerStorage then hut else nil
end

local function getStorage(agent: Agent): InventoryTypes.Bag?
	local hut = getHut(agent)
	return if hut then agent.Context.Data.HutStorage[hut.Id] else nil
end

local function getFishIds(): { number }
	local ids = {}
	for _, fish in FishData.FISH do
		local id = ItemsList.GetItemId(fish)
		if id then
			table.insert(ids, id)
		end
	end
	return ids
end

const FISH_IDS = getFishIds()

-- Fish he carries (item id -> count), and how many in total
local function getCarried(agent: Agent): ({ [number]: number }, number)
	local carried: { [number]: number } = {}
	local total = 0
	for _, id in FISH_IDS do
		local count = Bag.CountItem(agent.Colonist.Carried, id)
		if count > 0 then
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

-- Carrying fish the storage has room for, with a full load (or no room for another fish)
local function shouldHaul(agent: Agent): boolean
	local storage = getStorage(agent)
	if not storage then
		return false
	end
	local carried, total = getCarried(agent)
	if total == 0 then
		return false
	end
	local hasRoom = false
	for id in carried do
		hasRoom = hasRoom or Bag.GetSpaceFor(storage, id) > 0
	end
	if not hasRoom then
		return false
	end
	local packFull = false
	for _, id in FISH_IDS do
		packFull = packFull or Bag.GetSpaceFor(agent.Colonist.Carried, id) <= 0
	end
	return total >= FishData.CARRY_LIMIT or packFull
end

-- At the hut: puts the catch in its storage. What doesn't fit stays in his pack.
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

-- Room in his pack for another fish (whichever bites) and below his carry limit
local function canFish(agent: Agent): boolean
	if not getHut(agent) then
		return false
	end
	local _, total = getCarried(agent)
	if total >= FishData.CARRY_LIMIT then
		return false
	end
	for _, id in FISH_IDS do
		if Bag.GetSpaceFor(agent.Colonist.Carried, id) <= 0 then
			return false
		end
	end
	return true
end

-- Debug: the player's DebugFishCatch attribute (Cmdr `fishcatch`) forces the next catch once
local function takeForcedCatch(agent: Agent): string?
	local player = agent.Context.Player
	if not player:IsDescendantOf(Players) then
		return nil
	end
	local forced = player:GetAttribute(FishData.DEBUG_ATTRIBUTE)
	if typeof(forced) ~= "string" or not FishData.IsFish(forced) then
		return nil
	end
	player:SetAttribute(FishData.DEBUG_ATTRIBUTE, nil)
	return forced
end

-- Lands one fish in his pack
local function catch(agent: Agent): boolean
	local hut = getHut(agent)
	if not hut then
		return false
	end
	local fish = takeForcedCatch(agent)
		or FishData.Pick(hut.Level, agent.Context.Random:NextNumber())
	local id = ItemsList.GetItemId(fish)
	if not id then
		return false
	end
	local left = Bag.AddItem(agent.Colonist.Carried, id, 1)
	agent.Blackboard.LastCatch = fish
	if left == 0 then
		agent.Context.Log(`{agent.Colonist.Name} caught a {fish}`)
	end
	agent.Context.SyncColony()
	return left == 0
end

-------- Targets --------

-- The dock end (FishSpot), facing the water. Without an authored spot: the hut's front
-- (Navigation.GetDoor, front-centre of the footprint) facing away from the hut.
local function fishSpot(agent: Agent): (Vector3?, Vector3?)
	local hut = getHut(agent)
	if not hut then
		return nil, nil
	end
	local position, lookAt = Navigation.GetSpot(hut, FishData.FISH_SPOT)
	if position then
		return position, lookAt or Navigation.GetCentre(hut)
	end
	local door = Navigation.GetDoor(hut)
	local centre = Navigation.GetCentre(hut)
	if not door or not centre then
		return nil, nil
	end
	local out = door - centre
	local facing = if out.Magnitude > 0.01 then out.Unit else Vector3.zAxis
	return door, door + facing * FishData.BOBBER_DISTANCE
end

-- Faces the bobber (BobberSpot) when the model has one
local function bobberLookAt(agent: Agent): Vector3?
	local hut = getHut(agent)
	if not hut then
		return nil
	end
	local position = Navigation.GetSpot(hut, FishData.BOBBER_SPOT)
	return position
end

local function hutDoor(agent: Agent): (Vector3?, Vector3?)
	return Tasks.StorageSpot(agent)
end

local function describeCarried(agent: Agent): string
	local names = {}
	for id in getCarried(agent) do
		table.insert(names, ItemsList.GetDisplayName(id) or "fish")
	end
	if #names == 0 then
		return "fish"
	end
	table.sort(names)
	return table.concat(names, " and ")
end

local function getWaitStatus(agent: Agent): string
	local hut = getHut(agent)
	if not hut then
		return "Waiting at work"
	end
	local storage = getStorage(agent)
	local _, total = getCarried(agent)
	if storage and total > 0 then
		return `The {BuildingData[hut.Id].Name} storage is full`
	end
	return "Mending his nets"
end

-- The Fisher's behavior, for the job registry
function Fisher.Node()
	return BehaviorTree.Selector({
		nodes = {
			-- Haul a full load to the hut's storage
			BehaviorTree.Sequence({
				nodes = {
					Tasks.Do(function(agent: Agent)
						return shouldHaul(agent)
					end),
					Tasks.MoveTo(hutDoor, function(agent: Agent)
						return `Hauling {describeCarried(agent)} to the Fisher's Hut`
					end),
					Tasks.Wait(STORE_TIME, STORE_TIME, "Carry", function(agent: Agent)
						return `Storing {describeCarried(agent)}`
					end),
					Tasks.Do(function(agent: Agent)
						return store(agent)
					end),
				},
			}),
			-- Walk to the dock, cast, wait for a bite, land the fish
			BehaviorTree.Sequence({
				nodes = {
					Tasks.Do(function(agent: Agent)
						return canFish(agent)
					end),
					Tasks.MoveTo(fishSpot, "Walking to the dock"),
					Tasks.Do(function(agent: Agent, now: number)
						local lookAt = bobberLookAt(agent)
						if lookAt then
							Agent.SetAction(agent, "Work", lookAt, now)
						end
						return true
					end),
					Tasks.Wait(FishData.CAST_TIME, FishData.CAST_TIME, "Work", "Casting"),
					Tasks.Wait(FishData.CATCH_TIME, FishData.CATCH_TIME, "Work", "Fishing"),
					Tasks.Do(function(agent: Agent)
						return catch(agent)
					end),
				},
			}),
			-- No room left: wait at the hut
			BehaviorTree.Sequence({
				nodes = {
					Tasks.MoveTo(hutDoor, getWaitStatus),
					Tasks.Wait(IDLE_TIME, IDLE_TIME, "Wait", getWaitStatus),
				},
			}),
		},
	})
end

return Fisher
