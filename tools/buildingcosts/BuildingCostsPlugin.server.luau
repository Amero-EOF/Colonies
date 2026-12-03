--!strict

-- Colonies Building Costs: a Studio widget to tweak which materials each building needs, and how
-- many, per level. Reads live costs from Shared.Buildings (BuildingCosts + BuildingCostData).
-- Writes go through the local bridge (tools/buildingcosts/server.js), which rewrites
-- BuildingCostData.luau; Rojo syncs it back and the widget reloads when the module's Source changes.

const HttpService = game:GetService("HttpService")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const URL = "http://127.0.0.1:34903/costs"
const FIELD_HEIGHT = 24
const TOP_HEIGHT = 52
const LIST_ROW_HEIGHT = 40
const LEVEL_ROW_HEIGHT = 48
const LABEL_WIDTH = 58
const MAX_COUNT = 9999
const ERROR_COLOR = Color3.fromRGB(230, 90, 90)
const CUSTOM_COLOR = Color3.fromRGB(240, 175, 60)
-- Fallbacks when BuildingUnlocks can't be required
const TOWN_HALL_CAP = 5
const BUILDING_CAP = 6
-- Never built, so it has no cost to tweak
const HIDDEN = { Spire = true }
const WATCHED = { "BuildingCostData", "BuildingCosts", "BuildingData" }

type Cost = { [string]: number }
type Entry = { Item: string, Count: number }
type Building = { Id: string, Name: string, Cap: number }
type Data = {
	Buildings: { Building },
	Get: (id: string, level: number) -> Cost,
	GetDefault: (id: string, level: number) -> Cost,
	Overrides: { [string]: { [number]: Cost } },
	Items: { string },
	ItemSet: { [string]: string },
}

const toolbar = plugin:CreateToolbar("Colonies Building Costs")
const button = toolbar:CreateButton(
	"Building Costs",
	"Tweak the materials each building needs per level",
	"rbxassetid://4458901886"
)
button.ClickableWhenViewportHidden = true

const widget = plugin:CreateDockWidgetPluginGuiAsync(
	"ColoniesBuildingCosts",
	DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Right, false, false, 420, 640, 320, 320)
)
widget.Title = "Colonies Building Costs"
widget.Name = "ColoniesBuildingCosts"

local function color(style: Enum.StudioStyleGuideColor): Color3
	return settings().Studio.Theme:GetColor(style)
end

local function request(body: any): (boolean, any)
	const ok, response = pcall(function()
		return HttpService:RequestAsync({
			Url = URL,
			Method = "POST",
			Headers = { ["Content-Type"] = "application/json" },
			Body = HttpService:JSONEncode(body),
		} :: any)
	end)
	if not ok then
		return false, "Bridge offline: run `node tools/buildingcosts/server.js`"
	end
	const decoded = HttpService:JSONDecode(response.Body or "null")
	if not response.Success then
		return false, (if decoded then decoded.error else nil) or response.StatusMessage
	end
	return true, decoded
end

-- Game data ------------------------------------------------------------------------------------

local function buildingsFolder(): Instance?
	const shared = ReplicatedStorage:FindFirstChild("Shared")
	return if shared then shared:FindFirstChild("Buildings") else nil
end

local function requireChild(parent: Instance, name: string): any
	const module = parent:FindFirstChild(name)
	if not (module and module:IsA("ModuleScript")) then
		error(`{name} not found`)
	end
	const ok, result = pcall(require, module)
	if not ok then
		error(`{name}: {result}`)
	end
	return result
end

