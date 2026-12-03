--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared

const vide = require(Packages.vide)
const Net = require(Packages.Net)
const BuildingUnlocks = require(Shared.Buildings.BuildingUnlocks)
const ItemsList = require(Shared.Inventory.ItemsList)
const ColonyStore = require(script.Parent.Parent.Parent.Colony.ColonyStore)
const ColonyStorages = require(script.Parent.Parent.Parent.Colony.ColonyStorages)
const WorkOrderMaterials = require(script.Parent.Parent.Parent.Colony.WorkOrderMaterials)

const create = vide.create
const derive = vide.derive
const indexes = vide.indexes
const show = vide.show

const SetPreferredFood = Net:RemoteEvent("SetPreferredFood")

const TEXT_COLOR = Color3.new(1, 1, 1)
const MUTED_COLOR = Color3.fromRGB(190, 190, 190)
const BUTTON_COLOR = Color3.fromRGB(55, 55, 55)
const SELECTED_COLOR = Color3.fromRGB(70, 110, 60)

-- None (0) first, then every food colonists eat
const CHOICES: { number } = { 0 }
for _, id in ItemsList.GetFoodIds() do
	table.insert(CHOICES, id)
end

local function stored(itemId: number): number
	return WorkOrderMaterials.CountItem(ColonyStore.Storage(), itemId)
end

-- One food type and how much of it the colony holds
type FoodRow = {
	Name: string,
	Amount: number,
}

-- Every food type across all colony storages (colony storage and worker huts), most first
local function foodRows(): { FoodRow }
	local totals: { [number]: number } = {}
	for _, storage in ColonyStorages.List() do
		local counts = ColonyStorages.Count(storage.Bag)
		for _, id in ItemsList.GetFoodIds() do
			totals[id] = (totals[id] or 0) + (counts[id] or 0)
		end
	end
	local rows: { FoodRow } = {}
	for _, id in ItemsList.GetFoodIds() do
		local amount = totals[id] or 0
		if amount > 0 then
			table.insert(rows, { Name = ItemsList.GetDisplayName(id) or "?", Amount = amount })
		end
	end
	table.sort(rows, function(a, b)
		return if a.Amount ~= b.Amount then a.Amount > b.Amount else a.Name < b.Name
	end)
	return rows
end

local function foodRow(value: () -> FoodRow, index: number)
	return create("TextLabel")({
		Name = `Food{index}`,
		LayoutOrder = index,
		Size = UDim2.new(1, 0, 0, 18),
		BackgroundTransparency = 1,
		TextColor3 = MUTED_COLOR,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 14,
		Text = function()
			return `  {value().Name}: {value().Amount}`
		end,
	})
end

local function choiceButton(choice: number, index: number)
	local itemId = if choice ~= 0 then choice else nil
	local selected = function(): boolean
		return ColonyStore.PreferredFood() == itemId
	end
	return create("TextButton")({
		Name = if itemId then `Food{itemId}` else "None",
		LayoutOrder = index,
		BackgroundColor3 = function()
			return if selected() then SELECTED_COLOR else BUTTON_COLOR
		end,
		TextColor3 = TEXT_COLOR,
		TextSize = 14,
		Text = function()
			if not itemId then
				return "None"
			end
			return `{ItemsList.GetDisplayName(itemId) or "?"} ({stored(itemId)})`
		end,
		Activated = function()
			if not selected() then
				SetPreferredFood:FireServer(itemId)
			end
		end,
		create("UICorner")({}),
	})
end

-- Granary page: picks the food colonists eat first from colony storage (needs it built)
local function GranaryPanel(layoutOrder: number)
	local built = function(): boolean
		local saved = ColonyStore.GetBuilding("Granary")
		return saved ~= nil and BuildingUnlocks.IsBuilt(saved.Id, saved.Level)
	end

	local food = derive(foodRows)

	return create("Frame")({
		Name = "Granary",
		LayoutOrder = layoutOrder,
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,

		create("UIListLayout")({
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 6),
		}),

		create("TextLabel")({
			Name = "FoodTotal",
			LayoutOrder = -2,
			Size = UDim2.new(1, 0, 0, 20),
			BackgroundTransparency = 1,
			TextColor3 = TEXT_COLOR,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextSize = 16,
			Font = Enum.Font.GothamMedium,
			Text = function()
				local total = 0
				for _, entry in food() do
					total += entry.Amount
				end
				return if total > 0 then `Total food: {total}` else "Total food: none in storage"
			end,
		}),

		create("Frame")({
			Name = "FoodTypes",
			LayoutOrder = -1,
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			create("UIListLayout")({
				SortOrder = Enum.SortOrder.LayoutOrder,
			}),
			indexes(food, foodRow),
		}),

		create("TextLabel")({
			LayoutOrder = 1,
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			TextColor3 = TEXT_COLOR,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextWrapped = true,
			TextSize = 16,
			Text = function()
				if not built() then
					return "Finish building the Granary to choose a preferred food."
				end
				local preferred = ColonyStore.PreferredFood()
				if not preferred then
					return "Preferred food: none (colonists eat in the usual order)"
				end
				local name = ItemsList.GetDisplayName(preferred) or "?"
				local count = stored(preferred)
				return if count > 0
					then `Preferred food: {name} ({count} in storage)`
					else `Preferred food: {name} (out of stock - eating other food)`
			end,
		}),

		show(built, function()
			local buttons = {}
			for index, choice in CHOICES do
				table.insert(buttons, choiceButton(choice, index))
			end
			return create("Frame")({
				Name = "Choices",
				LayoutOrder = 2,
				Size = UDim2.fromScale(1, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				create("UIGridLayout")({
					SortOrder = Enum.SortOrder.LayoutOrder,
					CellSize = UDim2.new(0.5, -4, 0, 30),
					CellPadding = UDim2.fromOffset(8, 6),
				}),
				buttons,
			})
		end),

		create("TextLabel")({
			LayoutOrder = 3,
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			TextColor3 = MUTED_COLOR,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextWrapped = true,
			TextSize = 13,
			Text = "Colonists eat it first from colony storage while there is any; numbers show what's stored.",
		}),
	})
end

return GranaryPanel
