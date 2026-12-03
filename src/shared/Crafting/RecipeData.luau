--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared

const EquipmentData = require(Shared.Equipment.EquipmentData)
const ItemsList = require(Shared.Inventory.ItemsList)
const ProfessionTypes = require(Shared.Profession.ProfessionTypes)

-- An item and how many of it
export type Ingredient = {
	-- ItemsList ItemType
	Item: string,
	Count: number,
}

-- Something the player crafts at the Workshop
export type Recipe = {
	Id: string,
	Name: string,
	-- Workshop level needed (1..MAX_TIER)
	Tier: number,
	-- Taken from the backpack
	Inputs: { Ingredient },
	-- Given to the backpack (overflow goes to the Town Hall mailbox)
	Output: Ingredient,
	-- Specialization recipe: the profession that must be learned (shown in its crafting tab)
	Profession: ProfessionTypes.ProfessionId?,
	-- Profession level needed (Profession recipes only; 1 when nil)
	Level: number?,
	-- Shown in the crafting window's details
	Description: string?,
}

-- List headers in the crafting window, in display order
export type Category = "Tools" | "Armor" | "Materials" | "Provisions"

-- Highest recipe tier; matches the Workshop's MaxLevel
const MAX_TIER = 3

-- By Id. Example:
-- Planks = {
-- 	Id = "Planks",
-- 	Name = "Planks",
-- 	Tier = 1,
-- 	Inputs = { { Item = "Wood", Count = 2 } },
-- 	Output = { Item = "Planks", Count = 4 },
-- },
const RECIPES: { [string]: Recipe } = {}

-- Every tool and armor piece (and the materials the Workshop makes), by output item type
for _, recipe in EquipmentData.RECIPES do
	local id = ItemsList.GetItemId(recipe.Output)
	RECIPES[recipe.Output] = {
		Id = recipe.Output,
		Name = (id and ItemsList.GetDisplayName(id)) or recipe.Output,
		Tier = recipe.Tier,
		Inputs = recipe.Inputs,
		Output = { Item = recipe.Output, Count = recipe.Count },
	}
end

-- Hand-written recipes (the Recipes Studio plugin, tools/recipes, adds and removes entries here).
-- With a Profession they are specialization recipes: need it learned at Level or higher.
const PROFESSION_RECIPES: { Recipe } = {
	{
		Id = "SmokedFish",
		Name = "Smoked Fish",
		Tier = 1,
		Inputs = { { Item = "Salmon", Count = 1 }, { Item = "Wood", Count = 1 } },
		Output = { Item = "Food", Count = 4 },
		Profession = "Fishing",
		Level = 3,
		Description = "Smoke a salmon over wood into hearty rations.",
	},
	{
		Id = "SeedSaving",
		Name = "Seed Saving",
		Tier = 1,
		Inputs = { { Item = "Wheat", Count = 2 } },
		Output = { Item = "WheatSeeds", Count = 3 },
		Profession = "Herbalism",
		Level = 2,
		Description = "Turn spare wheat back into seeds.",
	},
	{
		Id = "EfficientSmelting",
		Name = "Efficient Smelting",
		Tier = 3,
		Inputs = { { Item = "Ore", Count = 2 } },
		Output = { Item = "Copper", Count = 1 },
		Profession = "Smithing",
		Level = 5,
		Description = "Smelt copper from less ore.",
	},
	{
		Id = "ClayReinforcing",
		Name = "Clay Reinforcing",
		Tier = 3,
		Inputs = { { Item = "BakedClay", Count = 3 }, { Item = "Stone", Count = 1 } },
		Output = { Item = "ReinforcedClay", Count = 4 },
		Profession = "Smithing",
		Level = 10,
		Description = "Reinforce clay in bigger batches.",
	},
}
for _, recipe in PROFESSION_RECIPES do
	RECIPES[recipe.Id] = recipe
end

const RecipeData = {}

RecipeData.MAX_TIER = MAX_TIER
RecipeData.CATEGORIES =
	table.freeze({ "Tools", "Armor", "Materials", "Provisions" } :: { Category })
RecipeData.RECIPES = table.freeze(RECIPES)

function RecipeData.GetRecipe(id: string): Recipe?
	return RECIPES[id]
end

-- A recipe of tier N needs the Workshop at level N or higher
function RecipeData.IsUnlocked(recipe: Recipe, level: number): boolean
	return level >= recipe.Tier
end

-- Profession level a recipe needs (1 for General recipes)
function RecipeData.GetLevel(recipe: Recipe): number
	return recipe.Level or 1
end

-- Whether the player's professions allow the recipe (General recipes always do)
function RecipeData.MeetsProfession(recipe: Recipe, state: ProfessionTypes.State): boolean
	if not recipe.Profession then
		return true
	end
	const progress = state[recipe.Profession]
	return progress ~= nil and progress.Level >= RecipeData.GetLevel(recipe)
end

-- The list header a recipe sits under
function RecipeData.GetCategory(recipe: Recipe): Category
	const item = recipe.Output.Item
	if EquipmentData.GetTool(item) then
		return "Tools"
	elseif EquipmentData.GetArmor(item) then
		return "Armor"
	elseif item == "Food" or item == "WheatSeeds" then
		return "Provisions"
	end
	return "Materials"
end

-- A profession's recipes (nil: the General ones), sorted by level, tier, then Name
function RecipeData.GetByProfession(profession: string?): { Recipe }
	local list = {}
	for _, recipe in RECIPES do
		if recipe.Profession == profession then
			table.insert(list, recipe)
		end
	end
	table.sort(list, function(a: Recipe, b: Recipe): boolean
		const levelA, levelB = RecipeData.GetLevel(a), RecipeData.GetLevel(b)
		if levelA ~= levelB then
			return levelA < levelB
		elseif a.Tier ~= b.Tier then
			return a.Tier < b.Tier
		end
		return a.Name < b.Name
	end)
	return list
end

-- Recipes of one tier, sorted by Name
function RecipeData.GetByTier(tier: number): { Recipe }
	local list = {}
	for _, recipe in RECIPES do
		if recipe.Tier == tier then
			table.insert(list, recipe)
		end
	end
	table.sort(list, function(a: Recipe, b: Recipe): boolean
		return a.Name < b.Name
	end)
	return list
end

return table.freeze(RecipeData)
