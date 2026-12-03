--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared

const vide = require(Packages.vide)
const Net = require(Packages.Net)
const BuildingUnlocks = require(Shared.Buildings.BuildingUnlocks)
const RecipeData = require(Shared.Crafting.RecipeData)
const ItemsList = require(Shared.Inventory.ItemsList)
const ProfessionData = require(Shared.Profession.ProfessionData)
const ColonyStore = require(script.Parent.Parent.Parent.Colony.ColonyStore)
const WorkOrderMaterials = require(script.Parent.Parent.Parent.Colony.WorkOrderMaterials)
const Style = require(script.Parent.ProfessionStyle)

const create = vide.create
const source = vide.source
const show = vide.show
const untrack = vide.untrack

type Recipe = RecipeData.Recipe

const WIDTH = 600
const HEIGHT = 460
const LIST_WIDTH = 240
const ROW_HEIGHT = 22
const MAX_AMOUNT = 20

-- "General" or a profession id
type TabId = string

local busy = false

local function workshopLevel(): number
	const saved = ColonyStore.GetBuilding("Workshop")
	return if saved and BuildingUnlocks.IsBuilt(saved.Id, saved.Level) then saved.Level else 0
end

local function itemName(item: string): string
	const id = ItemsList.GetItemId(item)
	return (id and ItemsList.GetDisplayName(id)) or item
end

local function owned(item: string): number
	const id = ItemsList.GetItemId(item)
	return if id then WorkOrderMaterials.CountItem(ColonyStore.Inventory().Bags[1], id) else 0
end

-- How many times the backpack can pay for the recipe
local function craftable(recipe: Recipe): number
	local most = math.huge
	for _, input in recipe.Inputs do
		most = math.min(most, math.floor(owned(input.Item) / input.Count))
	end
	return if most == math.huge then 0 else most
end

-- Why the recipe can't be crafted yet, or nil when it's unlocked
local function lockReason(recipe: Recipe): string?
	if not RecipeData.IsUnlocked(recipe, workshopLevel()) then
		return `Needs Workshop level {recipe.Tier}`
	elseif not RecipeData.MeetsProfession(recipe, ColonyStore.Professions()) then
		const profession = recipe.Profession and ProfessionData.Get(recipe.Profession)
		return `Needs {if profession then profession.Name else "?"} level {RecipeData.GetLevel(
			recipe
		)}`
	end
	return nil
end

-- The two specialization slots: learned slot professions in ORDER (nil = empty slot)
local function specializations(): { string? }
	const state = ColonyStore.Professions()
	local list: { string? } = {}
	for _, id in ProfessionData.ORDER do
		const profession = ProfessionData.Get(id)
		if state[id] and profession and not profession.Free then
			table.insert(list, id)
		end
	end
	return { list[1], list[2] }
end

local function craft(recipe: Recipe, amount: number)
	if busy then
		return
	end
	busy = true
	local made = 0
	local failure: string? = nil
	for _ = 1, amount do
		const ok, success, err = pcall(Net.Invoke, Net, "Craft", recipe.Id)
		if not ok then
			failure = "Couldn't reach the Workshop"
			break
		elseif not success then
			failure = if typeof(err) == "string" then err else "Couldn't craft that"
			break
		end
		made += 1
	end
	busy = false
	if made > 0 then
		ColonyStore.Notify(`Crafted {made * recipe.Output.Count} {itemName(recipe.Output.Item)}`)
	end
	if failure then
		ColonyStore.Notify(failure)
	end
end