-- Requires a clone of the whole Buildings folder, so edits synced by Rojo show up (require caches
-- the originals) and the modules' script.Parent requires still resolve inside the clone.
local function loadData(): (Data?, string?)
	const folder = buildingsFolder()
	if not folder then
		return nil, "ReplicatedStorage.Shared.Buildings not found (is Rojo synced?)"
	end
	const copy = folder:Clone()
	const ok, result = pcall(function(): Data
		const buildingData = requireChild(copy, "BuildingData")
		const costs = requireChild(copy, "BuildingCosts")
		const overrides = requireChild(copy, "BuildingCostData")

		-- Level caps: constants only, so the cached original is fine
		local townHallCap, buildingCap = TOWN_HALL_CAP, BUILDING_CAP
		const unlocksOk, unlocks = pcall(requireChild, folder, "BuildingUnlocks")
		if unlocksOk and unlocks then
			townHallCap = unlocks.MAX_LEVEL or townHallCap
			buildingCap = unlocks.BUILDING_MAX_LEVEL or buildingCap
		end

		const buildings: { Building } = {}
		for id, info in buildingData do
			if HIDDEN[id] then
				continue
			end
			const cap = if id == "TownHall" then townHallCap else info.MaxLevel or buildingCap
			table.insert(buildings, { Id = id, Name = info.Name or id, Cap = cap })
		end
		table.sort(buildings, function(a: Building, b: Building)
			return a.Name < b.Name
		end)

		local items: { string } = {}
		const itemSet: { [string]: string } = {}
		const shared = folder.Parent :: Instance
		const inventory = shared:FindFirstChild("Inventory")
		const itemsList = inventory and inventory:FindFirstChild("ItemsList")
		if itemsList and itemsList:IsA("ModuleScript") then
			const itemsCopy = itemsList:Clone()
			const itemsOk, list = pcall(require, itemsCopy)
			itemsCopy:Destroy()
			if itemsOk and list and list.GetItemTypes then
				items = list.GetItemTypes()
			end
		end
		for _, item in items do
			itemSet[string.lower(item)] = item
		end

		return {
			Buildings = buildings,
			Get = costs.Get,
			GetDefault = costs.GetDefault or costs.Get,
			Overrides = overrides,
			Items = items,
			ItemSet = itemSet,
		}
	end)
	copy:Destroy()
	if not ok then
		return nil, tostring(result)
	end
	return result, nil
end

local function formatCost(cost: Cost): string
	const names = {}
	for item in cost do
		table.insert(names, item)
	end
	if #names == 0 then
		return "Free"
	end
	table.sort(names, function(a: string, b: string)
		if cost[a] ~= cost[b] then
			return cost[a] > cost[b]
		end
		return a < b
	end)
	const parts = {}
	for _, item in names do
		table.insert(parts, `{cost[item]} {item}`)
	end
	return table.concat(parts, ", ")
end

-- "32 Wood, 16 Stone" (also "Wood = 32", "32x Wood"); empty or "free" = no materials
local function parseCost(text: string, itemSet: { [string]: string }): ({ Entry }?, string?)
	const trimmed = string.match(text, "^%s*(.-)%s*$") or ""
	if trimmed == "" or string.lower(trimmed) == "free" then
		return {}, nil
	end
	const entries: { Entry } = {}
	const seen: { [string]: boolean } = {}
	for part in string.gmatch(trimmed, "[^,]+") do
		local count, name = string.match(part, "^%s*(%d+)%s*x?%s+([%w_]+)%s*$")
		if not count then
			name, count = string.match(part, "^%s*([%w_]+)%s*[=:x]%s*(%d+)%s*$")
		end
		if not count or not name then
			return nil, `Can't read "{part}" (use "32 Wood, 16 Stone")`
		end
		const item = if next(itemSet) then itemSet[string.lower(name)] else name
		if not item then
			return nil, `Unknown item "{name}"`
		end
		const n = tonumber(count) or 0
		if n < 1 or n > MAX_COUNT then
			return nil, `{item}: count must be 1..{MAX_COUNT}`
		end
		if seen[item] then
			return nil, `{item} is listed twice`
		end
		seen[item] = true
		table.insert(entries, { Item = item, Count = n })
	end
	return entries, nil
end

-- Layout ---------------------------------------------------------------------------------------

const root = Instance.new("Frame")
root.Size = UDim2.fromScale(1, 1)
root.BorderSizePixel = 0
root.Parent = widget

const top = Instance.new("Frame")
top.Size = UDim2.new(1, 0, 0, TOP_HEIGHT)
top.BackgroundTransparency = 1
top.Parent = root

