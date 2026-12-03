--!strict

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared
const Systems = script.Parent.Parent

const Net = require(Packages.Net)
const ResourceData = require(Shared.Resources.ResourceData)
const EquipmentData = require(Shared.Equipment.EquipmentData)
const InventoryTypes = require(Shared.Inventory.InventoryTypes)
const ItemsList = require(Shared.Inventory.ItemsList)
const ProfessionData = require(Shared.Profession.ProfessionData)
const ColonyController = require(Systems.Colony.ColonyController)
const MailboxController = require(Systems.Colony.MailboxController)
const Bag = require(Systems.Inventory.Components.Bag)
const Equipment = require(Systems.Equipment.Components.Equipment)
const InventoryController = require(Systems.Inventory.InventoryController)
const ProfessionController = require(Systems.Profession.ProfessionController)
const ResourceNodeController = require(script.Parent.ResourceNodeController)

type ToolInfo = ResourceData.ToolInfo
type NodeInfo = ResourceData.NodeInfo
type ResourceId = ResourceData.ResourceId
type BagData = InventoryTypes.Bag
type ItemStack = InventoryTypes.ItemStack

type Drop = {
	Resource: ResourceId,
	Amount: number,
}

type Streak = {
	Count: number,
	Last: number,
}

type Pending = {
	Node: Instance,
	Started: number,
	Duration: number,
}

-- The client's bar may finish slightly before the server clock
const LATENCY_TOLERANCE = 0.25
-- Extra reach on top of GATHER_RANGE for movement lag
const RANGE_TOLERANCE = 4
-- Other players see a node shake when it's hit this close to them
const HIT_BROADCAST_RANGE = 200
-- Node the player forages for Herbalism XP
const HERB_NODE = "Bush"

const GatherController = {}

const pending: { [Player]: Pending } = {}
-- Each player's chain of quick gathers
const streaks: { [Player]: Streak } = {}
const rng = Random.new()
local started = false

-- The best tool of a kind in the player's backpack (highest tier, then fastest). Tools are
-- never held: owning one is enough, and it wears with use
local function getBestTool(player: Player, toolType: string?): (ToolInfo?, ItemStack?)
	if not toolType then
		return nil, nil
	end
	local data = ColonyController.GetData(player)
	local backpack = data and InventoryController.GetBackpack(data)
	local best: EquipmentData.ToolInfo? = nil
	local bestStack: ItemStack? = nil
	if backpack then
		for _, stack in backpack.Items do
			local crafted = EquipmentData.GetTool(ItemsList.GetItemName(stack.UniqueID))
			if
				crafted
				and crafted.Kind == toolType
				and (
					not best
					or crafted.Tier > best.Tier
					or (crafted.Tier == best.Tier and crafted.Speed > best.Speed)
				)
			then
				best = crafted
				bestStack = stack
			end
		end
	end
	if not best then
		return nil, nil
	end
	return {
		Id = best.ItemType,
		Name = best.DisplayName,
		Type = best.Kind :: any,
		Speed = best.Speed,
		Tier = best.Tier,
	},
		bestStack
end

-- "Wooden Pickaxe" etc: the weakest tool that can gather a node
local function describeNeeded(info: ResourceData.NodeInfo): string
	local tier = info.MinTier or 1
	for _, tool in EquipmentData.TOOLS do
		if tool.Kind == info.Tool and tool.Tier == tier then
			return tool.DisplayName
		end
	end
	return info.Tool or "tool"
end

-- Wears the crafted tool used for a gather and tells the player how much durability it lost
local function wearTool(player: Player, backpack: BagData, stack: ItemStack)
	local itemType = ItemsList.GetItemName(stack.UniqueID)
	local max = EquipmentData.GetMaxDurability(itemType)
	if not itemType or not max then
		return
	end
	local before = Equipment.GetDurability(stack)
	local broke = Equipment.Wear(backpack, stack, EquipmentData.TOOL_WEAR_PER_USE)
	Net:RemoteEvent("ToolWear"):FireClient(
		player,
		itemType,
		before,
		math.max(Equipment.GetDurability(stack), 0),
		max,
		broke ~= nil
	)
end

local function validate(player: Player, node: Instance): (number?, string?)
	local info = ResourceNodeController.GetInfo(node)
	if not info or not node:IsA("Model") then
		return nil, "Already gathered"
	end

	local data = ColonyController.GetData(player)
	if not data then
		return nil, "Colony not loaded"
	end

	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil, "No character"
	end

	local offset = node:GetPivot().Position - root.Position
	if Vector2.new(offset.X, offset.Z).Magnitude > ResourceData.GATHER_RANGE + RANGE_TOLERANCE then
		return nil, "Too far away"
	end

	-- Supply caches always open; whatever doesn't fit goes to the mailbox
	local backpack = InventoryController.GetBackpack(data)
	local itemId = ItemsList.GetItemId(info.Resource)
	if not info.Loot and (not backpack or not itemId or Bag.GetSpaceFor(backpack, itemId) <= 0) then
		return nil, "Bag full, deposit at your Town Hall or Warehouse"
	end

	local duration = ResourceData.GetGatherTime(info, (getBestTool(player, info.Tool)))
	if not duration then
		return nil, `Needs a {describeNeeded(info)} in your inventory`
	end

	return duration, nil
end

