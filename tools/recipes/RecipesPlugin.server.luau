--!strict

-- Colonies Recipes: a Studio widget listing every crafting recipe in the game (read live from
-- Shared.Crafting.RecipeData) and a form that adds new ones. Writes go through the local bridge
-- (tools/recipes/server.js), which edits RecipeData's PROFESSION_RECIPES list; Rojo syncs it
-- back and the list reloads when the module's Source changes.

const HttpService = game:GetService("HttpService")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const URL = "http://127.0.0.1:34901/recipes"
const ROW_HEIGHT = 44
const HEADER_HEIGHT = 24
const FIELD_HEIGHT = 24
const LABEL_WIDTH = 92
const PROFESSIONS = { "", "Fishing", "Herbalism", "Smithing", "Enchanting", "Lockpicking" }
const ERROR_COLOR = Color3.fromRGB(230, 90, 90)

type Ingredient = { Item: string, Count: number }
type Recipe = {
	Id: string,
	Name: string,
	Tier: number,
	Inputs: { Ingredient },
	Output: Ingredient,
	Profession: string?,
	Level: number?,
	Description: string?,
}

const toolbar = plugin:CreateToolbar("Colonies Recipes")
const button =
	toolbar:CreateButton("Recipes", "View and create crafting recipes", "rbxassetid://4458901886")
button.ClickableWhenViewportHidden = true

const widget = plugin:CreateDockWidgetPluginGuiAsync(
	"ColoniesRecipes",
	DockWidgetPluginGuiInfo.new(Enum.InitialDockState.Right, false, false, 400, 640, 300, 320)
)
widget.Title = "Colonies Recipes"
widget.Name = "ColoniesRecipes"

local function color(style: Enum.StudioStyleGuideColor): Color3
	return settings().Studio.Theme:GetColor(style)
end

local function request(body: any?): (boolean, any)
	const ok, response = pcall(function()
		return HttpService:RequestAsync({
			Url = URL,
			Method = if body then "POST" else "GET",
			Headers = { ["Content-Type"] = "application/json" },
			Body = if body then HttpService:JSONEncode(body) else nil,
		} :: any)
	end)
	if not ok then
		return false, "Bridge offline: run `node tools/recipes/server.js`"
	end
	const decoded = HttpService:JSONDecode(response.Body or "null")
	if not response.Success then
		return false, (if decoded then decoded.error else nil) or response.StatusMessage
	end
	return true, decoded
end

-- Game data ------------------------------------------------------------------------------------

local function findModule(path: { string }): ModuleScript?
	local node: Instance? = ReplicatedStorage
	for _, name in path do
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

local function makeBox(placeholder: string, parent: Instance): TextBox
	const box = Instance.new("TextBox")
	box.PlaceholderText = placeholder
	box.Text = ""
	box.ClearTextOnFocus = false
	box.TextXAlignment = Enum.TextXAlignment.Left
	box.Font = Enum.Font.SourceSans
	box.TextSize = 15
	box.Parent = parent
	return box
end

const search = makeBox("Search name, id, item or profession...", top)
search.Size = UDim2.new(1, -148, 0, FIELD_HEIGHT)
search.Position = UDim2.fromOffset(4, 4)

const newButton = makeButton("+ New", 64, top)
newButton.Position = UDim2.new(1, -140, 0, 4)

const refresh = makeButton("Refresh", 68, top)
refresh.Position = UDim2.new(1, -72, 0, 4)

const status = Instance.new("TextLabel")
status.BackgroundTransparency = 1
status.Size = UDim2.new(1, -8, 0, 18)
status.Position = UDim2.fromOffset(4, 31)
status.TextXAlignment = Enum.TextXAlignment.Left
status.Font = Enum.Font.SourceSansItalic
status.TextSize = 14
status.TextTruncate = Enum.TextTruncate.AtEnd
status.Parent = top

local function makeScroller(): ScrollingFrame
	const frame = Instance.new("ScrollingFrame")
	frame.Size = UDim2.new(1, 0, 1, -52)
	frame.Position = UDim2.fromOffset(0, 52)
	frame.BorderSizePixel = 0
	frame.ScrollBarThickness = 8
	frame.AutomaticCanvasSize = Enum.AutomaticSize.Y
	frame.CanvasSize = UDim2.new()
	frame.Parent = root
	const layout = Instance.new("UIListLayout")
	layout.SortOrder = Enum.SortOrder.LayoutOrder
	layout.Padding = UDim.new(0, 2)
	layout.Parent = frame
	return frame