local function recipeRow(recipe: Recipe, selected: vide.Source<Recipe?>)
	return create("TextButton")({
		Name = recipe.Id,
		Size = UDim2.new(1, 0, 0, ROW_HEIGHT),
		AutoButtonColor = false,
		BackgroundColor3 = Style.SELECTED_COLOR,
		BackgroundTransparency = function()
			return if selected() == recipe then 0.2 else 1
		end,
		Text = "",
		Activated = function()
			selected(recipe)
		end,
		Style.Label({
			Text = function()
				const count = if lockReason(recipe) then 0 else craftable(recipe)
				return if count > 0 then `  {recipe.Name} [{count}]` else `  {recipe.Name}`
			end,
			Size = UDim2.new(1, -44, 1, 0),
			Position = UDim2.fromOffset(4, 0),
			Color = function()
				return if lockReason(recipe)
					then Style.LOCKED_COLOR
					elseif craftable(recipe) > 0 then Style.GOOD_COLOR
					else Style.TEXT_COLOR
			end,
		}),
		Style.Label({
			Text = if recipe.Profession
				then `Lv {RecipeData.GetLevel(recipe)}`
				else `T{recipe.Tier}`,
			Size = UDim2.new(0, 40, 1, 0),
			Position = UDim2.new(1, -44, 0, 0),
			Color = Style.MUTED_COLOR,
			TextSize = 12,
			XAlignment = Enum.TextXAlignment.Right,
		}),
	})
end

-- Recipe list grouped under category headers
local function recipeList(recipes: { Recipe }, selected: vide.Source<Recipe?>)
	local children = {}
	local order = 0
	for _, category in RecipeData.CATEGORIES do
		local header = false
		for _, recipe in recipes do
			if RecipeData.GetCategory(recipe) ~= category then
				continue
			end
			if not header then
				header = true
				order += 1
				table.insert(
					children,
					Style.Label({
						Name = category,
						Text = category,
						LayoutOrder = order,
						Color = Style.HEADER_COLOR,
						Bold = true,
						Size = UDim2.new(1, 0, 0, ROW_HEIGHT),
					})
				)
			end
			order += 1
			local row = recipeRow(recipe, selected)
			row.LayoutOrder = order
			table.insert(children, row)
		end
	end
	if #recipes == 0 then
		table.insert(children, Style.Label({ Text = "No recipes yet.", Color = Style.MUTED_COLOR }))
	end
	return children
end

local function reagentRow(input: RecipeData.Ingredient, layoutOrder: number)
	return create("Frame")({
		Name = input.Item,
		LayoutOrder = layoutOrder,
		Size = UDim2.new(0.5, -4, 0, 40),
		BackgroundColor3 = Style.INSET_COLOR,
		Style.Stroke(),
		create("Frame")({
			Position = UDim2.fromOffset(4, 4),
			Size = UDim2.fromOffset(32, 32),
			BackgroundTransparency = 1,
			Style.Icon(itemName(input.Item), 32),
		}),
		Style.Label({
			Text = itemName(input.Item),
			Position = UDim2.fromOffset(42, 3),
			Size = UDim2.new(1, -46, 0, 17),
			TextSize = 13,
		}),
		Style.Label({
			Text = function()
				return `{owned(input.Item)} / {input.Count}`
			end,
			Position = UDim2.fromOffset(42, 20),
			Size = UDim2.new(1, -46, 0, 16),
			TextSize = 12,
			Color = function()
				return if owned(input.Item) >= input.Count
					then Style.GOOD_COLOR
					else Style.LOCKED_COLOR
			end,
		}),
	})
end

