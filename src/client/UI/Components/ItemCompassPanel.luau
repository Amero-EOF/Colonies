--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared

const vide = require(Packages.vide)
const BuildingTypes = require(Shared.Buildings.BuildingTypes)
const ItemsList = require(Shared.Inventory.ItemsList)
const ColonyStorages = require(script.Parent.Parent.Parent.Colony.ColonyStorages)
const ColonyStore = require(script.Parent.Parent.Parent.Colony.ColonyStore)
const heldToolSource = require(script.Parent.Parent.heldToolSource)

const create = vide.create
const cleanup = vide.cleanup
const derive = vide.derive
const effect = vide.effect
const indexes = vide.indexes
const show = vide.show
const source = vide.source

const COMPASS_ITEM = "ItemCompass"

const TEXT_COLOR = Color3.new(1, 1, 1)
const MUTED_COLOR = Color3.fromRGB(190, 190, 190)
const BUTTON_COLOR = Color3.fromRGB(55, 55, 55)
const SELECTED_COLOR = Color3.fromRGB(70, 110, 60)
const FOUND_COLOR = Color3.fromRGB(140, 220, 120)

-- An item held somewhere in the colony, with its total across every storage
type Choice = {
	Id: number,
	Name: string,
	Total: number,
}

-- A storage holding the picked item, and how many
type Hit = {
	Name: string,
	Amount: number,
	BuildingIds: { BuildingTypes.BuildingId },
}

local function name(id: number): string
	return ItemsList.GetDisplayName(id) or "?"
end