end

const list = makeScroller()
const form = makeScroller()
form.Visible = false

local statusIsError = false
local function setStatus(text: string, isError: boolean?)
	statusIsError = isError == true
	status.Text = text
	status.TextColor3 = if isError
		then ERROR_COLOR
		else color(Enum.StudioStyleGuideColor.DimmedText)
end

-- Form -----------------------------------------------------------------------------------------

local formOrder = 0
local function formRow(label: string): Frame
	formOrder += 1
	const row = Instance.new("Frame")
	row.LayoutOrder = formOrder
	row.Size = UDim2.new(1, 0, 0, FIELD_HEIGHT + 6)
	row.BackgroundTransparency = 1
	row.Parent = form
	const text = Instance.new("TextLabel")
	text.Name = "Label"
	text.BackgroundTransparency = 1
	text.Position = UDim2.fromOffset(8, 3)
	text.Size = UDim2.fromOffset(LABEL_WIDTH - 8, FIELD_HEIGHT)
	text.Text = label
	text.Font = Enum.Font.SourceSansBold
	text.TextSize = 15
	text.TextXAlignment = Enum.TextXAlignment.Left
	text.Parent = row
	return row
end

local function formBox(label: string, placeholder: string): TextBox
	const row = formRow(label)
	const box = makeBox(placeholder, row)
	box.Position = UDim2.fromOffset(LABEL_WIDTH, 3)
	box.Size = UDim2.new(1, -LABEL_WIDTH - 12, 0, FIELD_HEIGHT)
	return box
end

const idBox = formBox("Id", "PlankBundle (letters, digits, _)")
const nameBox = formBox("Name", "Plank Bundle")
const tierBox = formBox("Workshop tier", "1..3")
const inputsBox = formBox("Inputs", "2 Wood, 1 Stone")
const outputBox = formBox("Output", "4 Planks")
const professionRow = formRow("Profession")
const professionButton = makeButton("(General)", 140, professionRow)
professionButton.Position = UDim2.fromOffset(LABEL_WIDTH, 3)
const levelBox = formBox("Prof. level", "1 (Profession recipes only)")
const descriptionBox = formBox("Description", "Shown in the crafting window")

const actionsRow = formRow("")
const createButton = makeButton("Create", 90, actionsRow)
createButton.Position = UDim2.fromOffset(LABEL_WIDTH, 3)
const cancelButton = makeButton("Back", 70, actionsRow)
cancelButton.Position = UDim2.fromOffset(LABEL_WIDTH + 98, 3)

formOrder += 1
const itemsHint = Instance.new("TextLabel")
itemsHint.LayoutOrder = formOrder
itemsHint.BackgroundTransparency = 1
itemsHint.Size = UDim2.new(1, -16, 0, 0)
itemsHint.AutomaticSize = Enum.AutomaticSize.Y
itemsHint.TextWrapped = true
itemsHint.TextXAlignment = Enum.TextXAlignment.Left
itemsHint.Font = Enum.Font.SourceSans
itemsHint.TextSize = 13
itemsHint.Parent = form
const hintPadding = Instance.new("UIPadding")
hintPadding.PaddingLeft = UDim.new(0, 8)
hintPadding.PaddingTop = UDim.new(0, 6)
hintPadding.Parent = itemsHint

local professionIndex = 1
professionButton.Activated:Connect(function()
	professionIndex = professionIndex % #PROFESSIONS + 1
	const id = PROFESSIONS[professionIndex]
	professionButton.Text = if id == "" then "(General)" else id
end)

-- Theme ----------------------------------------------------------------------------------------

local function themeInputs(parent: Instance)
	for _, child in parent:GetDescendants() do
		if child:IsA("TextBox") or (child:IsA("TextButton") and child.Parent ~= list) then
			const input = child :: GuiObject & { TextColor3: Color3 }
			input.BackgroundColor3 = color(Enum.StudioStyleGuideColor.InputFieldBackground)
			input.BorderColor3 = color(Enum.StudioStyleGuideColor.InputFieldBorder)
			input.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
			if child:IsA("TextBox") then
				child.PlaceholderColor3 = color(Enum.StudioStyleGuideColor.DimmedText)
			end
		elseif child:IsA("TextLabel") and child.Name == "Label" then
			child.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
		end
	end
