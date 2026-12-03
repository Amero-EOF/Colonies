--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared
const Systems = script.Parent.Parent.Parent

const BuildingUnlocks = require(Shared.Buildings.BuildingUnlocks)
const ColonistData = require(Shared.Colonist.ColonistData)
const DayCycle = require(Shared.Time.DayCycle)
const InventoryTypes = require(Shared.Inventory.InventoryTypes)
const ItemsList = require(Shared.Inventory.ItemsList)
const WeatherData = require(Shared.Weather.WeatherData)
const BehaviorTree = require(script.Parent.BehaviorTree5)
const Agent = require(script.Parent.Agent)
const Jobs = require(script.Parent.Jobs)
const Guard = require(script.Parent.Jobs.Guard)
const Tasks = require(script.Parent.Tasks)
const Navigation = require(script.Parent.Parent.Components.Navigation)
const Population = require(script.Parent.Parent.Components.Population)
const Bag = require(Systems.Inventory.Components.Bag)
const Mailbox = require(Systems.Colony.Components.Mailbox)

type Agent = Agent.Agent

export type Mode = "Leave" | "Defend" | "Funeral" | "Sleep" | "Talk" | "Eat" | "Work" | "Wander"

const WANDER_RADIUS = 40
const FUNERAL_RADIUS = 8
-- Studs between colonists sleeping at the same home
const BED_SPACING = 3
-- Seconds between checks that a sleeper's bed is still where he lies (an upgrade finished at
-- night moves the beds, or a new home is assigned)
const BED_CHECK_TIME = 1

-- Food, plus edible crops (Carrot, Potato); eaten in this order
const FOOD_IDS = ItemsList.GetFoodIds()
assert(#FOOD_IDS > 0, "Food item missing")

-- Picks what a colonist should be doing and runs it through one BTrees V5 tree.
-- The mode is decided in code each tick and written to the blackboard; the tree's top Selector
-- branches on it, and the controller aborts the tree whenever it changes.
const Brain = {}

local function countFood(bag: InventoryTypes.Bag): number
	local count = 0
	for _, id in FOOD_IDS do
		count += Bag.CountItem(bag, id)
	end
	return count
end

local function hasOwnFood(agent: Agent): boolean
	return countFood(agent.Colonist.Carried) > 0
end

local function hasStoredFood(agent: Agent): boolean
	return countFood(agent.Context.Data.Storage) > 0 and Tasks.HubSpot(agent) ~= nil
end

function Brain.GetMode(agent: Agent, now: number): Mode
	local colonist = agent.Colonist
	local context = agent.Context

	if colonist.Leaving then
		return "Leave"
	end
	-- Guards fight while raiders are on the plot: before sleep, and before a funeral too, or the
	-- first colonist a raid kills would pull every Guard out of the fight
	if Guard.IsDefending(agent) then
		return "Defend"
	end
	local funeral = context.Funeral
	if funeral and now < funeral.Until then
		return "Funeral"
	end
	-- Solar Wind keeps everyone up working through its night (no penalty, unlike being woken)
	if
		DayCycle.IsNight(now)
		and now >= agent.AwakeUntil
		and not WeatherData.GetCurrent().WorkAtNight
	then
		return "Sleep"
	end
	-- Stands still while the player talks to it (bedtime ends the conversation)
	if agent.TalkingTo then
		return "Talk"
	end
	if
		colonist.Saturation < ColonistData.HUNGRY_AT
		and (hasOwnFood(agent) or hasStoredFood(agent))
	then
		return "Eat"
	end
	local canWork = colonist.Age == "Adult"
		and colonist.Job ~= nil
		and colonist.Debuff ~= "Fight"
		and not colonist.Sick
	if canWork then
		return "Work"
	end
	return "Wander"
end

-------- Targets --------

-- Its own Bed attachment in its home, else its home's door (several colonists spread along
-- it). Homeless colonists sleep at the Town Hall, or outside around the Spire before the Town
-- Hall is built.
local function bedSpot(agent: Agent): (Vector3?, Vector3?)
	local colonist = agent.Colonist
	local home = Tasks.GetBuilding(agent, colonist.Home)
	if home and Navigation.GetSpot(home, "Bed") then
		return Tasks.SpotOf(agent, colonist.Home, "Bed", "Home")
	end
	local door, centre = Tasks.DoorOf(agent, colonist.Home)
	if not door then
		door, centre = Tasks.HubSpot(agent)
		if door and not BuildingUnlocks.IsTownHallBuilt(agent.Context.Data.Buildings) then
			-- Already a spot of its own on the ring
			return door, centre
		end
	end
	if not door then
		return nil, nil
	end
	local offset = ((colonist.Id % 3) - 1) * BED_SPACING
	return Navigation.Snap(agent.Context.Grid, door + Vector3.new(offset, 0, 0)), centre
