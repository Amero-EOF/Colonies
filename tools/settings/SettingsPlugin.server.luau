--!strict

-- Colonies Settings: a Studio widget listing every top-level literal constant in src/
-- (`const NAME = 12`). Edits go through the local bridge (tools/settings/server.js), which
-- rewrites the source file; Rojo syncs it back. Changes apply on the next playtest.

const HttpService = game:GetService("HttpService")

const URL = "http://127.0.0.1:34900/settings"
const ROW_HEIGHT = 40
const HEADER_HEIGHT = 24
-- Pixels per tree level for rows; spaces per level for header text
const INDENT = 12
const INDENT_SPACES = 3

type Setting = {
	file: string,
	line: number,
	name: string,
	type: "number" | "boolean" | "string",
	value: string,
	note: string,
}

const toolbar = plugin:CreateToolbar("Colonies")
const button = toolbar:CreateButton(
	"Settings",
	"Edit game settings (source constants)",
	"rbxassetid://4458901886"
)
button.ClickableWhenViewportHidden = true

const widget = plugin:CreateDockWidgetPluginGuiAsync(
	"ColoniesSettings",
	DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Right, false, false, 380, 600, 280, 300)
)
widget.Title = "Colonies Settings"
widget.Name = "ColoniesSettings"

local function color(
	style: Enum.StudioStyleGuideColor,
	modifier: Enum.StudioStyleGuideModifier?
): Color3
	return settings().Studio.Theme:GetColor(style, modifier)
end

local function request(method: "GET" | "POST", body: any?): (boolean, any)
	const ok, response = pcall(function()
		return HttpService:RequestAsync({
			Url = URL,
			Method = method,
			Headers = { ["Content-Type"] = "application/json" },
			Body = if body then HttpService:JSONEncode(body) else nil,
		} :: any)
	end)
	if not ok then
		return false, "Bridge offline: run `node tools/settings/server.js`"
	end
	const decoded = HttpService:JSONDecode(response.Body or "null")
	if not response.Success then
		return false, (if decoded then decoded.error else nil) or response.StatusMessage
	end
	return true, decoded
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

const search = Instance.new("TextBox")
search.PlaceholderText = "Search name, file or note..."
search.Text = ""
search.ClearTextOnFocus = false
search.Size = UDim2.new(1, -84, 0, 24)
search.Position = UDim2.fromOffset(4, 4)
search.TextXAlignment = Enum.TextXAlignment.Left
search.Font = Enum.Font.SourceSans
search.TextSize = 15
search.Parent = top

const refresh = Instance.new("TextButton")
refresh.Text = "Refresh"
refresh.Size = UDim2.fromOffset(72, 24)
refresh.Position = UDim2.new(1, -76, 0, 4)
refresh.Font = Enum.Font.SourceSansBold
refresh.TextSize = 15
refresh.Parent = top

const status = Instance.new("TextLabel")
status.BackgroundTransparency = 1
status.Size = UDim2.new(1, -8, 0, 18)
status.Position = UDim2.fromOffset(4, 31)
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
layout.Parent = list

local function setStatus(text: string, isError: boolean?)
	status.Text = text
	status.TextColor3 = if isError
		then Color3.fromRGB(230, 90, 90)
		else color(Enum.StudioStyleGuideColor.DimmedText)
end

local function applyTheme()
	root.BackgroundColor3 = color(Enum.StudioStyleGuideColor.MainBackground)
	list.BackgroundColor3 = color(Enum.StudioStyleGuideColor.MainBackground)
	for _, box in { search, refresh } :: { GuiObject } do
		box.BackgroundColor3 = color(Enum.StudioStyleGuideColor.InputFieldBackground)
		box.BorderColor3 = color(Enum.StudioStyleGuideColor.InputFieldBorder)
	end
	search.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
	search.PlaceholderColor3 = color(Enum.StudioStyleGuideColor.DimmedText)
	refresh.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
end

-- Rows -----------------------------------------------------------------------------------------

local settingsList: { Setting } = {}
const expanded: { [string]: boolean } = {}
local render: () -> ()