end

local function applyTheme()
	for _, frame in { root, list, form } :: { GuiObject } do
		frame.BackgroundColor3 = color(Enum.StudioStyleGuideColor.MainBackground)
	end
	themeInputs(top)
	themeInputs(form)
	itemsHint.TextColor3 = color(Enum.StudioStyleGuideColor.DimmedText)
	setStatus(status.Text, statusIsError)
end

-- Data -----------------------------------------------------------------------------------------

local recipes: { Recipe } = {}
local listed: { [string]: boolean } = {}
local itemTypes: { [string]: boolean } = {}
local displayName: (string) -> string = function(item)
	return item
end
local render: () -> ()

local function ingredientText(entry: Ingredient): string
	return `{entry.Count} {displayName(entry.Item)}`
end

local function recipeText(recipe: Recipe): string
	const inputs: { string } = {}
	for _, entry in recipe.Inputs do
		table.insert(inputs, ingredientText(entry))
	end
	return `{table.concat(inputs, " + ")}  →  {ingredientText(recipe.Output)}`
end

-- "2 Wood", "Wood x2", "Wood" → { Item, Count }
local function parseIngredient(text: string): (Ingredient?, string?)
	local count, item = text:match("^%s*(%d+)%s*[xX]?%s+([%w_]+)%s*$")
	if not item then
		item, count = text:match("^%s*([%w_]+)%s*[xX]%s*(%d+)%s*$")
	end
	if not item then
		item = text:match("^%s*([%w_]+)%s*$")
		count = "1"
	end
	if not item then
		return nil, `can't read "{text}" (use "2 Wood")`
	end
	if next(itemTypes) and not itemTypes[item] then
		return nil, `unknown item "{item}"`
	end
	return { Item = item, Count = tonumber(count) or 1 }, nil
end

local function loadItems()
	const module = findModule({ "Shared", "Inventory", "ItemsList" })
	if not module then
		return
	end
	const ok, ItemsList = freshRequire(module)
	if not ok then
		return
	end
	itemTypes = {}
	const types: { string } = ItemsList.GetItemTypes()
	const names: { string } = {}
	for _, itemType in types do
		itemTypes[itemType] = true
		const id = ItemsList.GetItemId(itemType)
		const meta = if id then ItemsList.GetMetadata(id) else nil
		if not (meta and meta.isBag) then
			table.insert(names, itemType)
		end
	end
	displayName = function(item: string): string
		const id = ItemsList.GetItemId(item)
		return (if id then ItemsList.GetDisplayName(id) else nil) or item
	end
	itemsHint.Text = `Items: {table.concat(names, ", ")}`
end

local loading = false
local function load()
	if loading then
		return
	end
	loading = true
	const module = findModule({ "Shared", "Crafting", "RecipeData" })
	if not module then
		loading = false
		setStatus("ReplicatedStorage.Shared.Crafting.RecipeData not found (is Rojo synced?)", true)
		return
	end
	loadItems()
	const ok, RecipeData = freshRequire(module)
	if not ok then
		loading = false
		recipes = {}
		render()
		setStatus(`RecipeData failed to load: {RecipeData}`, true)
		return
	end
	recipes = {}
	for _, recipe in RecipeData.RECIPES do
		table.insert(recipes, recipe)
	end
	const bridgeOk, result = request()
	listed = {}
	if bridgeOk then
		for _, id in result.listed do
			listed[id] = true
		end
	end
	loading = false
	setStatus(if bridgeOk then "" else tostring(result), not bridgeOk)
	render()
end

-- List -----------------------------------------------------------------------------------------

local function makeHeader(text: string, order: number)
	const header = Instance.new("TextLabel")
	header.LayoutOrder = order
	header.Size = UDim2.new(1, 0, 0, HEADER_HEIGHT)
	header.BorderSizePixel = 0
	header.BackgroundColor3 = color(Enum.StudioStyleGuideColor.HeaderSection)
	header.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
	header.Font = Enum.Font.SourceSansBold
	header.TextSize = 15
	header.TextXAlignment = Enum.TextXAlignment.Left
	header.Text = `  {text}`
	header.Parent = list