end

-- Its own Bed attachment (height and all) to lie in, if its home has beds
local function bedPose(agent: Agent): CFrame?
	return Tasks.SpotCFrameOf(agent, agent.Colonist.Home, "Bed", "Home")
end

-- Lies in its bed until the brain switches mode. When its bed moves while it sleeps (its home
-- upgraded at night, or it got a new home), it is put straight into the new one.
local function sleep()
	return BehaviorTree.Task({
		start = function(agent: Agent, now: number)
			agent.Status = "Sleeping"
			agent.Blackboard.BedCheckAt = now + BED_CHECK_TIME
			agent.Blackboard.BedHome = agent.Colonist.Home or false
			Agent.SetAction(agent, "Sleep", agent.Motion.LookAt, now, bedPose(agent))
		end,
		run = function(agent: Agent, now: number)
			if now < agent.Blackboard.BedCheckAt then
				return Tasks.RUNNING
			end
			agent.Blackboard.BedCheckAt = now + BED_CHECK_TIME
			local home = agent.Colonist.Home or false
			local pose = bedPose(agent)
			if pose == agent.Motion.Pose and home == agent.Blackboard.BedHome then
				return Tasks.RUNNING
			end
			agent.Blackboard.BedHome = home
			local spot, lookAt = bedSpot(agent)
			if spot then
				Agent.Teleport(agent, spot, now)
				Agent.SetAction(agent, "Sleep", lookAt, now, pose)
			end
			return Tasks.RUNNING
		end,
	})
end

local function funeralSpot(agent: Agent): (Vector3?, Vector3?)
	local funeral = agent.Context.Funeral
	if not funeral then
		return nil, nil
	end
	local angle = agent.Colonist.Id * 2.4
	local spot = funeral.Position
		+ Vector3.new(math.cos(angle), 0, math.sin(angle)) * FUNERAL_RADIUS
	return Navigation.Snap(agent.Context.Grid, spot), funeral.Position
end

-- Where stored food is eaten: the Town Hall, or the Spire before it's built
local function hubSpot(agent: Agent): (Vector3?, Vector3?)
	return Tasks.HubSpot(agent)
end

local function wanderSpot(agent: Agent, now: number): (Vector3?, Vector3?)
	local hub = Tasks.GetBuilding(agent, BuildingUnlocks.GetHubId(agent.Context.Data.Buildings))
	local centre = (hub and Navigation.GetCentre(hub)) or Vector3.zero
	return Navigation.GetRandomPoint(
		agent.Context.Grid,
		centre,
		WANDER_RADIUS,
		agent.Context.Random
	),
		nil
end

local function edgeSpot(agent: Agent, now: number): (Vector3?, Vector3?)
	return Navigation.GetEdge(agent.Context.Grid, Agent.GetPosition(agent, now)), nil
end

-------- Steps --------

-- Colony storage food in eating order: the Granary's preferred food first (while there is
-- any; the normal order takes over when it runs out), then the rest
local function storedFoodOrder(agent: Agent): { number }
	local data = agent.Context.Data
	local preferred = data.PreferredFood
	if
		not preferred
		or BuildingUnlocks.GetLevel(data.Buildings, "Granary") < 1
		or Bag.CountItem(data.Storage, preferred) <= 0
	then
		return FOOD_IDS
	end
	local order = { preferred }
	for _, id in FOOD_IDS do
		if id ~= preferred then
			table.insert(order, id)
		end
	end
	return order
end

-- Eats Food (or edible crops) from a bag until full, in `order`
local function eatFrom(agent: Agent, storage: InventoryTypes.Bag, order: { number }): boolean
	local colonist = agent.Colonist
	local now = workspace:GetServerTimeNow()
	local ateAny = false
	for _, id in order do
		local missing = ColonistData.MAX_SATURATION - colonist.Saturation
		if missing <= 0 and ateAny then
			break
		end
		local metadata = ItemsList.GetMetadata(id)
		local saturation = metadata.Saturation or ColonistData.FOOD_SATURATION
		local eaten = Bag.RemoveItem(storage, id, math.max(math.ceil(missing / saturation), 1))
		if eaten > 0 then
			ateAny = true
			colonist.Saturation =
				math.min(colonist.Saturation + eaten * saturation, ColonistData.MAX_SATURATION)
			-- A stronger (or the only active) boost replaces the current one and resets its timer
			local amount = metadata.SpeedBoost or 0
			local current = colonist.SpeedBoost
			if amount > 0 and (not current or current.Until <= now or amount >= current.Amount) then
				colonist.SpeedBoost = {
					Id = tostring(id),
					Amount = amount,
					Until = now + ColonistData.FOOD_BOOST_TIME,
				}
			end
		end
	end
	agent.Context.SyncColony()
	return ateAny