local function details(recipe: Recipe)
	local amount = source(1)
	local canCraft = function(): boolean
		return lockReason(recipe) == nil and craftable(recipe) >= amount()
	end
	local reagents = {}
	for index, input in recipe.Inputs do
		table.insert(reagents, reagentRow(input, index))
	end
	return create("Frame")({
		Name = "Details",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,

		Style.Icon(itemName(recipe.Output.Item), 52),
		Style.Label({
			Text = if recipe.Output.Count > 1
				then `{recipe.Name} x{recipe.Output.Count}`
				else recipe.Name,
			Position = UDim2.fromOffset(62, 2),
			Size = UDim2.new(1, -62, 0, 22),
			Color = Style.GOLD_COLOR,
			TextSize = 17,
			Bold = true,
		}),
		Style.Label({
			Text = function()
				return lockReason(recipe) or "Unlocked"
			end,
			Position = UDim2.fromOffset(62, 28),
			Size = UDim2.new(1, -62, 0, 18),
			TextSize = 13,
			Color = function()
				return if lockReason(recipe) then Style.LOCKED_COLOR else Style.GOOD_COLOR
			end,
		}),
		Style.Label({
			Text = recipe.Description or `Crafted at the Workshop (tier {recipe.Tier}).`,
			Position = UDim2.fromOffset(0, 62),
			Size = UDim2.new(1, 0, 0, 0),
			Color = Style.MUTED_COLOR,
			TextSize = 13,
			AutoY = true,
		}),
		Style.Label({
			Text = "Reagents:",
			Position = UDim2.fromOffset(0, 104),
			Color = Style.HEADER_COLOR,
			Bold = true,
		}),
		create("Frame")({
			Name = "Reagents",
			Position = UDim2.fromOffset(0, 126),
			Size = UDim2.new(1, 0, 0, 140),
			BackgroundTransparency = 1,
			create("UIGridLayout")({
				CellSize = UDim2.new(0.5, -4, 0, 40),
				CellPadding = UDim2.fromOffset(8, 6),
				SortOrder = Enum.SortOrder.LayoutOrder,
			}),
			reagents,
		}),

		create("Frame")({
			Name = "Create",
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.fromScale(0, 1),
			Size = UDim2.new(1, 0, 0, 28),
			BackgroundTransparency = 1,
			Style.Button({
				Name = "Less",
				Text = "-",
				Size = UDim2.fromOffset(24, 26),
				OnClick = function()
					amount(math.max(1, amount() - 1))
				end,
			}),
			create("TextLabel")({
				Name = "Amount",
				Position = UDim2.fromOffset(28, 0),
				Size = UDim2.fromOffset(36, 26),
				BackgroundColor3 = Style.INSET_COLOR,
				FontFace = Style.BOLD_FONT,
				TextColor3 = Style.TEXT_COLOR,
				TextSize = 14,
				Text = function()
					return tostring(amount())
				end,
				Style.Stroke(),
			}),
			Style.Button({
				Name = "More",
				Text = "+",
				Position = UDim2.fromOffset(68, 0),
				Size = UDim2.fromOffset(24, 26),
				OnClick = function()
					amount(math.min(MAX_AMOUNT, amount() + 1))
				end,
			}),
			Style.Button({
				Name = "CreateAll",
				Text = "Create All",
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -96, 0, 0),
				Size = UDim2.fromOffset(90, 26),
				Enabled = function()
					return lockReason(recipe) == nil and craftable(recipe) > 0
				end,
				OnClick = function()
					task.spawn(craft, recipe, math.min(MAX_AMOUNT, craftable(recipe)))
				end,
			}),
			Style.Button({
				Name = "Create",
				Text = "Create",
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.fromScale(1, 0),
				Size = UDim2.fromOffset(90, 26),
				Enabled = canCraft,
				OnClick = function()
					task.spawn(craft, recipe, amount())
				end,
			}),
		}),
	})
end

-- Header under the tabs: Workshop level, or the profession's level and XP bar
local function header(tab: () -> TabId)
	local progress = function()
		return ColonyStore.Professions()[tab()]
	end
	return create("Frame")({
		Name = "Header",
		Position = UDim2.fromOffset(0, 32),
		Size = UDim2.new(1, 0, 0, 22),
		BackgroundTransparency = 1,
		Style.Label({
			Text = function()
				if tab() == "General" then
					return `Workshop level {workshopLevel()}`
				end
				const profession = ProfessionData.Get(tab())
				const current = progress()
				return `{if profession then profession.Name else tab()}  -  Level {if current
					then current.Level
					else 0}`
			end,
			Size = UDim2.new(0, 220, 1, 0),
			Color = Style.GOLD_COLOR,
			Bold = true,
		}),
		show(function()
			return tab() ~= "General"
		end, function()
			return Style.Bar({
				Position = UDim2.fromOffset(230, 2),
				Size = UDim2.new(1, -230, 0, 18),
				Text = function()
					const current = progress()
					if not current then
						return ""
					end
					const need = ProfessionData.XpToNext(current.Level)
					return if need == 0 then "Max level" else `{current.Xp} / {need}`
				end,
				Fill = function()
					const current = progress()
					if not current then
						return 0
					end
					const need = ProfessionData.XpToNext(current.Level)
					return if need == 0 then 1 else current.Xp / need
				end,
			})
		end),
	})