end

local function deleteRecipe(recipe: Recipe)
	setStatus(`Deleting {recipe.Id}...`)
	task.spawn(function()
		const ok, result = request({ action = "delete", id = recipe.Id })
		setStatus(
			if ok then `Deleted {recipe.Id}; waiting for Rojo sync...` else tostring(result),
			not ok
		)
	end)
end

local function makeRow(recipe: Recipe, order: number)
	const row = Instance.new("Frame")
	row.LayoutOrder = order
	row.Size = UDim2.new(1, 0, 0, ROW_HEIGHT)
	row.BackgroundTransparency = 1
	row.Parent = list

	local tags = `T{recipe.Tier}`
	if recipe.Profession then
		tags ..= ` · {recipe.Profession} {recipe.Level or 1}`
	end
	const title = Instance.new("TextLabel")
	title.BackgroundTransparency = 1
	title.Position = UDim2.fromOffset(12, 3)
	title.Size = UDim2.new(1, -90, 0, 18)
	title.RichText = true
	title.Text = `<b>{recipe.Name}</b>  <font transparency="0.4">{recipe.Id} · {tags}</font>`
	title.Font = Enum.Font.SourceSans
	title.TextSize = 15
	title.TextXAlignment = Enum.TextXAlignment.Left
	title.TextTruncate = Enum.TextTruncate.AtEnd
	title.TextColor3 = color(Enum.StudioStyleGuideColor.MainText)
	title.Parent = row

	const detail = Instance.new("TextLabel")
	detail.BackgroundTransparency = 1
	detail.Position = UDim2.fromOffset(12, 22)
	detail.Size = UDim2.new(1, -90, 0, 16)
	detail.Text = recipeText(recipe)
	detail.Font = Enum.Font.SourceSans
	detail.TextSize = 14
	detail.TextXAlignment = Enum.TextXAlignment.Left
	detail.TextTruncate = Enum.TextTruncate.AtEnd
	detail.TextColor3 = color(Enum.StudioStyleGuideColor.DimmedText)
	detail.Parent = row
	if recipe.Description then
		row.Size = UDim2.new(1, 0, 0, ROW_HEIGHT + 16)
		const note = detail:Clone()
		note.Position = UDim2.fromOffset(12, 38)
		note.Text = recipe.Description
		note.Font = Enum.Font.SourceSansItalic
		note.TextSize = 13
		note.Parent = row
	end

	if listed[recipe.Id] then
		-- Two clicks to delete
		const delete = makeButton("Delete", 70, row)
		delete.Position = UDim2.new(1, -80, 0, 8)
		delete.TextColor3 = Color3.new(1, 1, 1)
		delete.BackgroundColor3 = Color3.fromRGB(120, 60, 60)
		local armed = false
		delete.Activated:Connect(function()
			if armed then
				deleteRecipe(recipe)
				return
			end
			armed = true
			delete.Text = "Sure?"
			delete.BackgroundColor3 = Color3.fromRGB(190, 60, 60)
			task.delay(3, function()
				armed = false
				delete.Text = "Delete"
				delete.BackgroundColor3 = Color3.fromRGB(120, 60, 60)
			end)
		end)
	else
		const tag = Instance.new("TextLabel")
		tag.BackgroundTransparency = 1
		tag.Position = UDim2.new(1, -84, 0, 8)
		tag.Size = UDim2.fromOffset(78, 18)
		tag.Text = "EquipmentData"
		tag.Font = Enum.Font.SourceSansItalic
		tag.TextSize = 12
		tag.TextColor3 = color(Enum.StudioStyleGuideColor.DimmedText)
		tag.Parent = row
	end
end