end

local function eatOwn(agent: Agent): boolean
	return eatFrom(agent, agent.Colonist.Carried, FOOD_IDS)
end

local function eatStored(agent: Agent): boolean
	return eatFrom(agent, agent.Context.Data.Storage, storedFoodOrder(agent))
end

local function depart(agent: Agent): boolean
	local colonist = agent.Colonist
	local data = agent.Context.Data
	if Population.Get(data, colonist.Id) then
		local mail = Population.Remove(data, colonist, "Left")
		agent.Context.Log(`{colonist.Name} left the colony`)
		if mail then
			Mailbox.Notify(agent.Context.Player, mail)
		end
	end
	return true
end

local function wanderStatus(agent: Agent): string
	local colonist = agent.Colonist
	if colonist.Debuff == "Fight" then
		return "Refusing to work"
	elseif colonist.Sick then
		return "Sick"
	elseif colonist.Age == "Child" then
		return "Playing"
	end
	return "Wandering (unemployed)"
end

-- Children hop about while they play
local function wanderAction(agent: Agent): "Jump" | "Idle"
	return if wanderStatus(agent) == "Playing" then "Jump" else "Idle"
end

local function build()
	return BehaviorTree.Selector({
		nodes = {
			BehaviorTree.Sequence({
				nodes = {
					Tasks.Is("Mode", "Leave"),
					Tasks.MoveTo(edgeSpot, "Leaving the colony"),
					Tasks.Do(depart),
				},
			}),
			BehaviorTree.Sequence({
				nodes = {
					Tasks.Is("Mode", "Defend"),
					Guard.DefendNode(),
				},
			}),
			BehaviorTree.Sequence({
				nodes = {
					Tasks.Is("Mode", "Funeral"),
					Tasks.MoveTo(funeralSpot, "Going to a funeral"),
					Tasks.Hold("Mourn", function(agent: Agent)
						local funeral = agent.Context.Funeral
						return if funeral then `Mourning {funeral.Name}` else "Mourning"
					end),
				},
			}),
			BehaviorTree.Sequence({
				nodes = {
					Tasks.Is("Mode", "Sleep"),
					Tasks.MoveTo(bedSpot, "Going to bed"),
					sleep(),
				},
			}),
			BehaviorTree.Sequence({
				nodes = {
					Tasks.Is("Mode", "Talk"),
					Tasks.Hold("Talk", "Talking with you"),
				},
			}),
			BehaviorTree.Sequence({
				nodes = {
					Tasks.Is("Mode", "Eat"),
					BehaviorTree.Selector({
						nodes = {
							-- Food the player gave it: eat where it stands
							BehaviorTree.Sequence({
								nodes = {
									Tasks.Do(hasOwnFood),
									Tasks.Wait(
										ColonistData.EAT_TIME,
										ColonistData.EAT_TIME,
										"Eat",
										"Eating"
									),
									Tasks.Do(eatOwn),
								},
							}),
							BehaviorTree.Sequence({
								nodes = {
									Tasks.MoveTo(hubSpot, "Going to eat"),
									Tasks.Wait(
										ColonistData.EAT_TIME,
										ColonistData.EAT_TIME,
										"Eat",
										"Eating"
									),
									Tasks.Do(eatStored),
								},
							}),
						},
					}),
				},
			}),
			BehaviorTree.Sequence({
				nodes = {
					Tasks.Is("Mode", "Work"),
					Jobs.Node(),
				},
			}),
			BehaviorTree.Sequence({
				nodes = {
					Tasks.MoveTo(wanderSpot, wanderStatus),
					Tasks.Wait(2, 6, wanderAction, wanderStatus),
				},
			}),
		},
	})
end

const tree = BehaviorTree:new({ tree = build() })

-- One step of the colonist's AI
function Brain.Step(agent: Agent, now: number)
	local mode = Brain.GetMode(agent, now)
	local blackboard = agent.Blackboard
	if blackboard.Mode ~= mode then
		tree:Abort(agent, now)
		blackboard.Mode = mode
	end
	blackboard.Job = agent.Colonist.Job or "None"
	tree:Run(agent, now)
end

-- Frees the tree's per-agent state (it is never cleared otherwise)
function Brain.Forget(agent: Agent)
	tree.DataLookup[agent] = nil
end

return Brain
