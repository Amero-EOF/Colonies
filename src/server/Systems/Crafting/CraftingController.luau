--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared
const Packages = ReplicatedStorage.Packages
const Systems = script.Parent.Parent

const Net = require(Packages.Net)
const BuildingUnlocks = require(Shared.Buildings.BuildingUnlocks)
const ColonyTypes = require(Shared.Colony.ColonyTypes)
const RecipeData = require(Shared.Crafting.RecipeData)
const EquipmentData = require(Shared.Equipment.EquipmentData)
const ItemsList = require(Shared.Inventory.ItemsList)
const ProfessionData = require(Shared.Profession.ProfessionData)
const ColonyController = require(Systems.Colony.ColonyController)
const ColonyLog = require(Systems.Colony.Components.ColonyLog)
const MailboxController = require(Systems.Colony.MailboxController)
const Bag = require(Systems.Inventory.Components.Bag)
const InventoryController = require(Systems.Inventory.InventoryController)
const ProfessionController = require(Systems.Profession.ProfessionController)

type ColonyData = ColonyTypes.ColonyData
type SavedBuilding = ColonyTypes.SavedBuilding
type Recipe = RecipeData.Recipe

const WORKSHOP = "Workshop"
-- Non-equipment outputs that still count as smithing (metal)
const METAL_OUTPUTS = table.freeze({ Copper = true })

-- Players craft at their Workshop: a recipe takes its inputs from the backpack and gives its
-- output back to it. A recipe of tier N needs the Workshop at level N or higher.
const CraftingController = {}

local started = false

local function getWorkshop(data: ColonyData): SavedBuilding?
	for _, saved in data.Buildings do
		if saved.Id == WORKSHOP then
			return saved
		end
	end
	return nil
end

-- "3 Planks" / "Planks"
local function describe(itemType: string, count: number): string
	local id = ItemsList.GetItemId(itemType)
	local name = (id and ItemsList.GetDisplayName(id)) or itemType
	return if count > 1 then `{count} {name}` else name
end

local function describeInputs(recipe: Recipe): string
	local parts = {}
	for _, input in recipe.Inputs do
		table.insert(parts, describe(input.Item, input.Count))
	end
	return table.concat(parts, ", ")
end

-- Tools, armor and metal train Smithing
local function isSmithing(recipe: Recipe): boolean
	const item = recipe.Output.Item
	return EquipmentData.GetTool(item) ~= nil
		or EquipmentData.GetArmor(item) ~= nil
		or (METAL_OUTPUTS :: { [string]: boolean })[item] == true
end

-- "Craft" in the Workshop panel: one batch of the recipe into the backpack
local function onCraft(player: Player, recipeId: unknown): (boolean, string)
	local recipe = if typeof(recipeId) == "string" then RecipeData.GetRecipe(recipeId) else nil
	if not recipe then
		return false, "Unknown recipe"
	end
	local data = ColonyController.GetData(player)
	if not data then
		return false, "Colony not loaded"
	end

	local workshop = getWorkshop(data)
	if not workshop or not BuildingUnlocks.IsBuilt(workshop.Id, workshop.Level) then
		return false, "Finish building the Workshop to craft"
	end
	if not RecipeData.IsUnlocked(recipe, workshop.Level) then
		return false, `Upgrade the Workshop to level {recipe.Tier}`
	end
	if not RecipeData.MeetsProfession(recipe, data.Professions) then
		const profession = recipe.Profession and ProfessionData.Get(recipe.Profession)
		const name = if profession then profession.Name else "that profession"
		return false, `Needs {name} level {RecipeData.GetLevel(recipe)}`
	end
	if not ColonyController.IsNear(player, workshop) then
		return false, "Stand next to the Workshop"
	end

	local backpack = InventoryController.GetBackpack(data)
	local output = ItemsList.GetItemByItemType(recipe.Output.Item)
	if not backpack or not output then
		return false, "Can't craft that right now"
	end
	for _, input in recipe.Inputs do
		local id = ItemsList.GetItemId(input.Item)
		if not id or Bag.CountItem(backpack, id) < input.Count then
			return false, `You need {describeInputs(recipe)}`
		end
	end

	for _, input in recipe.Inputs do
		local id = ItemsList.GetItemId(input.Item)
		if id then
			Bag.RemoveItem(backpack, id, input.Count)
		end
	end
	-- A full backpack doesn't stop crafting: what doesn't fit goes to the Town Hall mailbox
	local left = Bag.AddItem(backpack, output.UniqueID, recipe.Output.Count)
	local crafted = describe(recipe.Output.Item, recipe.Output.Count)

	ColonyLog.Add(data, `Crafted {crafted} at the Workshop`)
	if isSmithing(recipe) then
		ProfessionController.AddXp(player, "Smithing", ProfessionData.XP.Smith)
	elseif recipe.Profession then
		ProfessionController.AddXp(player, recipe.Profession, ProfessionData.XP.Craft)
	end
	if left > 0 then
		MailboxController.Send(player, {
			From = "Workshop",
			Title = "Backpack full - sent to your mailbox",
			Body = `Your {crafted} didn't fit in your backpack, so it was sent here.`,
			Items = { { UniqueID = output.UniqueID, Quantity = left } },
		})
		return true, "Backpack full - sent to your mailbox"
	end
	ColonyController.Sync(player)
	return true, `Crafted {crafted}`
end

function CraftingController.Start()
	if started then
		return
	end
	started = true

	Net:Handle("Craft", onCraft)
end

return CraftingController