local function commit(setting: Setting, value: string, onFail: () -> ())
	if value == setting.value then
		return
	end
	setStatus(`Saving {setting.name}...`)
	task.spawn(function()
		const ok, result = request("POST", {
			file = setting.file,
			line = setting.line,
			name = setting.name,
			value = value,
		})
		if ok then
			setting.value = value
			setStatus(`{setting.name} = {value}  ({setting.file}:{setting.line})`)
		else
			setStatus(tostring(result), true)
			onFail()
		end
	end)
end

local function makeRow(setting: Setting, order: number, depth: number)
	const indent = 14 + depth * INDENT
	const row = Instance.new("Frame")
	row.LayoutOrder = order
	row.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
	row.BackgroundColor3 = color(Enum.StudioStyleGuideColor.MainBackground)
	row.BorderSizePixel = 0
	row.Parent = list

	const name = Instance.new("TextLabel")
	name.BackgroundTransparency = 1
	name.Position = UDim2.fromOffset(indent, 2)
	name.Size = UDim2.new(1, -126 - indent, 0, 18)
	name.Text = setting.name
	name.Font = Enum.Font.SourceSansBold
	name.TextSize = 15
	name.TextXAlignment = Enum.TextXAlignment.Left
	name.TextTruncate = Enum.TextTruncate.AtEnd
	name.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
	name.Parent = row

	const note = Instance.new("TextLabel")
	note.BackgroundTransparency = 1
	note.Position = UDim2.fromOffset(indent, 20)
	note.Size = UDim2.new(1, -126 - indent, 0, 16)
	note.Text = if setting.note ~= "" then setting.note else `line {setting.line}`
	note.Font = Enum.Font.SourceSans
	note.TextSize = 13
	note.TextXAlignment = Enum.TextXAlignment.Left
	note.TextTruncate = Enum.TextTruncate.AtEnd
	note.TextColor3 = color(Enum.StudioStyleGuideColor.DimmedText)
	note.Parent = row

	if setting.type == "boolean" then
		const toggle = Instance.new("TextButton")
		toggle.Size = UDim2.fromOffset(110, 24)
		toggle.Position = UDim2.new(1, -118, 0, 8)
		toggle.Font = Enum.Font.SourceSansBold
		toggle.TextSize = 15
		toggle.TextColor3 = Color3.new(1, 1, 1)
		toggle.Parent = row
		local function paint(value: string)
			toggle.Text = value
			toggle.BackgroundColor3 = if value == "true"
				then Color3.fromRGB(60, 150, 80)
				else Color3.fromRGB(150, 60, 60)
		end
		paint(setting.value)
		toggle.Activated:Connect(function()
			const old = setting.value
			const new = if old == "true" then "false" else "true"
			paint(new)
			commit(setting, new, function()
				paint(old)
			end)
		end)
	else
		const box = Instance.new("TextBox")
		box.Size = UDim2.fromOffset(110, 24)
		box.Position = UDim2.new(1, -118, 0, 8)
		box.Text = setting.value
		box.ClearTextOnFocus = false
		box.Font = Enum.Font.Code
		box.TextSize = 14
		box.BackgroundColor3 = color(Enum.StudioStyleGuideColor.InputFieldBackground)
		box.BorderColor3 = color(Enum.StudioStyleGuideColor.InputFieldBorder)
		box.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
		box.Parent = row
		box.FocusLost:Connect(function()
			const value = if setting.type == "number" then box.Text:gsub("%s", "") else box.Text
			if setting.type == "number" and not tonumber(value) then
				setStatus(`{setting.name}: not a number`, true)
				box.Text = setting.value
				return
			end
			commit(setting, value, function()
				box.Text = setting.value
			end)
		end)
	end
end

type Node = {
	name: string,
	path: string,
	folders: { [string]: Node },
	settings: { Setting },
	count: number,
}

local function newNode(name: string, path: string): Node
	return { name = name, path = path, folders = {}, settings = {}, count = 0 }
end

