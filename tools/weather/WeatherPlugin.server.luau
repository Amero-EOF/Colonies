--!strict

-- Colonies Weather: a Studio widget listing every weather event (read live from
-- Shared.Weather.WeatherData) with its rarity (Weight) and when it can roll (Day / Night / Both),
-- plus the resulting chance at morning and at dusk. Edits go through the local bridge
-- (tools/weather/server.js), which rewrites WeatherData.luau; Rojo syncs it back and the list
-- reloads when the module's Source changes. Changes apply on the next playtest.

const HttpService = game:GetService("HttpService")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const URL = "http://127.0.0.1:34902/weather"
const ROW_HEIGHT = 50
const FIELD_HEIGHT = 24
const TIMES = { "Day", "Night", "Both" }
const ERROR_COLOR = Color3.fromRGB(230, 90, 90)
const TIME_COLORS: { [string]: Color3 } = {
	Day = Color3.fromRGB(205, 160, 60),
	Night = Color3.fromRGB(80, 100, 190),
	Both = Color3.fromRGB(90, 140, 110),
}

type Weather = {
	Id: string,
	Name: string,
	Weight: number,
	Time: string,
	Growth: number,
	WorkAtNight: boolean,
	Stormboat: boolean,
}

const toolbar = plugin:CreateToolbar("Colonies Weather")
const button = toolbar:CreateButton(
	"Weather",
	"Tweak weather rarity and time of day",
	"rbxassetid://4458901886"
)
button.ClickableWhenViewportHidden = true

const widget = plugin:CreateDockWidgetPluginGuiAsync(
	"ColoniesWeather",
	DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Right, false, false, 380, 420, 300, 240)
)
widget.Title = "Colonies Weather"
widget.Name = "ColoniesWeather"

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
		return false, "Bridge offline: run `node tools/weather/server.js`"
	end
	const decoded = HttpService:JSONDecode(response.Body or "null")
	if not response.Success then
		return false, (if decoded then decoded.error else nil) or response.StatusMessage
	end
	return true, decoded
end

local function findModule(): ModuleScript?
	local node: Instance? = ReplicatedStorage
	for _, name in { "Shared", "Weather", "WeatherData" } do
		node = if node then node:FindFirstChild(name) else nil
	end
	return if node and node:IsA("ModuleScript") then node else nil
end

-- A fresh copy each time so edits synced by Rojo show up (require caches the original)
local function freshRequire(module: ModuleScript): (boolean, any)
	const copy = module:Clone()
	const ok, result = pcall(require, copy)
	copy:Destroy()
	return ok, result
end

-- Layout ---------------------------------------------------------------------------------------

const root = Instance.new("Frame")
root.Size = UDim2.fromScale(1, 1)
root.BorderSizePixel = 0
root.Parent = widget

const top = Instance.new("Frame")
top.Size = UDim2.new(1, 0, 0, 52)
top.BackgroundTransparency = 1
top.Parent = root

local function makeButton(text: string, width: number, parent: Instance): TextButton
	const b = Instance.new("TextButton")
	b.Text = text
	b.Size = UDim2.fromOffset(width, FIELD_HEIGHT)
	b.Font = Enum.Font.SourceSansBold
	b.TextSize = 15
	b.Parent = parent
	return b
end

local function themeInput(input: GuiObject)
	input.BackgroundColor3 = color(Enum.StudioStyleGuideColor.InputFieldBackground)
	input.BorderColor3 = color(Enum.StudioStyleGuideColor.InputFieldBorder)
	const text: any = input
	text.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
end

const refresh = makeButton("Refresh", 68, top)
refresh.Position = UDim2.new(1, -72, 0, 4)

const hint = Instance.new("TextLabel")
hint.BackgroundTransparency = 1
hint.Size = UDim2.new(1, -84, 0, FIELD_HEIGHT)
hint.Position = UDim2.fromOffset(6, 4)
hint.TextXAlignment = Enum.TextXAlignment.Left
hint.Font = Enum.Font.SourceSans
hint.TextSize = 13
hint.TextWrapped = true
hint.Text = "Weight = rarity among weathers allowed then. Rolls at morning and dusk."
hint.Parent = top

