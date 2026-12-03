--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const UserInputService = game:GetService("UserInputService")

const Shared = ReplicatedStorage.Shared

const vide = require(ReplicatedStorage.Packages.vide)
const RecipeData = require(Shared.Crafting.RecipeData)
const ProfessionData = require(Shared.Profession.ProfessionData)
const ColonyStore = require(script.Parent.Parent.Parent.Colony.ColonyStore)
const Style = require(script.Parent.ProfessionStyle)

const create = vide.create
const source = vide.source
const show = vide.show
const cleanup = vide.cleanup
const untrack = vide.untrack

type Recipe = RecipeData.Recipe

const TOGGLE_KEY = Enum.KeyCode.K
const ROW_HEIGHT = 40

local function recipeRow(recipe: Recipe, profession: string, layoutOrder: number)
	local unlocked = function(): boolean
		const progress = ColonyStore.Professions()[profession]
		return progress ~= nil and progress.Level >= RecipeData.GetLevel(recipe)
	end
	return create("Frame")({
		Name = recipe.Id,
		LayoutOrder = layoutOrder,
		Size = UDim2.new(1, 0, 0, ROW_HEIGHT),
		BackgroundColor3 = Style.INSET_COLOR,
		Style.Stroke(),
		create("Frame")({
			Position = UDim2.fromOffset(4, 4),
			Size = UDim2.fromOffset(32, 32),
			BackgroundTransparency = 1,
			Style.Icon(recipe.Name, 32),
		}),
		Style.Label({
			Text = recipe.Name,
			Position = UDim2.fromOffset(44, 3),
			Size = UDim2.new(1, -120, 0, 18),
			Bold = true,
			Color = function()
				return if unlocked() then Style.GOOD_COLOR else Style.TEXT_COLOR
			end,
		}),
		Style.Label({
			Text = recipe.Description or "",
			Position = UDim2.fromOffset(44, 21),
			Size = UDim2.new(1, -120, 0, 16),
			TextSize = 12,
			Color = Style.MUTED_COLOR,
		}),
		Style.Label({
			Text = function()
				return if unlocked() then "Unlocked" else `Level {RecipeData.GetLevel(recipe)}`
			end,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -8, 0.5, 0),
			Size = UDim2.fromOffset(70, 18),
			XAlignment = Enum.TextXAlignment.Right,
			Bold = true,
			Color = function()
				return if unlocked() then Style.GOOD_COLOR else Style.LOCKED_COLOR
			end,
		}),
	})
end

-- One profession's page: level, XP bar, then its recipes and their unlock levels
local function page(profession: string)
	const info = ProfessionData.Get(profession)
	local progress = function()
		return ColonyStore.Professions()[profession]
	end
	local rows = {}
	for index, recipe in RecipeData.GetByProfession(profession) do
		table.insert(rows, recipeRow(recipe, profession, index))
	end
	if #rows == 0 then
		table.insert(
			rows,
			Style.Label({ Text = "This profession has no recipes yet.", Color = Style.MUTED_COLOR })
		)
	end

	return create("Frame")({
		Name = profession,
		Size = UDim2.new(1, 0, 1, -32),
		Position = UDim2.fromOffset(0, 32),
		BackgroundTransparency = 1,
		Style.Label({
			Text = function()
				const current = progress()
				return `{if info then info.Name else profession}  -  Level {if current
					then current.Level
					else 0} / {ProfessionData.MAX_LEVEL}`
			end,
			Size = UDim2.new(1, 0, 0, 20),
			Color = Style.GOLD_COLOR,
			TextSize = 15,
			Bold = true,
		}),
		Style.Button({
			Name = "PrimaryButton",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.fromOffset(120, 20),
			Text = function()
				return if ColonyStore.PrimaryProfession() == profession
					then "Primary"
					else "Set as primary"
			end,
			Enabled = function()
				return progress() ~= nil and ColonyStore.PrimaryProfession() ~= profession
			end,
			OnClick = function()
				ColonyStore.PrimaryProfession(profession)
			end,
		}),
		Style.Bar({
			Position = UDim2.fromOffset(0, 24),
			Size = UDim2.new(1, 0, 0, 20),
			Text = function()
				const current = progress()
				if not current then
					return "Not learned"
				end
				const need = ProfessionData.XpToNext(current.Level)
				return if need == 0 then "Max level" else `{current.Xp} / {need} XP`
			end,
			Fill = function()
				const current = progress()
				if not current then
					return 0
				end
				const need = ProfessionData.XpToNext(current.Level)
				return if need == 0 then 1 else current.Xp / need
			end,
		}),
		Style.Label({
			Text = "Recipes",
			Position = UDim2.fromOffset(0, 52),
			Color = Style.HEADER_COLOR,
			Bold = true,
		}),
		create("ScrollingFrame")({
			Name = "Recipes",
			Position = UDim2.fromOffset(0, 74),
			Size = UDim2.new(1, 0, 1, -74),
			BackgroundTransparency = 1,
			AutomaticCanvasSize = Enum.AutomaticSize.Y,
			CanvasSize = UDim2.new(),
			ScrollBarThickness = 6,
			ScrollBarImageColor3 = Style.TRIM_COLOR,
			create("UIPadding")({ PaddingRight = UDim.new(0, 10), PaddingTop = UDim.new(0, 2) }),
			create("UIListLayout")({
				Padding = UDim.new(0, 4),
				SortOrder = Enum.SortOrder.LayoutOrder,
			}),
			rows,
		}),
	})
end

-- Learned professions (in ORDER), the pages this window can show
local function learned(): { string }
	const state = ColonyStore.Professions()
	local list = {}
	for _, id in ProfessionData.ORDER do
		if state[id] then
			table.insert(list, id)
		end
	end
	return list
end

-- K (or the hotbar's Professions button) toggles a window with each learned profession's
-- XP and the recipes it unlocks by level
local function ProfessionsWindow()
	local open = ColonyStore.ProfessionsOpen
	local tab = source(nil :: string?)

	local function toggle()
		open(not open())
	end

	const connection = UserInputService.InputBegan:Connect(function(input, gameProcessed)
		if not gameProcessed and input.KeyCode == TOGGLE_KEY then
			toggle()
		end
	end)
	cleanup(function()
		connection:Disconnect()
	end)

	-- The shown page: the picked tab while it's still learned, else the first learned one
	local current = function(): string?
		const list = learned()
		const picked = tab()
		return if picked and table.find(list, picked) then picked else list[1]
	end

	return {
		show(open, function()
			return Style.Window({
				Name = "ProfessionsWindow",
				Title = "Professions",
				Size = UDim2.fromOffset(440, 420),
				OnClose = function()
					open(false)
				end,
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
						function()
							local tabs = {}
							for index, id in learned() do
								const info = ProfessionData.Get(id)
								table.insert(
									tabs,
									untrack(function()
										return Style.Tab({
											LayoutOrder = index,
											Text = function()
												return if info then info.Name else id
											end,
											Active = function()
												return current() == id
											end,
											Enabled = function()
												return true
											end,
											OnClick = function()
												tab(id)
											end,
										})
									end)
								)
							end
							return tabs
						end,
					}),
					function()
						const id = current()
						return untrack(function()
							return if id
								then page(id)
								else Style.Label({
									Text = "You haven't learned a profession yet. Find a teacher in your colony.",
									Position = UDim2.fromOffset(0, 34),
									Color = Style.MUTED_COLOR,
									AutoY = true,
								})
						end)
					end,
				},
			})
		end),
	}
end

return ProfessionsWindow
