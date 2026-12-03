--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared

const vide = require(Packages.vide)
const BagMoves = require(Shared.Inventory.BagMoves)
const EquipmentData = require(Shared.Equipment.EquipmentData)
const InventoryTypes = require(Shared.Inventory.InventoryTypes)
const ItemsList = require(Shared.Inventory.ItemsList)
const ItemCursor = require(script.Parent.Parent.ItemCursor)

const create = vide.create
const derive = vide.derive
const indexes = vide.indexes
const cleanup = vide.cleanup

type Bag = InventoryTypes.Bag

type Props = {
	Name: string,
	LayoutOrder: number,
	Columns: number,
	Bag: () -> Bag?,
	-- Which bag this is for MoveItems ("Backpack", "Storage", "Hut/<id>", "Colonist/<id>");
	-- without it the grid is read-only
	Ref: (() -> string?)?,
	-- Shown in empty slots, by slot (e.g. "Helmet" for equipment)
	Placeholders: { string }?,
	-- Double-clicking a filled slot (e.g. holding a Work Scroll from the backpack)
	OnUse: ((slot: number) -> ())?,
}

const TEXT_COLOR = Color3.new(1, 1, 1)
const SLOT_COLOR = Color3.fromRGB(55, 55, 55)
const SELECTED_COLOR = Color3.fromRGB(70, 90, 140)
const SLOT_SIZE = 56
const DOUBLE_CLICK_TIME = 0.35
const SLOT_GAP = 4
const PLACEHOLDER_COLOR = Color3.fromRGB(140, 140, 140)
const DURABILITY_BACK = Color3.fromRGB(25, 25, 25)
const DURABILITY_FULL = Color3.fromRGB(90, 200, 90)
const DURABILITY_LOW = Color3.fromRGB(210, 70, 50)

local function getSlotCount(bag: Bag?): number
	return if bag then BagMoves.GetSlotsCount(bag) else 0
end

-- Grid of slots for a bag; the slot count is fixed by the bag type.
-- Slots are buttons: left click picks up / places, right click splits / places one,
-- Dragging with the left button while holding a stack spreads it over the slots dragged across.
local function BagGrid(props: Props)
	ItemCursor.Start()

	local getRef: () -> string? = props.Ref or function(): string?
		return nil
	end

	-- The bag with moves still waiting on the server already applied
	local view = derive(function()
		return ItemCursor.View(getRef(), props.Bag())
	end)

	-- Rebuilt when the bag arrives or changes type, since the slot count comes from the bag
	local slotNumbers = derive(function()
		local numbers = {}
		for slot = 1, getSlotCount(props.Bag()) do
			numbers[slot] = slot
		end
		return numbers
	end)

	local lastClick = { Slot = 0, Time = 0 }

	local function press(slot: number, button: ItemCursor.Button)
		local ref = getRef()
		if ref then
			ItemCursor.Press(ref, slot, button)
		end
	end

	local slots = indexes(slotNumbers, function(_, slot: number)
		-- "Wood\n12" for what the slot shows, or "" when empty
		local text = function(): string
			local uniqueID, quantity = ItemCursor.GetShown(getRef(), view(), slot)
			return if uniqueID
				then `{ItemsList.GetDisplayName(uniqueID) or "?"}\n{quantity}`
				else (props.Placeholders and props.Placeholders[slot]) or ""
		end
		-- Share of durability left for a tool or armor piece in the slot, nil for anything else
		local durability = function(): number?
			local uniqueID = ItemCursor.GetShown(getRef(), view(), slot)
			local max = if uniqueID
				then EquipmentData.GetMaxDurability(ItemsList.GetItemName(uniqueID))
				else nil
			if not uniqueID or not max then
				return nil
			end
			local bag = view()
			const items: { InventoryTypes.ItemStack } = if bag then bag.Items else {}
			for _, stack in items do
				if stack.Slot == slot and stack.UniqueID == uniqueID then
					return math.clamp((stack.Durability or max) / max, 0, 1)
				end
			end
			return 1
		end

		return create("TextButton")({
			Name = `Slot{slot}`,
			LayoutOrder = slot,
			AutoButtonColor = false,
			BackgroundColor3 = function()
				local _, _, selected = ItemCursor.GetShown(getRef(), view(), slot)
				return if selected then SELECTED_COLOR else SLOT_COLOR
			end,
			TextColor3 = function()
				local uniqueID = ItemCursor.GetShown(getRef(), view(), slot)
				return if uniqueID then TEXT_COLOR else PLACEHOLDER_COLOR
			end,
			TextSize = 13,
			TextWrapped = true,
			Text = text,

			create("Frame")({
				Name = "Durability",
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 1, -3),
				Size = UDim2.new(1, -8, 0, 4),
				BackgroundColor3 = DURABILITY_BACK,
				BorderSizePixel = 0,
				Visible = function()
					return durability() ~= nil
				end,

				create("Frame")({
					Size = function()
						return UDim2.fromScale(durability() or 0, 1)
					end,
					BackgroundColor3 = function()
						return DURABILITY_LOW:Lerp(DURABILITY_FULL, durability() or 0)
					end,
					BorderSizePixel = 0,
				}),
			}),

			MouseButton1Down = function()
				local now = os.clock()
				if
					props.OnUse
					and lastClick.Slot == slot
					and now - lastClick.Time < DOUBLE_CLICK_TIME
				then
					lastClick.Time = 0
					props.OnUse(slot)
					return
				end
				lastClick.Slot = slot
				lastClick.Time = now
				press(slot, "Left")
			end,
			MouseButton2Down = function()
				press(slot, "Right")
			end,
			MouseEnter = function()
				local ref = getRef()
				if ref then
					ItemCursor.Hover(ref, slot)
				end
			end,

			create("UICorner")({}),
		})
	end)

	local grid = create("Frame")({
		Name = props.Name,
		LayoutOrder = props.LayoutOrder,
		Size = UDim2.fromOffset(props.Columns * (SLOT_SIZE + SLOT_GAP) - SLOT_GAP, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,

		create("UIGridLayout")({
			SortOrder = Enum.SortOrder.LayoutOrder,
			CellSize = UDim2.fromOffset(SLOT_SIZE, SLOT_SIZE),
			CellPadding = UDim2.fromOffset(SLOT_GAP, SLOT_GAP),
		}),

		slots,
	})

	ItemCursor.Register(grid, getRef)
	cleanup(function()
		ItemCursor.Unregister(grid)
	end)

	return grid
end

-- Panel width that fits a grid with this many columns plus 12px padding each side
local function getPanelWidth(columns: number): number
	return columns * (SLOT_SIZE + SLOT_GAP) - SLOT_GAP + 24
end

return {
	BagGrid = BagGrid,
	GetPanelWidth = getPanelWidth,
	GetSlotCount = getSlotCount,
}
