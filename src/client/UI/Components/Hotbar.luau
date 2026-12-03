--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")
const TweenService = game:GetService("TweenService")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared

const vide = require(Packages.vide)
const Net = require(Packages.Net)
const DayCycle = require(Shared.Time.DayCycle)
const ItemsList = require(Shared.Inventory.ItemsList)
const ProfessionData = require(Shared.Profession.ProfessionData)
const ColonyStore = require(script.Parent.Parent.Parent.Colony.ColonyStore)
const attributeSource = require(script.Parent.Parent.attributeSource)

const create = vide.create
const source = vide.source
const show = vide.show
const cleanup = vide.cleanup

-- Pixel art from art/UI (Scripts/build_tiles.lua); positions match art/UI/TileLayout.json
const IMAGES = {
	Panel = "rbxassetid://83362836695475",
	ClockHands = "rbxassetid://78572291990838",
	Slot = "rbxassetid://127496700374844",
	SlotSelected = "rbxassetid://75703808842965",
	Button = "rbxassetid://106130319996567",
	ButtonHover = "rbxassetid://138013207454010",
	ButtonPressed = "rbxassetid://98043586087291",
}
-- One stone/timber panel under both rows, with the town-hall clock tower rising between them
const BAR_SIZE = Vector2.new(523, 94)
const SLOT_SIZE = Vector2.new(43, 43)
const SLOT_Y = 42
const SLOT_X = { 9, 58, 107, 156, 205, 275, 324, 373, 422, 471 }
-- Clock hands sheet (ClockHands.png): CLOCK_FRAME-px frames placed at CLOCK_POS on the panel.
-- Row 0 = minute hand in 5-min steps, row 1 = hour hand in 30-min steps, 12 o'clock first, clockwise.
const CLOCK_POS = Vector2.new(254, 40)
const CLOCK_FRAME = 15
const MINUTE_FRAMES = 12
const HOUR_FRAMES = 24
-- Brass plaque under the clock showing the Town Hall tier, in Silkscreen (Roblox cloud font) at its pixel size
const PLAQUE_POS = Vector2.new(254, 59)
const PLAQUE_SIZE = Vector2.new(15, 10)
const TIER_FONT = Font.fromId(12187371840)
const TIER_TEXT_SIZE = 8
const TIER_COLOR = Color3.fromRGB(242, 210, 122)
-- Silkscreen digit bitmaps (Silkscreen-Regular, SIL OFL): the tier number is built from these squares,
-- dropped in bottom row first, then cross-faded into the real Silkscreen text
const TIER_DIGITS: { [number]: { string } } = {
	[0] = { ".##.", "#..#", "#..#", "#..#", ".##." },
	[1] = { "##.", ".#.", ".#.", ".#.", "###" },
	[2] = { "###.", "...#", ".##.", "#...", "####" },
	[3] = { "###.", "...#", ".##.", "...#", "###." },
	[4] = { "#.#.", "#.#.", "####", "..#.", "..#." },
	[5] = { "####", "#...", "###.", "...#", "###." },
	[6] = { ".##.", "#...", "###.", "#..#", ".##." },
	[7] = { "####", "...#", "..#.", ".#..", ".#.." },
	[8] = { ".##.", "#..#", ".##.", "#..#", ".##." },
	[9] = { ".##.", "#..#", ".###", "...#", ".##." },
}
const TIER_GLYPH_Y = 62 -- top row of the digits inside the plaque
const SQUARE_STAGGER = 0.035
const SQUARE_DROP = 4 -- panel pixels each square falls
const SQUARE_TIME = 0.2
const TIER_FADE_TIME = 0.25
const ICON_OFFSET = Vector2.new(5, 5)
const ICON_SIZE = 33
const ITEM_SLOTS = 5
-- Viewport pixels per art pixel: whole steps of 900px screen width, shrunk to SIZE_FACTOR
const SCREEN_PER_SCALE = 900
const SIZE_FACTOR = 0.75
const TEXT_COLOR = Color3.fromRGB(240, 232, 218)

type Button = {
	Name: string,
	Icon: string,
	OnClick: () -> (),
	Active: (() -> boolean)?,
	Label: (() -> string)?,
}

-- Art-pixel rectangle as scale of the bar, so children track the bar's (aspect-locked) size
local function rect(x: number, y: number, w: number, h: number): (UDim2, UDim2)
	return UDim2.fromScale(x / BAR_SIZE.X, y / BAR_SIZE.Y),
		UDim2.fromScale(w / BAR_SIZE.X, h / BAR_SIZE.Y)