end

-- The Workshop's crafting window: General recipes plus one tab per specialization
local function CraftingWindow()
	local tab = source("General" :: TabId)
	local selected = source(nil :: Recipe?)

	local function close()
		ColonyStore.CraftingOpen(false)
	end

	local function tabButton(slot: number)
		local id = function(): string?
			return if slot == 0 then "General" else specializations()[slot]
		end
		return Style.Tab({
			LayoutOrder = slot,
			Text = function()
				const current = id()
				if slot == 0 then
					return "General"
				end
				const profession = current and ProfessionData.Get(current)
				return if profession then profession.Name else "Not learned"
			end,
			Active = function()
				return id() ~= nil and tab() == id()
			end,
			Enabled = function()
				return id() ~= nil
			end,
			OnClick = function()
				const current = id()
				if current and current ~= tab() then
					tab(current)
					selected(nil)
				end
			end,
		})
	end

	return show(ColonyStore.CraftingOpen, function()
		return Style.Window({
			Name = "CraftingWindow",
			Title = "Crafting",
			Size = UDim2.fromOffset(WIDTH, HEIGHT),
			OnClose = close,
			Children = {
				create("Frame")({
					Name = "Tabs",
					Size = UDim2.new(1, 0, 0, 26),
					BackgroundTransparency = 1,
					create("UIListLayout")({
						FillDirection = Enum.FillDirection.Horizontal,
						Padding = UDim.new(0, 6),
						SortOrder = Enum.SortOrder.LayoutOrder,
					}),
					tabButton(0),
					tabButton(1),
					tabButton(2),
				}),

				header(tab),

				create("ScrollingFrame")({
					Name = "Recipes",
					Position = UDim2.fromOffset(0, 60),
					Size = UDim2.new(0, LIST_WIDTH, 1, -60),
					BackgroundColor3 = Style.INSET_COLOR,
					AutomaticCanvasSize = Enum.AutomaticSize.Y,
					CanvasSize = UDim2.new(),
					ScrollBarThickness = 6,
					ScrollBarImageColor3 = Style.TRIM_COLOR,
					Style.Stroke(),
					create("UIPadding")({
						PaddingTop = UDim.new(0, 4),
						PaddingLeft = UDim.new(0, 4),
						PaddingRight = UDim.new(0, 10),
					}),
					create("UIListLayout")({ SortOrder = Enum.SortOrder.LayoutOrder }),
					function()
						const current = tab()
						return untrack(function()
							return recipeList(
								RecipeData.GetByProfession(
									if current == "General" then nil else current
								),
								selected
							)
						end)
					end,
				}),

				create("Frame")({
					Name = "DetailPane",
					Position = UDim2.fromOffset(LIST_WIDTH + 10, 60),
					Size = UDim2.new(1, -(LIST_WIDTH + 10), 1, -60),
					BackgroundColor3 = Style.INSET_COLOR,
					Style.Stroke(),
					create("UIPadding")({
						PaddingTop = UDim.new(0, 8),
						PaddingBottom = UDim.new(0, 8),
						PaddingLeft = UDim.new(0, 8),
						PaddingRight = UDim.new(0, 8),
					}),
					function()
						const recipe = selected()
						return untrack(function()
							return if recipe
								then details(recipe)
								else Style.Label({
									Text = "Select a recipe.",
									Color = Style.MUTED_COLOR,
								})
						end)
					end,
				}),
			},
		})
	end)
end

return CraftingWindow
