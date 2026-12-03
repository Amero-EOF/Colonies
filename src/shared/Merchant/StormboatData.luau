--!strict

const Shared = script.Parent.Parent

const BuildingModels = require(Shared.Buildings.BuildingModels)
const BuildingPlacement = require(Shared.Buildings.BuildingPlacement)
const ColonyTypes = require(Shared.Colony.ColonyTypes)
const MerchantData = require(Shared.Merchant.MerchantData)
const WeatherData = require(Shared.Weather.WeatherData)

type SavedBuilding = ColonyTypes.SavedBuilding
type Offer = MerchantData.Offer

-- Studs between the Town Hall's left side and the ship's centre line (the travelling
-- merchant prefers the right side, so the ship takes the left)
const SIDE_GAP = 24
-- Studs the ship's Root (hull bottom centre) hovers above the ground
const STORMBOAT_HOVER = 8

-- Rare and exotic goods at premium prices (Stormboat only, separate from the merchant)
const OFFERS: { Offer } = {
	{
		Id = "StormSword",
		ItemType = "Sword",
		Description = "A blade forged in the storm. Hold it and click raiders to strike them down.",
		Price = { Ore = 30, Stone = 40 },
	},
	{
		Id = "StormCompass",
		ItemType = "ItemCompass",
		Description = "Sky-sailor's compass: hold it and pick an item to see which storages have it.",
		Price = { Ore = 15, Wood = 40 },
	},
	{
		Id = "StormSalmon",
		ItemType = "Salmon",
		Quantity = 5,
		Description = "Salmon from far-off skies. Your colonists can eat it.",
		Price = { Food = 25, Wood = 20 },
	},
	{
		Id = "StormPike",
		ItemType = "Pike",
		Quantity = 5,
		Description = "Pike caught where the storm clouds meet the sea.",
		Price = { Food = 25, Stone = 20 },
	},
	{
		Id = "StormBakedClay",
		ItemType = "BakedClay",
		Quantity = 10,
		Description = "Kiln-fired clay from a distant colony. Ready to build with.",
		Price = { Stone = 30, Wood = 30 },
	},
	{
		Id = "StormPotatoSeeds",
		ItemType = "PotatoSeeds",
		Quantity = 16,
		Description = "A sack of storm-hardy seed potatoes for your Farmer.",
		Price = { Food = 20, Wood = 30 },
	},
}

-- The Stormboat: a flying trader ship that hovers beside every Town Hall while the weather has
-- Stormboat (Storm) and flies off when the weather changes. Shared by server (buy reach check)
-- and client (drawing). Presence is the workspace Weather attribute, so there's no extra state.
const StormboatData = {}

StormboatData.OFFERS = OFFERS
StormboatData.NAME = "Stormboat Trader"
StormboatData.STORMBOAT_HOVER = STORMBOAT_HOVER
-- Blockbench template in ReplicatedStorage: PrimaryPart Root (hull bottom centre, front -Z),
-- Attachment TradePrompt (gangplank foot, ground level), PropellerL/PropellerR, Balloon
StormboatData.MODEL_NAME = "Stormboat"
-- Studs the Trade prompt reaches from the gangplank foot
StormboatData.TRADE_REACH = 12
-- Server buy check: studs (X/Z) from the ship's centre the player may stand (covers the hull)
StormboatData.SHIP_REACH = 40
-- Studs above the hover spot the ship flies in from / out to, and how long that takes
StormboatData.FLY_HEIGHT = 160
StormboatData.FLY_TIME = 6
StormboatData.BUY_REMOTE = "BuyFromStormboat"

function StormboatData.GetOffer(id: string): Offer?
	for _, offer in OFFERS do
		if offer.Id == id then
			return offer
		end
	end
	return nil
end

-- True while the current weather brings the Stormboat
function StormboatData.IsWeatherPresent(): boolean
	return WeatherData.GetCurrent().Stormboat
end

-- World CFrame of the ship's Root while it hovers (STORMBOAT_HOVER above the ground, beside the
-- Town Hall's left side, facing the Town Hall's front). nil until the Town Hall is built.
function StormboatData.GetSpot(buildings: { SavedBuilding }): CFrame?
	local townHall: SavedBuilding? = nil
	for _, saved in buildings do
		if saved.Id == "TownHall" and saved.Level >= 1 then
			townHall = saved
		end
	end
	local placement = townHall and townHall.Placement
	if not townHall or not placement then
		return nil
	end
	local base = BuildingPlacement.ToCFrame(placement)
	local footprint = BuildingModels.GetFootprint(townHall.Id, townHall.Level)
	return base * CFrame.new(-(footprint.X / 2 + SIDE_GAP), STORMBOAT_HOVER, 0)
end

return StormboatData