const status = Instance.new("TextLabel")
status.BackgroundTransparency = 1
status.Size = UDim2.new(1, -8, 0, 18)
status.Position = UDim2.fromOffset(6, 31)
status.TextXAlignment = Enum.TextXAlignment.Left
status.Font = Enum.Font.SourceSansItalic
status.TextSize = 14
status.TextTruncate = Enum.TextTruncate.AtEnd
status.Parent = top

const list = Instance.new("ScrollingFrame")
list.Size = UDim2.new(1, 0, 1, -52)
list.Position = UDim2.fromOffset(0, 52)
list.BorderSizePixel = 0
list.ScrollBarThickness = 8
list.AutomaticCanvasSize = Enum.AutomaticSize.Y
list.CanvasSize = UDim2.new()
list.Parent = root
const layout = Instance.new("UIListLayout")
layout.SortOrder = Enum.SortOrder.LayoutOrder
layout.Padding = UDim.new(0, 2)
layout.Parent = list

local statusIsError = false
local function setStatus(text: string, isError: boolean?)
	statusIsError = isError == true
	status.Text = text
	status.TextColor3 = if isError
		then ERROR_COLOR
		else color(Enum.StudioStyleGuideColor.DimmedText)
end

local function applyTheme()
	root.BackgroundColor3 = color(Enum.StudioStyleGuideColor.MainBackground)
	list.BackgroundColor3 = color(Enum.StudioStyleGuideColor.MainBackground)
	hint.TextColor3 = color(Enum.StudioStyleGuideColor.DimmedText)
	themeInput(refresh)
	setStatus(status.Text, statusIsError)
end

-- Data -----------------------------------------------------------------------------------------

local weathers: { Weather } = {}
local busy = false

local function allowed(weather: Weather, isNight: boolean): boolean
	return weather.Time == "Both" or weather.Time == (if isNight then "Night" else "Day")
end

-- Percent chance to roll at morning (isNight false) or dusk (isNight true)
local function chance(weather: Weather, isNight: boolean): number
	if not allowed(weather, isNight) then
		return 0
	end
	local total = 0
	for _, other in weathers do
		if allowed(other, isNight) then
			total += math.max(other.Weight, 0)
		end
	end
	return if total > 0 then math.max(weather.Weight, 0) / total * 100 else 0
end

local function effects(weather: Weather): string
	const parts = { `growth x{weather.Growth}` }
	if weather.WorkAtNight then
		table.insert(parts, "work at night")
	end
	if weather.Stormboat then
		table.insert(parts, "Stormboat")
	end
	return table.concat(parts, " · ")
end

local function send(weather: Weather, body: { [string]: any })
	if busy then
		return
	end
	busy = true
	body.id = weather.Id
	setStatus(`Saving {weather.Name}...`)
	task.spawn(function()
		const ok, result = request(body)
		busy = false
		setStatus(
			if ok then `Saved {weather.Name}; waiting for Rojo sync...` else tostring(result),
			not ok
		)
	end)
end

-- List -----------------------------------------------------------------------------------------

local function makeLabel(
	parent: Instance,
	position: UDim2,
	size: UDim2,
	textSize: number
): TextLabel
	const label = Instance.new("TextLabel")
	label.BackgroundTransparency = 1
	label.Position = position
	label.Size = size
	label.Font = Enum.Font.SourceSans
	label.TextSize = textSize
	label.TextXAlignment = Enum.TextXAlignment.Left
	label.TextTruncate = Enum.TextTruncate.AtEnd
	label.RichText = true
	label.Parent = parent
	return label
end