local function makeHeader(node: Node, isFile: boolean, depth: number, open: boolean, order: number)
	const header = Instance.new("TextButton")
	header.LayoutOrder = order
	header.Size = UDim2.new(1, 0, 0, HEADER_HEIGHT)
	header.AutoButtonColor = true
	header.BorderSizePixel = 0
	header.BackgroundColor3 = color(
		if isFile
			then Enum.StudioStyleGuideColor.Titlebar
			else Enum.StudioStyleGuideColor.HeaderSection
	)
	header.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
	header.Font = if isFile then Enum.Font.SourceSans else Enum.Font.SourceSansBold
	header.TextSize = 14
	header.TextXAlignment = Enum.TextXAlignment.Left
	header.TextTruncate = Enum.TextTruncate.AtEnd
	const arrow = if open then "▼" else "▶"
	const label = if isFile then node.name else `{node.name}/`
	header.Text = `{string.rep(" ", 2 + depth * INDENT_SPACES)}{arrow}  {label}  ({node.count})`
	header.Parent = list
	header.Activated:Connect(function()
		expanded[node.path] = not open
		render()
	end)
end

local function sortedKeys(map: { [string]: any }): { string }
	const keys: { string } = {}
	for key in map do
		table.insert(keys, key)
	end
	table.sort(keys)
	return keys
end

function render()
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	const query = search.Text:lower()
	const searching = query ~= ""

	-- Folder tree from the file paths (src/ stripped); files are nodes holding settings
	const tree = newNode("src", "src")
	local shown = 0
	local fileCount = 0
	for _, setting in settingsList do
		if
			searching
			and not (
				setting.name:lower():find(query, 1, true)
				or setting.file:lower():find(query, 1, true)
				or setting.note:lower():find(query, 1, true)
			)
		then
			continue
		end
		const parts = setting.file:gsub("^src/", ""):split("/")
		local node = tree
		node.count += 1
		for index, part in parts do
			local nextNode = node.folders[part]
			if not nextNode then
				nextNode = newNode(part, `{node.path}/{part}`)
				node.folders[part] = nextNode
				if index == #parts then
					fileCount += 1
				end
			end
			node = nextNode
			node.count += 1
		end
		table.insert(node.settings, setting)
		shown += 1
	end

	local order = 0
	local function draw(node: Node, depth: number)
		-- Folders first, then files, each alphabetical
		const keys = sortedKeys(node.folders)
		const ordered: { Node } = {}
		for _, wantFile in { false, true } do
			for _, key in keys do
				const child = node.folders[key]
				if (#child.settings > 0) == wantFile then
					table.insert(ordered, child)
				end
			end
		end
		for _, child in ordered do
			const isFile = #child.settings > 0
			const open = searching or expanded[child.path] == true
			order += 1
			makeHeader(child, isFile, depth, open, order)
			if not open then
				continue
			end
			if isFile then
				for _, setting in child.settings do
					order += 1
					makeRow(setting, order, depth + 1)
				end
			else
				draw(child, depth + 1)
			end
		end
	end
	draw(tree, 0)

	if status.TextColor3 ~= Color3.fromRGB(230, 90, 90) then
		setStatus(`{shown} settings in {fileCount} files - edits apply on next playtest`)
	end
end

local loading = false
local function load()
	if loading then
		return
	end
	loading = true
	setStatus("Loading...")
	const ok, result = request("GET")
	loading = false
	if not ok then
		settingsList = {}
		render()
		setStatus(tostring(result), true)
		return
	end
	settingsList = result :: { Setting }
	setStatus("")
	render()
end

search:GetPropertyChangedSignal("Text"):Connect(render)
refresh.Activated:Connect(function()
	task.spawn(load)
end)
button.Click:Connect(function()
	widget.Enabled = not widget.Enabled
end)
widget:GetPropertyChangedSignal("Enabled"):Connect(function()
	button:SetActive(widget.Enabled)
	if widget.Enabled and #settingsList == 0 then
		task.spawn(load)
	end
end)
settings().Studio.ThemeChanged:Connect(function()
	applyTheme()
	render()
end)

applyTheme()
button:SetActive(widget.Enabled)
if widget.Enabled then
	task.spawn(load)
end