local function onBeginGather(player: Player, node: unknown): (boolean, number | string)
	pending[player] = nil
	if typeof(node) ~= "Instance" then
		return false, "Nothing to gather"
	end

	local duration, reason = validate(player, node)
	if not duration then
		return false, reason or "Can't gather"
	end

	pending[player] = { Node = node, Started = os.clock(), Duration = duration }
	return true, duration
end

-- Uses up one of the node's hits; returns the hits left (0 once it's depleted)
local function takeHit(node: Instance, info: NodeInfo): number
	local hits = node:GetAttribute("HitsLeft")
	local left = (if typeof(hits) == "number" then hits else info.Hits) - 1
	if left > 0 then
		node:SetAttribute("HitsLeft", left)
	else
		node:SetAttribute("HitsLeft", nil)
		ResourceNodeController.Deplete(node)
	end
	return math.max(left, 0)
end

-- Grows the player's streak if they started this gather soon after the last one
local function bumpStreak(player: Player, started: number): number
	local streak = streaks[player]
	local count = if streak and started - streak.Last <= ResourceData.STREAK_WINDOW
		then math.min(streak.Count + 1, ResourceData.MAX_STREAK)
		else 0
	streaks[player] = { Count = count, Last = os.clock() }
	return count
end

local function getDrops(node: Instance, info: NodeInfo, streak: number): { Drop }
	local richness = node:GetAttribute("Richness")
	local multiplier = (
		1
		+ (if typeof(richness) == "number" then richness else 0)
			* ResourceData.RICHNESS_YIELD_BONUS
	) * (1 + streak * ResourceData.STREAK_BONUS)

	if not info.Loot then
		return {
			{ Resource = info.Resource, Amount = math.max(1, math.round(info.Yield * multiplier)) },
		}
	end

	local drops = {}
	for _, roll in info.Loot do
		local amount = math.round(rng:NextInteger(roll.Min, roll.Max) * multiplier)
		if amount > 0 then
			table.insert(drops, { Resource = roll.Resource, Amount = amount })
		end
	end
	return drops
end

-- Lets nearby players see the node shake (or fall, once depleted)
local function broadcastHit(node: Model, hitsLeft: number)
	local position = node:GetPivot().Position
	for _, other in Players:GetPlayers() do
		local character = other.Character
		local root = character and character:FindFirstChild("HumanoidRootPart")
		if
			root
			and root:IsA("BasePart")
			and (root.Position - position).Magnitude <= HIT_BROADCAST_RANGE
		then
			Net:RemoteEvent("NodeHit"):FireClient(other, node, position, hitsLeft)
		end
	end
end

local function onFinishGather(player: Player): (boolean, string)
	local current = pending[player]
	pending[player] = nil
	if not current then
		return false, "Not gathering"
	end

	if os.clock() - current.Started < current.Duration - LATENCY_TOLERANCE then
		return false, "Too fast"
	end

	local duration, reason = validate(player, current.Node)
	local info = ResourceNodeController.GetInfo(current.Node)
	local data = ColonyController.GetData(player)
	local node = current.Node
	if not duration or not info or not data or not node:IsA("Model") then
		return false, reason or "Can't gather"
	end

	local backpack = InventoryController.GetBackpack(data)
	if not backpack then
		return false, "Can't gather"
	end

	local streak = bumpStreak(player, current.Started)
	local drops = getDrops(node, info, streak)
	broadcastHit(node, takeHit(node, info))

	local gained = {}
	local overflow = {}
	for _, drop in drops do
		local itemId = ItemsList.GetItemId(drop.Resource)
		if itemId then
			local left = Bag.AddItem(backpack, itemId, drop.Amount)
			table.insert(gained, `+{drop.Amount} {drop.Resource}`)
			if left > 0 then
				table.insert(overflow, { UniqueID = itemId, Quantity = left })
			end
		end
	end

	-- Foraging berry bushes trains Herbalism
	if info.Id == HERB_NODE then
		ProfessionController.AddXp(player, "Herbalism", ProfessionData.XP.Herb)
	end

	-- A crafted tool wears down with every gather (starter tools don't)
	local _, stack = getBestTool(player, info.Tool)
	if stack then
		wearTool(player, backpack, stack)
	end

	local text = if #gained > 0 then table.concat(gained, ", ") else "Nothing inside"
	if streak > 0 then
		text ..= ` (streak x{streak + 1})`
	end
	if #overflow > 0 then
		-- Only part of the yield fit; the rest goes to the Town Hall mailbox
		MailboxController.Send(player, {
			From = "Lost & Found",
			Title = "Backpack full - sent to your mailbox",
			Body = `Some of what you gathered from a {info.Name} didn't fit in your backpack.`,
			Items = overflow,
		})
		return true, `{text} (extra sent to your mailbox)`
	end
	ColonyController.Sync(player)

	return true, text
end

function GatherController.Start()
	if started then
		return
	end
	started = true

	-- Created up front so clients can listen before the first hit
	Net:RemoteEvent("NodeHit")
	Net:RemoteEvent("ToolWear")
	Net:Handle("BeginGather", onBeginGather)
	Net:Handle("FinishGather", onFinishGather)
	Net:Connect("CancelGather", function(player: Player)
		pending[player] = nil
	end)

	Players.PlayerRemoving:Connect(function(player)
		pending[player] = nil
		streaks[player] = nil
	end)
end

return GatherController