local function makeRow(weather: Weather, order: number)
	const row = Instance.new("Frame")
	row.LayoutOrder = order
	row.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
	row.BackgroundTransparency = 1
	row.Parent = list

	const title = makeLabel(row, UDim2.fromOffset(10, 4), UDim2.new(1, -170, 0, 20), 16)
	title.Text = `<b>{weather.Name}</b>  <font transparency="0.4">{weather.Id}</font>`
	title.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)

	const day = chance(weather, false)
	const night = chance(weather, true)
	const detail = makeLabel(row, UDim2.fromOffset(10, 25), UDim2.new(1, -170, 0, 18), 13)
	detail.Text = string.format("Morning %.1f%% · Dusk %.1f%% · %s", day, night, effects(weather))
	detail.TextColor3 = color(Enum.StudioStyleGuideColor.DimmedText)

	-- Weight box: saves on Enter / focus lost when the number changed
	const weightBox = Instance.new("TextBox")
	weightBox.Size = UDim2.fromOffset(60, FIELD_HEIGHT)
	weightBox.Position = UDim2.new(1, -158, 0, 12)
	weightBox.Text = tostring(weather.Weight)
	weightBox.ClearTextOnFocus = false
	weightBox.Font = Enum.Font.SourceSans
	weightBox.TextSize = 15
	weightBox.Parent = row
	themeInput(weightBox)
	weightBox.FocusLost:Connect(function()
		const value = tonumber(weightBox.Text)
		if not value or value < 0 or value ~= value then
			weightBox.Text = tostring(weather.Weight)
			setStatus("Weight must be a number ≥ 0", true)
			return
		end
		if value ~= weather.Weight then
			send(weather, { weight = value })
		end
	end)

	-- Time button: click cycles Day → Night → Both and saves
	const timeButton = makeButton(weather.Time, 80, row)
	timeButton.Position = UDim2.new(1, -92, 0, 12)
	themeInput(timeButton)
	timeButton.TextColor3 = Color3.new(1, 1, 1)
	timeButton.BackgroundColor3 = TIME_COLORS[weather.Time]
		or color(Enum.StudioStyleGuideColor.Button)
	timeButton.Activated:Connect(function()
		const index = table.find(TIMES, weather.Time) or 0
		const nextTime = TIMES[index % #TIMES + 1]
		timeButton.Text = nextTime
		timeButton.BackgroundColor3 = TIME_COLORS[nextTime]
		send(weather, { time = nextTime })
	end)
end

local function render()
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	for order, weather in weathers do
		makeRow(weather, order)
	end
end

local function load()
	const module = findModule()
	if not module then
		setStatus("ReplicatedStorage.Shared.Weather.WeatherData not found (is Rojo synced?)", true)
		return
	end
	const ok, WeatherData = freshRequire(module)
	if not ok then
		setStatus(`WeatherData failed to load: {WeatherData}`, true)
		return
	end
	weathers = {}
	for _, id in WeatherData.ORDER do
		const info = WeatherData.WEATHER[id]
		table.insert(weathers, {
			Id = info.Id,
			Name = info.Name,
			Weight = info.Weight,
			Time = info.Time or "Both",
			Growth = info.Growth,
			WorkAtNight = info.WorkAtNight,
			Stormboat = info.Stormboat,
		})
	end
	render()
	if not statusIsError then
		setStatus(`{#weathers} weathers · edits apply on the next playtest`)
	end
end

-- Wiring ---------------------------------------------------------------------------------------

-- Reload when Rojo syncs a new WeatherData Source (debounced; one edit can fire several times)
local watched: ModuleScript? = nil
local reloadQueued = false
local function watch()
	const module = findModule()
	if not module or module == watched then
		return
	end
	watched = module
	module:GetPropertyChangedSignal("Source"):Connect(function()
		if reloadQueued or not widget.Enabled then
			return
		end
		reloadQueued = true
		task.delay(0.3, function()
			reloadQueued = false
			statusIsError = false
			load()
		end)
	end)
end

local loaded = false
local function open()
	watch()
	loaded = true
	task.spawn(load)
end

refresh.Activated:Connect(function()
	statusIsError = false
	open()
end)
button.Click:Connect(function()
	widget.Enabled = not widget.Enabled
end)
widget:GetPropertyChangedSignal("Enabled"):Connect(function()
	button:SetActive(widget.Enabled)
	if widget.Enabled and not loaded then
		open()
	end
end)
settings().Studio.ThemeChanged:Connect(function()
	applyTheme()
	render()
end)

applyTheme()
button:SetActive(widget.Enabled)
if widget.Enabled then
	open()
end