end

local function pixelImage(props: { [any]: any }): ImageLabel
	props.BackgroundTransparency = 1
	props.ResampleMode = Enum.ResamplerMode.Pixelated
	return create("ImageLabel")(props) :: ImageLabel
end

-- Stone/timber hotbar flush to the bottom centre: the first backpack slots on the left, menu buttons on the right,
-- the town-hall clock tower between them and the primary profession's XP text above the slots
local function Hotbar()
	local scale = source(1)
	local now = source(workspace:GetServerTimeNow())
	local selectedSlot = source(1)
	local readyAt = attributeSource("TeleportReadyAt")
	local townHallLevel = attributeSource("TownHallLevel")
	local shownTier = source(0) -- tier on the plaque; hidden below tier 1
	local buildId = 0
	const tierSquares = create("Frame")({
		Name = "TierSquares",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	})
	const tierLabel = create("TextLabel")({
		Name = "Tier",
		Position = UDim2.fromScale(PLAQUE_POS.X / BAR_SIZE.X, (PLAQUE_POS.Y + 1) / BAR_SIZE.Y),
		Size = UDim2.fromScale(PLAQUE_SIZE.X / BAR_SIZE.X, PLAQUE_SIZE.Y / BAR_SIZE.Y),
		BackgroundTransparency = 1,
		FontFace = TIER_FONT,
		TextSize = function()
			return TIER_TEXT_SIZE * scale()
		end,
		TextColor3 = TIER_COLOR,
		TextTransparency = 1,
		Visible = function()
			return shownTier() >= 1
		end,
		Text = function()
			return tostring(shownTier())
		end,
	}) :: TextLabel

	-- Squares drop onto the plaque bottom row first, left to right, then fade into the Silkscreen text
	local function buildTier(level: number)
		buildId += 1
		const id = buildId
		tierSquares:ClearAllChildren()
		tierLabel.TextTransparency = 1
		shownTier(level)

		const digits = tostring(level)
		local width = -1
		for i = 1, #digits do
			width += #TIER_DIGITS[tonumber(digits:sub(i, i)) :: number][1] + 1
		end
		local cells: { Vector2 } = {}
		local x = PLAQUE_POS.X + math.floor((PLAQUE_SIZE.X - width) / 2)
		for i = 1, #digits do
			const glyph = TIER_DIGITS[tonumber(digits:sub(i, i)) :: number]
			for row, line in glyph do
				for column = 1, #line do
					if line:sub(column, column) == "#" then
						table.insert(cells, Vector2.new(x + column - 1, TIER_GLYPH_Y + row - 1))
					end
				end
			end
			x += #glyph[1] + 1
		end
		table.sort(cells, function(a, b)
			return if a.Y == b.Y then a.X < b.X else a.Y > b.Y
		end)

		const info = TweenInfo.new(SQUARE_TIME, Enum.EasingStyle.Back, Enum.EasingDirection.Out)
		for index, cell in cells do
			const square = create("Frame")({
				Size = UDim2.fromScale(1 / BAR_SIZE.X, 1 / BAR_SIZE.Y),
				Position = UDim2.fromScale(
					cell.X / BAR_SIZE.X,
					(cell.Y - SQUARE_DROP) / BAR_SIZE.Y
				),
				BackgroundColor3 = TIER_COLOR,
				BackgroundTransparency = 1,
				BorderSizePixel = 0,
				Parent = tierSquares,
			})
			task.delay((index - 1) * SQUARE_STAGGER, function()
				TweenService:Create(square, info, {
					Position = UDim2.fromScale(cell.X / BAR_SIZE.X, cell.Y / BAR_SIZE.Y),
					BackgroundTransparency = 0,
				}):Play()
			end)
		end

		task.delay(#cells * SQUARE_STAGGER + SQUARE_TIME, function()
			if id ~= buildId then
				return
			end
			const fade = TweenInfo.new(TIER_FADE_TIME)
			TweenService:Create(tierLabel, fade, { TextTransparency = 0 }):Play()
			for _, square in tierSquares:GetChildren() do
				TweenService:Create(square, fade, { BackgroundTransparency = 1 }):Play()
			end
			task.delay(TIER_FADE_TIME, function()
				if id == buildId then
					tierSquares:ClearAllChildren()
				end
			end)
		end)
	end
	vide.effect(function()
		const level = townHallLevel() or 0
		vide.untrack(function()
			if level < 1 then
				buildId += 1
				tierSquares:ClearAllChildren()
				shownTier(0)
			elseif level ~= shownTier() then
				buildTier(level)
			end
			return nil
		end)
	end)

	local function updateScale()
		const camera = workspace.CurrentCamera
		if camera then
			scale(math.max(1, math.floor(camera.ViewportSize.X / SCREEN_PER_SCALE)) * SIZE_FACTOR)
		end
	end
	updateScale()
	const connections = {
		workspace.CurrentCamera:GetPropertyChangedSignal("ViewportSize"):Connect(updateScale),
		RunService.Heartbeat:Connect(function()
			now(workspace:GetServerTimeNow())
		end),
	}
	local clockHours = function(): number
		return DayCycle.GetClockTime(now())
	end
	local function clockHand(name: string, row: number, frame: () -> number): ImageLabel
		return pixelImage({
			Name = name,
			Position = UDim2.fromScale(CLOCK_POS.X / BAR_SIZE.X, CLOCK_POS.Y / BAR_SIZE.Y),
			Size = UDim2.fromScale(CLOCK_FRAME / BAR_SIZE.X, CLOCK_FRAME / BAR_SIZE.Y),
			Image = IMAGES.ClockHands,
			ImageRectSize = Vector2.new(CLOCK_FRAME, CLOCK_FRAME),
			ImageRectOffset = function()
				return Vector2.new(frame() * CLOCK_FRAME, row * CLOCK_FRAME)
			end,
		})
	end

	cleanup(function()
		for _, connection in connections do
			connection:Disconnect()
		end
	end)

	-- Primary profession (or the first learned one) and its progress
	local function primaryProgress(): (string?, number, number, number)
		const state = ColonyStore.Professions()
		local id = ColonyStore.PrimaryProfession()
		if not (id and state[id]) then
			id = nil
			for _, candidate in ProfessionData.ORDER do
				if state[candidate] then
					id = candidate
					break
				end
			end
		end
		if not id then
			return nil, 0, 0, 0
		end
		const progress = state[id]
		return id, progress.Level, progress.Xp, ProfessionData.XpToNext(progress.Level)
	end
	local xpText = function(): string
		const id, level, xp, need = primaryProgress()
		if not id then
			return ""
		end
		const info = ProfessionData.Get(id)
		const name = if info then info.Name else id
		return if need == 0
			then `{name}  Lv {level}  (max)`
			else `{name}  Lv {level}  {xp}/{need} XP`
	end

	local function toggle(open: vide.Source<boolean>)
		return function()
			open(not open())
		end
	end

	local function returnHome()
		task.spawn(function()
			local ok, result = Net:Invoke("ReturnHome")
			if not ok then
				ColonyStore.Notify(tostring(result))
			end
		end)
	end

	const buttons: { Button } = {
		{
			Name = "Build",
			Icon = "rbxassetid://102531427940660",
			OnClick = toggle(ColonyStore.BuildOpen),
			Active = ColonyStore.BuildOpen,
		},
		{
			Name = "Inventory",
			Icon = "rbxassetid://130416925103603",
			OnClick = toggle(ColonyStore.InventoryOpen),
			Active = ColonyStore.InventoryOpen,
		},
		{
			Name = "Professions",
			Icon = "rbxassetid://122307603060345",
			OnClick = toggle(ColonyStore.ProfessionsOpen),
			Active = ColonyStore.ProfessionsOpen,
		},
		{
			Name = "Home",
			Icon = "rbxassetid://136955830460476",
			OnClick = returnHome,
			Label = function()
				const ready = readyAt()
				const left = if ready then math.max(math.ceil(ready - now()), 0) else 0
				return if left > 0 then `{left}s` else ""
			end,
		},
		{
			Name = "Settings",
			Icon = "rbxassetid://126146939867728",
			OnClick = function()
				ColonyStore.Notify("Settings are coming soon")
			end,
		},
	}

	-- Item in a backpack slot as "Name\nQty", or "" when empty
	local function slotText(slot: number): string
		const bag = ColonyStore.Inventory().Bags[1]
		if not bag then
			return ""
		end
		for _, stack in bag.Items do
			if stack.Slot == slot then
				const name = ItemsList.GetDisplayName(stack.UniqueID) or "?"
				return if stack.Quantity > 1 then `{name}\n{stack.Quantity}` else name
			end
		end
		return ""
	end

	local children: { Instance } = {}
	for index = 1, ITEM_SLOTS do
		const position, size = rect(SLOT_X[index], SLOT_Y, SLOT_SIZE.X, SLOT_SIZE.Y)
		table.insert(
			children,
			create("ImageButton")({
				Name = `ItemSlot{index}`,
				Position = position,
				Size = size,
				BackgroundTransparency = 1,
				ResampleMode = Enum.ResamplerMode.Pixelated,
				Image = function()
					return if selectedSlot() == index then IMAGES.SlotSelected else IMAGES.Slot
				end,
				Activated = function()
					selectedSlot(index)
				end,

				create("TextLabel")({
					Name = "Item",
					-- The icon well
					Position = UDim2.fromScale(
						ICON_OFFSET.X / SLOT_SIZE.X,
						ICON_OFFSET.Y / SLOT_SIZE.Y
					),
					Size = UDim2.fromScale(ICON_SIZE / SLOT_SIZE.X, ICON_SIZE / SLOT_SIZE.Y),
					BackgroundTransparency = 1,
					TextColor3 = TEXT_COLOR,
					TextStrokeTransparency = 0.3,
					TextScaled = true,
					TextWrapped = true,
					Text = function()
						return slotText(index)
					end,
				}),
			})
		)
	end

	for offset, button in buttons do
		const index = ITEM_SLOTS + offset
		const position, size = rect(SLOT_X[index], SLOT_Y, SLOT_SIZE.X, SLOT_SIZE.Y)
		const active = button.Active
		table.insert(
			children,
			create("ImageButton")({
				Name = `{button.Name}Button`,
				Position = position,
				Size = size,
				BackgroundTransparency = 1,
				ResampleMode = Enum.ResamplerMode.Pixelated,
				Image = function()
					return if active and active() then IMAGES.ButtonHover else IMAGES.Button
				end,
				HoverImage = IMAGES.ButtonHover,
				PressedImage = IMAGES.ButtonPressed,
				Activated = button.OnClick,

				pixelImage({
					Name = "Icon",
					Position = UDim2.fromScale(
						ICON_OFFSET.X / SLOT_SIZE.X,
						ICON_OFFSET.Y / SLOT_SIZE.Y
					),
					Size = UDim2.fromScale(ICON_SIZE / SLOT_SIZE.X, ICON_SIZE / SLOT_SIZE.Y),
					Image = button.Icon,
				}),

				if button.Label
					then create("TextLabel")({
						Name = "Label",
						AnchorPoint = Vector2.new(0.5, 1),
						Position = UDim2.fromScale(0.5, 1),
						Size = UDim2.fromScale(1, 0.25),
						BackgroundTransparency = 1,
						TextColor3 = TEXT_COLOR,
						TextStrokeTransparency = 0.2,
						TextScaled = true,
						Text = button.Label,
					})
					else nil,
			})
		)
	end

	return show(function()
		return ColonyStore.Loaded() and ColonyStore.Name() ~= nil
	end, function()
		return create("Frame")({
			Name = "Hotbar",
			-- Pinned flush to the bottom edge of the screen
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.fromScale(0.5, 1),
			Size = function()
				return UDim2.fromOffset(BAR_SIZE.X * scale(), BAR_SIZE.Y * scale())
			end,
			BackgroundTransparency = 1,

			-- Locked to the art's native proportions so the pixel art never stretches
			create("UIAspectRatioConstraint")({ AspectRatio = BAR_SIZE.X / BAR_SIZE.Y }),

			create("Frame")({
				Name = "Facade",
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,

				pixelImage({
					Name = "Bar",
					Size = UDim2.fromScale(1, 1),
					Image = IMAGES.Panel,
				}),

				-- The tower clock follows the in-game time; hour hand under the minute hand
				clockHand("HourHand", 1, function()
					return math.floor(clockHours() % 12 * 2) % HOUR_FRAMES
				end),
				clockHand("MinuteHand", 0, function()
					return math.floor(clockHours() % 1 * MINUTE_FRAMES) % MINUTE_FRAMES
				end),

				tierLabel :: any,
				tierSquares :: any,

				-- Primary profession progress, above the item slots
				create("TextLabel")({
					Name = "XpText",
					AnchorPoint = Vector2.new(0, 1),
					Position = UDim2.fromScale(SLOT_X[1] / BAR_SIZE.X, (SLOT_Y - 12) / BAR_SIZE.Y),
					Size = UDim2.new(0, 0, 0, 16),
					AutomaticSize = Enum.AutomaticSize.X,
					BackgroundTransparency = 1,
					TextColor3 = TEXT_COLOR,
					TextStrokeTransparency = 0.3,
					TextSize = 14,
					Text = xpText,
				}),

				children :: any,
			}),
		})
	end)
end

return Hotbar
