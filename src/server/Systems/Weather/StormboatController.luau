--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared
const Packages = ReplicatedStorage.Packages
const Systems = script.Parent.Parent

const Net = require(Packages.Net)
const ItemsList = require(Shared.Inventory.ItemsList)
const MerchantData = require(Shared.Merchant.MerchantData)
const StormboatData = require(Shared.Merchant.StormboatData)
const ColonyController = require(Systems.Colony.ColonyController)
const ColonyLog = require(Systems.Colony.Components.ColonyLog)
const MailboxController = require(Systems.Colony.MailboxController)
const Bag = require(Systems.Inventory.Components.Bag)
const InventoryController = require(Systems.Inventory.InventoryController)

-- Extra studs the server allows past the ship's reach (lag)
const REACH_TOLERANCE = 6

-- The Stormboat trader's shop. It's there whenever the server-wide weather has Stormboat (the
-- client draws the ship from the workspace Weather attribute), so this only handles buying.
const StormboatController = {}

local started = false

local function getRoot(player: Player): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- "Buy" in the Stormboat shop: pays the premium price from the backpack, item into the backpack
-- (or the Town Hall mailbox when it doesn't fit)
local function onBuy(player: Player, offerId: unknown): (boolean, string)
	local offer = if typeof(offerId) == "string" then StormboatData.GetOffer(offerId) else nil
	if not offer then
		return false, "The Stormboat doesn't sell that"
	end
	if not StormboatData.IsWeatherPresent() then
		return false, "The Stormboat isn't here"
	end
	local data = ColonyController.GetData(player)
	if not data then
		return false, "Colony not loaded"
	end

	local spot = StormboatData.GetSpot(data.Buildings)
	local root = getRoot(player)
	if not spot or not root then
		return false, "Stand next to the Stormboat"
	end
	local offset = spot.Position - root.Position
	if Vector2.new(offset.X, offset.Z).Magnitude > StormboatData.SHIP_REACH + REACH_TOLERANCE then
		return false, "Stand next to the Stormboat"
	end

	local item = ItemsList.GetItemByItemType(offer.ItemType)
	local backpack = InventoryController.GetBackpack(data)
	if not item or not backpack then
		return false, "Can't buy that right now"
	end
	for itemType, amount in offer.Price do
		local id = ItemsList.GetItemId(itemType)
		if not id or Bag.CountItem(backpack, id) < amount then
			return false, `You need {MerchantData.DescribePrice(offer)}`
		end
	end

	-- Pay first, so a full backpack can't block the payment's room
	for itemType, amount in offer.Price do
		local id = ItemsList.GetItemId(itemType)
		if id then
			Bag.RemoveItem(backpack, id, amount)
		end
	end
	local quantity = offer.Quantity or 1
	local name = ItemsList.GetDisplayName(item.UniqueID) or offer.ItemType
	local bought = if quantity > 1 then `{quantity} {name}` else `a {name}`
	local left = Bag.AddItem(backpack, item.UniqueID, quantity)

	ColonyLog.Add(data, `Bought {bought} from the Stormboat trader`)
	if left > 0 then
		MailboxController.Send(player, {
			From = StormboatData.NAME,
			Title = "Backpack full - sent to your mailbox",
			Body = `Your {name} didn't fit in your backpack, so I dropped it here.`,
			Items = { { UniqueID = item.UniqueID, Quantity = left } },
		})
		return true, "Backpack full - sent to your mailbox"
	end
	ColonyController.Sync(player)
	return true, `Bought {bought}`
end

function StormboatController.Start()
	if started then
		return
	end
	started = true

	Net:Handle(StormboatData.BUY_REMOTE, onBuy)
end

return StormboatController