local function styleInput(target: TextBox | TextButton)
	const input = target :: GuiObject & { TextColor3: Color3 }
	input.BackgroundColor3 = color(Enum.StudioStyleGuideColor.InputFieldBackground)
	input.BorderColor3 = color(Enum.StudioStyleGuideColor.InputFieldBorder)
	input.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
	if target:IsA("TextBox") then
		target.PlaceholderColor3 = color(Enum.StudioStyleGuideColor.DimmedText)
	end
end

local function makeButton(text: string, width: number, parent: Instance): TextButton
	const b = Instance.new("TextButton")
	b.Text = text
	b.Size = UDim2.fromOffset(width, FIELD_HEIGHT)
	b.Font = Enum.Font.SourceSansBold
	b.TextSize = 15
	styleInput(b)
	b.Parent = parent
	return b
end

local function makeBox(placeholder: string, parent: Instance): TextBox
	const box = Instance.new("TextBox")
	box.PlaceholderText = placeholder
	box.Text = ""
	box.ClearTextOnFocus = false
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.Font = Enum.Font.SourceSans
	box.TextSize = 15
	styleInput(box)
	box.Parent = parent
	return box
end

local function makeLabel(text: string, size: number, parent: Instance): TextLabel
	const label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Text = text
	label.Font = Enum.Font.SourceSans
	label.TextSize = size
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
	label.Parent = parent
	return label
end

const search = makeBox("Search building or item...", top)
search.Size = UDim2.new(1, -84, 0, FIELD_HEIGHT)
search.Position = UDim2.fromOffset(4, 4)

const backButton = makeButton("< Back", 64, top)
backButton.Position = UDim2.fromOffset(4, 4)
backButton.Visible = false

const title = makeLabel("", 16, top)
title.Font = Enum.Font.SourceSansBold
title.Position = UDim2.fromOffset(76, 4)
title.Size = UDim2.new(1, -236, 0, FIELD_HEIGHT)
title.Visible = false

const resetAllButton = makeButton("Reset all", 76, top)
resetAllButton.Position = UDim2.new(1, -156, 0, 4)
resetAllButton.Visible = false

const refresh = makeButton("Refresh", 72, top)
refresh.Position = UDim2.new(1, -76, 0, 4)

const status = makeLabel("", 14, top)
status.Font = Enum.Font.SourceSansItalic
status.Size = UDim2.new(1, -8, 0, 18)
status.Position = UDim2.fromOffset(4, 31)

const scroller = Instance.new("ScrollingFrame")
scroller.Size = UDim2.new(1, 0, 1, -TOP_HEIGHT)
scroller.Position = UDim2.fromOffset(0, TOP_HEIGHT)
scroller.BorderSizePixel = 0
scroller.ScrollBarThickness = 8
scroller.AutomaticCanvasSize = Enum.AutomaticSize.Y
scroller.CanvasSize = UDim2.new()
scroller.Parent = root
const layout = Instance.new("UIListLayout")
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Padding = UDim.new(0, 2)
layout.Parent = scroller

local statusIsError = false
local function setStatus(text: string, isError: boolean?)
	statusIsError = isError == true
	status.Text = text
	status.TextColor3 = if isError
		then ERROR_COLOR
		else color(Enum.StudioStyleGuideColor.DimmedText)
end

-- Views ----------------------------------------------------------------------------------------

local data: Data? = nil
local selected: string? = nil -- building id shown in the detail view
local render: () -> ()

local function clearRows()
	for _, child in scroller:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
end

local function customCount(d: Data, id: string): number
	local n = 0
	const levels: { [number]: Cost } = d.Overrides[id] or {}
	for _ in levels do
		n += 1
	end
	return n
end