function render()
	for _, child in list:GetChildren() do
		if child:IsA("GuiObject") then
			child:Destroy()
		end
	end
	const query = search.Text:lower()
	-- Group: General first, then professions in PROFESSIONS order
	const groups: { [string]: { Recipe } } = {}
	local shown = 0
	for _, recipe in recipes do
		const haystack =
			`{recipe.Id} {recipe.Name} {recipe.Profession or "general"} {recipeText(recipe)}`
		if query ~= "" and not haystack:lower():find(query, 1, true) then
			continue
		end
		const key = recipe.Profession or ""
		groups[key] = groups[key] or {}
		table.insert(groups[key], recipe)
		shown += 1
	end
	local order = 0
	for _, profession in PROFESSIONS do
		const group = groups[profession]
		if not group then
			continue
		end
		table.sort(group, function(a: Recipe, b: Recipe): boolean
			if (a.Level or 1) ~= (b.Level or 1) then
				return (a.Level or 1) < (b.Level or 1)
			elseif a.Tier ~= b.Tier then
				return a.Tier < b.Tier
			end
			return a.Name < b.Name
		end)
		order += 1
		makeHeader(`{if profession == "" then "General" else profession}  ({#group})`, order)
		for _, recipe in group do
			order += 1
			makeRow(recipe, order)
		end
	end
	if not statusIsError and not loading then
		setStatus(`{shown} of {#recipes} recipes`)
	end
end

-- Create ---------------------------------------------------------------------------------------

local function showForm(open: boolean)
	form.Visible = open
	list.Visible = not open
	search.Visible = not open
	newButton.Text = if open then "List" else "+ New"
end

local function readForm(): (Recipe?, string?)
	const id = idBox.Text:gsub("%s", "")
	if not id:match("^%a[%w_]*$") then
		return nil, "Id: start with a letter; letters, digits and _ only"
	end
	for _, recipe in recipes do
		if recipe.Id == id then
			return nil, `Id {id} already exists`
		end
	end
	const name = if nameBox.Text:match("%S") then nameBox.Text else id
	const tier = tonumber(tierBox.Text)
	if not tier or tier ~= math.floor(tier) or tier < 1 or tier > 3 then
		return nil, "Workshop tier must be 1, 2 or 3"
	end
	const inputs: { Ingredient } = {}
	for _, part in inputsBox.Text:split(",") do
		if part:match("^%s*$") then
			continue
		end
		const entry, err = parseIngredient(part)
		if not entry then
			return nil, `Inputs: {err}`
		end
		table.insert(inputs, entry)
	end
	if #inputs == 0 then
		return nil, "Inputs: add at least one ingredient"
	end
	const output, outErr = parseIngredient(outputBox.Text)
	if not output then
		return nil, `Output: {outErr}`
	end
	const profession = PROFESSIONS[professionIndex]
	local level: number? = nil
	if profession ~= "" then
		level = if levelBox.Text:match("%S") then tonumber(levelBox.Text) else 1
		if not level or level ~= math.floor(level) or level < 1 then
			return nil, "Prof. level must be a whole number ≥ 1"
		end
	end
	const description = if descriptionBox.Text:match("%S") then descriptionBox.Text else nil
	return {
		Id = id,
		Name = name,
		Tier = tier,
		Inputs = inputs,
		Output = output,
		Profession = if profession ~= "" then profession else nil,
		Level = level,
		Description = description,
	},
		nil
end

local busy = false
createButton.Activated:Connect(function()
	if busy then
		return
	end
	const recipe, err = readForm()
	if not recipe then
		setStatus(err or "invalid recipe", true)
		return
	end
	const taken: { string } = {}
	for _, existing in recipes do
		table.insert(taken, existing.Id)
	end
	busy = true
	setStatus(`Creating {recipe.Id}...`)
	task.spawn(function()
		const ok, result = request({ action = "create", recipe = recipe, taken = taken })
		busy = false
		if not ok then
			setStatus(tostring(result), true)
			return
		end
		for _, box in { idBox, nameBox, inputsBox, outputBox, descriptionBox } do
			box.Text = ""
		end
		setStatus(`Created {recipe.Id}; waiting for Rojo sync...`)
		showForm(false)
	end)
end)

cancelButton.Activated:Connect(function()
	showForm(false)
end)

newButton.Activated:Connect(function()
	showForm(not form.Visible)
end)

-- Wiring ---------------------------------------------------------------------------------------

-- Reload when Rojo syncs a new RecipeData Source (debounced; one edit can fire several times)
local watched: ModuleScript? = nil
local reloadQueued = false
local function watch()
	const module = findModule({ "Shared", "Crafting", "RecipeData" })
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

search:GetPropertyChangedSignal("Text"):Connect(render)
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