-- While the Item Compass is held: pick any item kept in the colony's storages to see which
-- storages (colony storage, worker huts) hold it and how many
local function ItemCompassPanel()
	local holding = heldToolSource(COMPASS_ITEM)
	local picked = source(0)

	local choices = derive(function(): { Choice }
		local totals: { [number]: number } = {}
		for _, storage in ColonyStorages.List() do
			for id, amount in ColonyStorages.Count(storage.Bag) do
				totals[id] = (totals[id] or 0) + amount
			end
		end
		local list: { Choice } = {}
		for id, total in totals do
			if total > 0 then
				table.insert(list, { Id = id, Name = name(id), Total = total })
			end
		end
		table.sort(list, function(a, b)
			return a.Name < b.Name
		end)
		return list
	end)

	local hits = derive(function(): { Hit }
		local id = picked()
		if id == 0 then
			return {}
		end
		local list: { Hit } = {}
		for _, storage in ColonyStorages.List() do
			local amount = ColonyStorages.Count(storage.Bag)[id]
			if amount and amount > 0 then
				table.insert(
					list,
					{ Name = storage.Name, Amount = amount, BuildingIds = storage.BuildingIds }
				)
			end
		end
		return list
	end)

	-- Outline every building holding the picked item. Highlights live inside the building
	-- models (so a redraw drops them); placed a frame late, after ColonyView redraws its models.
	local highlights: { Highlight } = {}
	local function clearHighlights()
		for _, highlight in highlights do
			highlight:Destroy()
		end
		table.clear(highlights)
	end
	effect(function()
		local list: { Hit } = if holding() then hits() else {}
		ColonyStore.Buildings()
		task.defer(function()
			clearHighlights()
			for _, hit in list do
				for _, id in hit.BuildingIds do
					local model = ColonyStore.Models[id]
					if model and model.Parent then
						local highlight = Instance.new("Highlight")
						highlight.Name = "ItemCompassHighlight"
						highlight.FillColor = FOUND_COLOR
						highlight.FillTransparency = 0.75
						highlight.OutlineColor = FOUND_COLOR
						highlight.DepthMode = Enum.HighlightDepthMode.AlwaysOnTop
						highlight.Parent = model
						table.insert(highlights, highlight)
					end
				end
			end
		end)
	end)
	cleanup(clearHighlights)

	local function choiceButton(value: () -> Choice, index: number)
		return create("TextButton")({
			Name = `Item{index}`,
			LayoutOrder = index,
			BackgroundColor3 = function()
				return if picked() == value().Id then SELECTED_COLOR else BUTTON_COLOR
			end,
			TextColor3 = TEXT_COLOR,
			TextSize = 13,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = function()
				return `{value().Name} ({value().Total})`
			end,
			Activated = function()
				picked(if picked() == value().Id then 0 else value().Id)
			end,
			create("UICorner")({ CornerRadius = UDim.new(0, 4) }),
		})
	end

	local function hitRow(value: () -> Hit, index: number)
		return create("TextLabel")({
			Name = `Storage{index}`,
			LayoutOrder = index,
			Size = UDim2.new(1, 0, 0, 18),
			BackgroundTransparency = 1,
			TextColor3 = FOUND_COLOR,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextSize = 14,
			Text = function()
				return `{value().Name}: {value().Amount}`
			end,
		})
	end

	local function label(order: number, text: () -> string)
		return create("TextLabel")({
			LayoutOrder = order,
			Size = UDim2.new(1, 0, 0, 18),
			BackgroundTransparency = 1,
			TextColor3 = MUTED_COLOR,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextWrapped = true,
			AutomaticSize = Enum.AutomaticSize.Y,
			TextSize = 14,
			Text = text,
		})
	end

	return show(holding, function()
		return create("Frame")({
			Name = "ItemCompassPanel",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -16, 0.5, 0),
			Size = UDim2.fromOffset(320, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundColor3 = Color3.fromRGB(30, 42, 60),
			BackgroundTransparency = 0.1,

			create("UICorner")({}),
			create("UIStroke")({
				Color = Color3.fromRGB(120, 170, 215),
				Thickness = 2,
			}),
			create("UIPadding")({
				PaddingLeft = UDim.new(0, 12),
				PaddingRight = UDim.new(0, 12),
				PaddingTop = UDim.new(0, 10),
				PaddingBottom = UDim.new(0, 10),
			}),
			create("UIListLayout")({
				SortOrder = Enum.SortOrder.LayoutOrder,
				Padding = UDim.new(0, 6),
			}),

			create("TextLabel")({
				Name = "Title",
				LayoutOrder = 0,
				Size = UDim2.new(1, 0, 0, 22),
				BackgroundTransparency = 1,
				TextColor3 = TEXT_COLOR,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextSize = 18,
				Font = Enum.Font.GothamMedium,
				Text = "Item Compass",
			}),
			label(1, function()
				return if #choices() == 0
					then "Your colony's storages are empty."
					else "Pick an item to find which storages have it:"
			end),

			create("ScrollingFrame")({
				Name = "Items",
				LayoutOrder = 2,
				Size = function()
					-- Grows with the item count, up to 5 rows before scrolling
					return UDim2.new(1, 0, 0, math.min(math.ceil(#choices() / 2), 5) * 30)
				end,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				ScrollBarThickness = 4,
				CanvasSize = UDim2.new(),
				AutomaticCanvasSize = Enum.AutomaticSize.Y,

				create("UIGridLayout")({
					SortOrder = Enum.SortOrder.LayoutOrder,
					CellSize = UDim2.new(0.5, -6, 0, 26),
					CellPadding = UDim2.fromOffset(4, 4),
				}),
				indexes(choices, choiceButton),
			}),

			show(function()
				return picked() ~= 0
			end, function()
				return label(3, function()
					local id = picked()
					return if #hits() == 0
						then `No storage has {name(id)} now.`
						else `{name(id)} is in:`
				end)
			end),

			create("Frame")({
				Name = "Storages",
				LayoutOrder = 4,
				Size = UDim2.fromScale(1, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				create("UIListLayout")({
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 2),
				}),
				indexes(hits, hitRow),
			}),
		})
	end)
end

return ItemCompassPanel