local function renderList(d: Data)
	const query = string.lower(search.Text)
	for order, building in d.Buildings do
		const first = d.Get(building.Id, 1)
		const summary = `Lv1: {formatCost(first)}`
		if query ~= "" then
			const haystack = string.lower(`{building.Name} {building.Id} {summary}`)
			if not string.find(haystack, query, 1, true) then
				continue
			end
		end
		const row = Instance.new("TextButton")
		row.LayoutOrder = order
		row.Text = ""
		row.AutoButtonColor = true
		row.Size = UDim2.new(1, -10, 0, LIST_ROW_HEIGHT)
		row.BorderSizePixel = 0
		row.BackgroundColor3 = color(Enum.StudioStyleGuideColor.Item)
		row.Parent = scroller

		const custom = customCount(d, building.Id)
		const name = makeLabel(`{building.Name}  ({building.Id}, {building.Cap} levels)`, 15, row)
		name.Font = Enum.Font.SourceSansBold
		name.Position = UDim2.fromOffset(8, 2)
		name.Size = UDim2.new(1, -16, 0, 18)
		const line = makeLabel(
			if custom > 0 then `{summary}   • {custom} custom level(s)` else summary,
			14,
			row
		)
		line.Position = UDim2.fromOffset(8, 20)
		line.Size = UDim2.new(1, -16, 0, 16)
		line.TextColor3 = if custom > 0
			then CUSTOM_COLOR
			else color(Enum.StudioStyleGuideColor.DimmedText)

		row.Activated:Connect(function()
			selected = building.Id
			render()
		end)
	end
end

local function send(body: any, done: string)
	setStatus("Saving...")
	const ok, result = request(body)
	if ok then
		setStatus(`{done}; waiting for Rojo to sync...`)
	else
		setStatus(tostring(result), true)
	end
end

