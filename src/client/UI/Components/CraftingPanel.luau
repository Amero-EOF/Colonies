--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const vide = require(ReplicatedStorage.Packages.vide)
const BuildingUnlocks = require(ReplicatedStorage.Shared.Buildings.BuildingUnlocks)
const ColonyStore = require(script.Parent.Parent.Parent.Colony.ColonyStore)

const create = vide.create

const TEXT_COLOR = Color3.new(1, 1, 1)
const BUTTON_COLOR = Color3.fromRGB(70, 110, 60)
const DISABLED_COLOR = Color3.fromRGB(55, 55, 55)

local function built(): boolean
	const saved = ColonyStore.GetBuilding("Workshop")
	return saved ~= nil and BuildingUnlocks.IsBuilt(saved.Id, saved.Level)
end

-- Workshop's Crafting tab: opens the crafting window (CraftingWindow)
local function CraftingPanel(layoutOrder: number)
	return create("Frame")({
		Name = "Crafting",
		LayoutOrder = layoutOrder,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		create("UIListLayout")({ Padding = UDim.new(0, 8), SortOrder = Enum.SortOrder.LayoutOrder }),
		create("TextLabel")({
			Name = "Info",
			LayoutOrder = 1,
			Size = UDim2.new(1, 0, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			Font = Enum.Font.Gotham,
			TextColor3 = TEXT_COLOR,
			TextSize = 14,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Left,
			Text = function()
				return if built()
					then "Craft general recipes and your specializations' recipes."
					else "Finish building the Workshop to craft."
			end,
		}),
		create("TextButton")({
			Name = "Open",
			LayoutOrder = 2,
			Size = UDim2.new(1, 0, 0, 34),
			BackgroundColor3 = function()
				return if built() then BUTTON_COLOR else DISABLED_COLOR
			end,
			AutoButtonColor = built,
			Font = Enum.Font.GothamBold,
			TextColor3 = TEXT_COLOR,
			TextSize = 15,
			Text = "Open Crafting",
			Activated = function()
				if built() then
					ColonyStore.CraftingOpen(true)
				end
			end,
			create("UICorner")({ CornerRadius = UDim.new(0, 6) }),
		}),
	})
end

return CraftingPanel
