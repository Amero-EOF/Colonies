--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Packages = ReplicatedStorage.Packages

const vide = require(Packages.vide)
const ColonyStore = require(script.Parent.Parent.Parent.Colony.ColonyStore)
const ProfessionStyle = require(script.Parent.ProfessionStyle)

const create = vide.create
const indexes = vide.indexes

-- Gap between the tab bar and the top of the screen
const TOP_OFFSET = 60

-- Tab bar above a building's panels, so every panel is a click away
local function BuildingTabs()
	local tabs = function(): { ColonyStore.BuildingTab }
		local current = ColonyStore.BuildingTabs()
		return if current and #current.Tabs > 1 then current.Tabs else {}
	end

	local function isAnyOpen(): boolean
		for _, tab in tabs() do
			if tab.IsOpen() then
				return true
			end
		end
		return false
	end

	local function select(chosen: ColonyStore.BuildingTab)
		-- Open first so a shared panel (storage) switches target instead of closing
		chosen.Open(true)
		for _, tab in tabs() do
			if tab ~= chosen and tab.IsOpen() then
				tab.Open(false)
			end
		end
	end

	return create("Frame")({
		Name = "BuildingTabs",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, TOP_OFFSET),
		AutomaticSize = Enum.AutomaticSize.XY,
		BackgroundTransparency = 1,
		Visible = isAnyOpen,
		ZIndex = 10,

		create("UIListLayout")({
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 4),
		}),

		indexes(tabs, function(tab, index)
			return ProfessionStyle.Tab({
				Text = function()
					return tab().Name
				end,
				LayoutOrder = index,
				Active = function()
					return tab().IsOpen()
				end,
				Enabled = function()
					return true
				end,
				OnClick = function()
					select(tab())
				end,
			})
		end),
	})
end

return BuildingTabs