local function renderDetail(d: Data, building: Building)
	title.Text = building.Name
	const overrides = d.Overrides[building.Id] or {}
	for level = 1, building.Cap do
		const custom = overrides[level] ~= nil
		const row = Instance.new("Frame")
		row.LayoutOrder = level
		row.Size = UDim2.new(1, -10, 0, LEVEL_ROW_HEIGHT)
		row.BackgroundTransparency = 1
		row.Parent = scroller

		const label = makeLabel(`Level {level}`, 15, row)
		label.Font = Enum.Font.SourceSansBold
		label.Position = UDim2.fromOffset(8, 2)
		label.Size = UDim2.fromOffset(LABEL_WIDTH - 8, FIELD_HEIGHT)
		label.TextColor3 = if custom
			then CUSTOM_COLOR
			else color(Enum.StudioStyleGuideColor.MainText)

		const box = makeBox("32 Wood, 16 Stone  (empty = free)", row)
		box.Text = formatCost(d.Get(building.Id, level))
		box.Position = UDim2.fromOffset(LABEL_WIDTH, 2)
		box.Size = UDim2.new(1, -LABEL_WIDTH - 116, 0, FIELD_HEIGHT)

		const save = makeButton("Save", 52, row)
		save.Position = UDim2.new(1, -112, 0, 2)
		const reset = makeButton("Reset", 56, row)
		reset.Position = UDim2.new(1, -56, 0, 2)
		reset.Visible = custom

		const hint = makeLabel(
			if custom
				then `Custom (formula: {formatCost(d.GetDefault(building.Id, level))})`
				else "Formula (BuildingCosts)",
			13,
			row
		)
		hint.Position = UDim2.fromOffset(LABEL_WIDTH, 27)
		hint.Size = UDim2.new(1, -LABEL_WIDTH - 8, 0, 16)
		hint.TextColor3 = if custom
			then CUSTOM_COLOR
			else color(Enum.StudioStyleGuideColor.DimmedText)

		local function submit()
			const entries, err = parseCost(box.Text, d.ItemSet)
			if not entries then
				setStatus(err or "Invalid cost", true)
				return
			end
			send(
				{ action = "set", id = building.Id, level = level, cost = entries },
				`Saved {building.Id} level {level}`
			)
		end
		save.Activated:Connect(submit)
		box.FocusLost:Connect(function(enterPressed)
			if enterPressed then
				submit()
			end
		end)
		reset.Activated:Connect(function()
			send(
				{ action = "clear", id = building.Id, level = level },
				`Reset {building.Id} level {level}`
			)
		end)
	end

	const hintRow = makeLabel("", 13, scroller)
	hintRow.LayoutOrder = building.Cap + 1
	hintRow.Size = UDim2.new(1, -16, 0, 0)
	hintRow.AutomaticSize = Enum.AutomaticSize.Y
	hintRow.TextWrapped = true
	hintRow.TextTruncate = Enum.TextTruncate.None
	hintRow.TextColor3 = color(Enum.StudioStyleGuideColor.DimmedText)
	hintRow.Text = "Enter or Save writes a level; Reset goes back to the formula. Items: "
		.. (if #d.Items > 0 then table.concat(d.Items, ", ") else "(ItemsList not loaded)")
	const padding = Instance.new("UIPadding")
	padding.PaddingLeft = UDim.new(0, 8)
	padding.PaddingTop = UDim.new(0, 6)
	padding.Parent = hintRow
end

function render()
	clearRows()
	root.BackgroundColor3 = color(Enum.StudioStyleGuideColor.MainBackground)
	scroller.BackgroundColor3 = color(Enum.StudioStyleGuideColor.MainBackground)
	const d = data
	local building: Building? = nil
	if d and selected then
		for _, b in d.Buildings do
			if b.Id == selected then
				building = b
			end
		end
	end
	const detail = building ~= nil
	search.Visible = not detail
	backButton.Visible = detail
	title.Visible = detail
	resetAllButton.Visible = detail and d ~= nil and customCount(d, selected :: string) > 0
	if not d then
		return
	end
	if building then
		renderDetail(d, building)
	else
		selected = nil
		renderList(d)
	end
end

-- Loading and live reload ----------------------------------------------------------------------

local watchConnections: { RBXScriptConnection } = {}
local reloadQueued = false

local function reload()
	const loaded, err = loadData()
	if loaded then
		data = loaded
		if not statusIsError then
			setStatus(`{#loaded.Buildings} buildings • costs are read on require (next playtest)`)
		end
	else
		setStatus(err or "Failed to load", true)
	end
	render()
end

local function queueReload()
	if reloadQueued then
		return
	end
	reloadQueued = true
	task.delay(0.2, function()
		reloadQueued = false
		statusIsError = false
		reload()
	end)
end

local function watch()
	for _, connection in watchConnections do
		connection:Disconnect()
	end
	table.clear(watchConnections)
	const folder = buildingsFolder()
	if not folder then
		return
	end
	for _, name in WATCHED do
		const module = folder:FindFirstChild(name)
		if module and module:IsA("ModuleScript") then
			table.insert(
				watchConnections,
				module:GetPropertyChangedSignal("Source"):Connect(queueReload)
			)
		end
	end
	-- Rojo may replace modules (e.g. a new file): rewire when the folder changes
	table.insert(
		watchConnections,
		folder.ChildAdded:Connect(function()
			watch()
			queueReload()
		end)
	)
end

local loadedOnce = false
local function open()
	if loadedOnce then
		return
	end
	loadedOnce = true
	watch()
	reload()
end

search:GetPropertyChangedSignal("Text"):Connect(render)
backButton.Activated:Connect(function()
	selected = nil
	render()
end)
resetAllButton.Activated:Connect(function()
	if selected then
		send({ action = "clearAll", id = selected }, `Reset every level of {selected}`)
	end
end)
refresh.Activated:Connect(function()
	statusIsError = false
	watch()
	reload()
end)

button.Click:Connect(function()
	widget.Enabled = not widget.Enabled
end)
widget:GetPropertyChangedSignal("Enabled"):Connect(function()
	button:SetActive(widget.Enabled)
	if widget.Enabled then
		open()
	end
end)
settings().Studio.ThemeChanged:Connect(function()
	for _, child in top:GetChildren() do
		if child:IsA("TextBox") or child:IsA("TextButton") then
			styleInput(child)
		end
	end
	title.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
	setStatus(status.Text, statusIsError)
	render()
end)

button:SetActive(widget.Enabled)
if widget.Enabled then
	open()
end
