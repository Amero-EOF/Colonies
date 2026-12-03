--!strict

-- Players fish the wild rivers and lakes with a Fishing Rod: cast at the water, wait for a bite,
-- then reel in before the fish gets away. Deeper into the wilds bites rarer fish.
const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared
const Systems = script.Parent.Parent

const Net = require(Packages.Net)
const EquipmentData = require(Shared.Equipment.EquipmentData)
const FishData = require(Shared.Fish.FishData)
const InventoryTypes = require(Shared.Inventory.InventoryTypes)
const ItemsList = require(Shared.Inventory.ItemsList)
const ProfessionData = require(Shared.Profession.ProfessionData)
const ResourceData = require(Shared.Resources.ResourceData)
const WildTerrain = require(Shared.Wilds.WildTerrain)
const ColonyController = require(Systems.Colony.ColonyController)
const MailboxController = require(Systems.Colony.MailboxController)
const Bag = require(Systems.Inventory.Components.Bag)
const InventoryController = require(Systems.Inventory.InventoryController)
const ProfessionController = require(Systems.Profession.ProfessionController)

type Cast = {
	Target: Vector3,
	BiteAt: number,
	Fish: FishData.FishId,
}

-- Slack for the bite reaching the client and the click coming back
const LATENCY_TOLERANCE = 0.35
-- Extra reach on top of FISH_RANGE for movement lag
const RANGE_TOLERANCE = 6
-- Studs below the surface the target is checked for water
const WATER_PROBE = 1.5
const MAX_FISH_LEVEL = 3

const FishingController = {}

const casts: { [Player]: Cast } = {}
const rng = Random.new()
local started = false

local function getRoot(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function isWater(position: Vector3): boolean
	local probe = position - Vector3.new(0, WATER_PROBE, 0)
	local region = Region3.new(probe - Vector3.one, probe + Vector3.one):ExpandToGrid(4)
	local materials = workspace.Terrain:ReadVoxels(region, 4)
	return materials[1][1][1] == Enum.Material.Water
end

local function isInReach(player: Player, target: Vector3): boolean
	local root = getRoot(player)
	if not root then
		return false
	end
	local offset = target - root.Position
	return Vector2.new(offset.X, offset.Z).Magnitude <= ResourceData.FISH_RANGE + RANGE_TOLERANCE
end

-- Hut-style fish level from how deep into the wilds the cast lands
local function getLevel(target: Vector3): number
	local layout = WildTerrain.Find(target)
	if not layout then
		return 1
	end
	local point = WildTerrain.ToLocal(layout, target)
	local richness = WildTerrain.GetRichness(layout, point.X, point.Y)
	return math.clamp(1 + math.floor(richness * MAX_FISH_LEVEL), 1, MAX_FISH_LEVEL)
end

-- Fishing needs a rod somewhere in the backpack (it's never held)
local function hasRod(backpack: InventoryTypes.Bag): boolean
	for _, stack in backpack.Items do
		local tool = EquipmentData.GetTool(ItemsList.GetItemName(stack.UniqueID))
		if tool and tool.Kind == "Rod" then
			return true
		end
	end
	return false
end

local function onCast(player: Player, target: unknown): (boolean, string?)
	casts[player] = nil
	if typeof(target) ~= "Vector3" then
		return false, "Cast at the water"
	end
	if not isInReach(player, target) then
		return false, "Too far to cast"
	end
	if not isWater(target) then
		return false, "Cast at the water"
	end

	local data = ColonyController.GetData(player)
	local backpack = data and InventoryController.GetBackpack(data)
	if not backpack then
		return false, "Colony not loaded"
	end
	if not hasRod(backpack) then
		return false, "Needs a Fishing Rod in your inventory"
	end

	local cast: Cast = {
		Target = target,
		BiteAt = os.clock()
			+ rng:NextNumber(ResourceData.BITE_TIME.Min, ResourceData.BITE_TIME.Max),
		Fish = FishData.Pick(getLevel(target), rng:NextNumber()),
	}
	casts[player] = cast

	task.delay(cast.BiteAt - os.clock(), function()
		if casts[player] == cast then
			Net:RemoteEvent("FishBite"):FireClient(player)
		end
	end)

	return true, nil
end

local function onReel(player: Player): (boolean, string)
	local cast = casts[player]
	casts[player] = nil
	if not cast then
		return false, "Not fishing"
	end

	local now = os.clock()
	if now < cast.BiteAt then
		return false, "Too soon - nothing on the line"
	end
	if now > cast.BiteAt + ResourceData.BITE_WINDOW + LATENCY_TOLERANCE then
		return false, "It got away..."
	end
	if not isInReach(player, cast.Target) then
		return false, "Line snapped"
	end

	local data = ColonyController.GetData(player)
	local backpack = data and InventoryController.GetBackpack(data)
	local itemId = ItemsList.GetItemId(cast.Fish)
	if not backpack or not itemId then
		return false, "Can't fish"
	end

	ProfessionController.AddXp(player, "Fishing", ProfessionData.XP.Fish)
	if Bag.AddItem(backpack, itemId, 1) > 0 then
		MailboxController.Send(player, {
			From = "Lost & Found",
			Title = "Backpack full - sent to your mailbox",
			Body = `The {cast.Fish} you caught didn't fit in your backpack.`,
			Items = { { UniqueID = itemId, Quantity = 1 } },
		})
		return true, `Caught a {cast.Fish}! (sent to your mailbox)`
	end
	ColonyController.Sync(player)

	return true, `Caught a {cast.Fish}!`
end

function FishingController.Start()
	if started then
		return
	end
	started = true

	Net:RemoteEvent("FishBite")
	Net:Handle("CastLine", onCast)
	Net:Handle("ReelIn", onReel)
	Net:Connect("CancelFishing", function(player: Player)
		casts[player] = nil
	end)

	Players.PlayerRemoving:Connect(function(player)
		casts[player] = nil
	end)
end

return FishingController
