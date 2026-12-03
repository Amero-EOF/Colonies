--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared

const vide = require(Packages.vide)
const BagSizes = require(Shared.Inventory.BagSizes)
const BuildingCosts = require(Shared.Buildings.BuildingCosts)
const BuildingData = require(Shared.Buildings.BuildingData)
const BuildingModels = require(Shared.Buildings.BuildingModels)
const BuildingTypes = require(Shared.Buildings.BuildingTypes)
const BuildingUnlocks = require(Shared.Buildings.BuildingUnlocks)
const FarmData = require(Shared.Farm.FarmData)
const FishData = require(Shared.Fish.FishData)
const ItemsList = require(Shared.Inventory.ItemsList)
const RecipeData = require(Shared.Crafting.RecipeData)
const YardData = require(Shared.Yard.YardData)
const ColonyStore = require(script.Parent.Parent.Parent.Colony.ColonyStore)
const attributeSource = require(script.Parent.Parent.attributeSource)

const create = vide.create
const source = vide.source
const show = vide.show
const derive = vide.derive
const values = vide.values
const effect = vide.effect
const cleanup = vide.cleanup
const untrack = vide.untrack

type BuildingId = BuildingTypes.BuildingId
type BuildingInfo = BuildingTypes.BuildingInfo

const FONT = Font.fromEnum(Enum.Font.SourceSans)
const FONT_BOLD = Font.new(FONT.Family, Enum.FontWeight.Bold)

const TEXT_COLOR = Color3.fromRGB(240, 232, 218)
const MUTED_COLOR = Color3.fromRGB(165, 152, 134)
const PANEL_COLOR = Color3.fromRGB(30, 26, 22)
const SIDEBAR_COLOR = Color3.fromRGB(22, 19, 16)
const CARD_COLOR = Color3.fromRGB(44, 38, 32)
const CARD_HOVER = Color3.fromRGB(58, 50, 42)
const SELECTED_COLOR = Color3.fromRGB(78, 64, 44)
const BORDER_COLOR = Color3.fromRGB(92, 76, 54)
const ACCENT_COLOR = Color3.fromRGB(222, 178, 96)
const BUILD_COLOR = Color3.fromRGB(64, 122, 62)
const BLOCKED_COLOR = Color3.fromRGB(70, 64, 58)
const PLAYER_ONLY_COLOR = Color3.fromRGB(230, 80, 70)
const MARGIN = 16

-- The Tier highlight's colour per tier (levels past the end use the last)
const TIER_COLORS = { "#D9443A", "#E0892E", "#D8B42E", "#4CAF50", "#3D8BD9", "#9B59D9" }

type Props = {
	-- Starts the placement ghost for a new building
	OnPlace: (BuildingId) -> (),
}

-- Pinned buildings outlive the menu (kept for the session)
const pinned: vide.Source<{ BuildingId }> = source({})

-- The template's Tier highlight: rich-text mark in the tier's colour
local function tierMark(tier: number): string
	local color = TIER_COLORS[math.clamp(tier, 1, #TIER_COLORS)]
	return `<mark color="{color}" transparency="0.25">  Tier {tier}  </mark>`
end

-- "BakedClay" -> "Baked Clay" (DisplayName when the item has one)
local function itemName(itemType: string): string
	local item = ItemsList.GetItemByItemType(itemType)
	local display = item and item.Metadata.DisplayName
	return if display then display else (itemType:gsub("(%l)(%u)", "%1 %2"))
end

-- Players use these themselves; no colonist works or lives there
local function isPlayerOnly(info: BuildingInfo): boolean
	local components = info.Components
	return (components.PrivateStorage ~= nil or components.Crafting ~= nil)
		and components.Workplace == nil
		and components.Housing == nil
end

-- What a building gives at `level`, from its components and the shared tuning data
local function getTierLines(info: BuildingInfo, level: number): { string }
	local lines: { string } = {}
	local components = info.Components

	if level == 1 then
		if components.Workplace then
			table.insert(lines, `Employs: {table.concat(components.Workplace.Jobs, ", ")}`)
		end
		local bag = components.WorkerStorage or components.PrivateStorage
		if bag and BagSizes[bag.BagItem] then
			table.insert(lines, `{BagSizes[bag.BagItem]} storage slots`)
		end
		if info.LimitPerTier then
			table.insert(lines, `Up to {info.LimitPerTier} per Town Hall level`)
		elseif info.Limit then
			table.insert(
				lines,
				if info.Limit == 1 then "Only one per colony" else `Up to {info.Limit} per colony`
			)
		end
	end

	if components.Housing then
		table.insert(lines, `{BuildingUnlocks.GetBeds(info.Id, level)} beds`)
	end
	if components.Field then
		table.insert(
			lines,
			`{#FarmData.GetUnlockedWedges(level)} of {FarmData.WEDGE_COUNT} field plots`
		)
	end
	if components.Yard then
		local yard = YardData.YARDS[components.Yard.Kind]
		if yard then
			table.insert(
				lines,
				`{YardData.GetNodeCount(yard, level)} {yard.NodePlural} in the yard`
			)
		end
	end
	if info.Id == "FisherHut" then
		local odds: { string } = {}
		for _, chance in FishData.GetOdds(level) do
			table.insert(odds, `{chance.Fish} {chance.Weight}%`)
		end
		table.insert(lines, `Catches {table.concat(odds, " · ")}`)
	elseif info.Id == "Mine" and level > 1 then
		table.insert(lines, `+{(level - 1) * 25}% ore per trip`)
	end
	if components.Crafting then
		local recipes = #RecipeData.GetByTier(level)
		if recipes > 0 then
			table.insert(lines, `{recipes} new recipe{if recipes == 1 then "" else "s"}`)
		end
	end

	local note = info.TierNotes and info.TierNotes[level]
	if note then
		table.insert(lines, note)
	end

	if level > 1 then
		table.insert(
			lines,
			if info.Id == "TownHall"
				then `Needs Builder's Hut level {level}`
				else `Needs Town Hall level {level - 1}`
		)
	end
	if #lines == 0 then
		table.insert(lines, if level == 1 then info.Description else "Bigger and sturdier")
	end
	return lines
end

-- Scaled rich-text label capped at `MaxTextSize`
local function label(props: { [any]: any })
	local maxSize = props.MaxTextSize or 18
	props.MaxTextSize = nil
	props.BackgroundTransparency = 1
	props.TextColor3 = props.TextColor3 or TEXT_COLOR
	props.FontFace = props.FontFace or FONT
	props.TextScaled = true
	props.RichText = true
	table.insert(props, create("UITextSizeConstraint")({ MaxTextSize = maxSize }))
	return create("TextLabel")(props)
end

local function corner(radius: number?)
	return create("UICorner")({ CornerRadius = UDim.new(0, radius or 8) })
end

local function stroke(color: Color3?, thickness: number?)
	return create("UIStroke")({
		Color = color or BORDER_COLOR,
		Thickness = thickness or 1,
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
	})
end

-- Gold outline while `active`
local function highlight(active: () -> boolean)
	return create("UIStroke")({
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = ACCENT_COLOR,
		Thickness = 1.5,
		Transparency = function()
			return if active() then 0 else 1
		end,
	})
end

local function padding(left: number, top: number?)
	return create("UIPadding")({
		PaddingLeft = UDim.new(0, left),
		PaddingRight = UDim.new(0, left),
		PaddingTop = UDim.new(0, top or left),
		PaddingBottom = UDim.new(0, top or left),
	})
end

local function sectionTitle(text: string | () -> string)
	return label({
		Name = "SectionTitle",
		Size = UDim2.new(1, 0, 0, 20),
		Text = text,
		FontFace = FONT_BOLD,
		TextColor3 = ACCENT_COLOR,
		TextXAlignment = Enum.TextXAlignment.Left,
		MaxTextSize = 16,
	})
end

-- Vertical scrolling list under a section title
local function scrollList(name: string, children: { any })
	local props: { [any]: any } = {
		Name = name,
		Position = UDim2.fromOffset(0, 24),
		Size = UDim2.new(1, 0, 1, -24),
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 4,
		ScrollBarImageColor3 = BORDER_COLOR,

		create("UIListLayout")({
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 5),
		}),
		create("UIPadding")({
			PaddingLeft = UDim.new(0, 2),
			PaddingRight = UDim.new(0, 8),
			PaddingTop = UDim.new(0, 2),
		}),
	}
	for _, child in children do
		table.insert(props, child)
	end
	return create("ScrollingFrame")(props)
end

-- Card button that lights up when hovered or `active`
local function card(props: { [any]: any }, active: () -> boolean)
	local hovered = source(false)
	props.AutoButtonColor = false
	props.Text = ""
	props.BackgroundColor3 = function()
		return if active() then SELECTED_COLOR elseif hovered() then CARD_HOVER else CARD_COLOR
	end
	props.MouseEnter = function()
		hovered(true)
	end
	props.MouseLeave = function()
		hovered(false)
	end
	table.insert(props, corner(6))
	table.insert(props, highlight(active))
	return create("TextButton")(props)
end

-- Spinning still of the selected building at the previewed tier
local function preview(selected: () -> BuildingId?, tier: () -> number)
	local camera = Instance.new("Camera")
	camera.FieldOfView = 40
	local current: Model? = nil
	local center = Vector3.zero
	local distance = 20
	local angle = 0

	local viewport = create("ViewportFrame")({
		Name = "viewport",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Color3.new(1, 1, 1),
		Ambient = Color3.fromRGB(170, 170, 170),
		LightColor = Color3.new(1, 1, 1),
		LightDirection = Vector3.new(-1, -2, -1),
		CurrentCamera = camera,

		corner(10),
		stroke(),
		create("UIGradient")({
			Rotation = 90,
			Color = ColorSequence.new(Color3.fromRGB(150, 185, 210), Color3.fromRGB(80, 100, 72)),
		}),
		camera,
	})

	effect(function()
		local id = selected()
		local level = tier()
		if current then
			current:Destroy()
			current = nil
		end
		if not id or not BuildingModels.HasModel(id, level) then
			return
		end
		local model = untrack(function()
			return BuildingModels.Create(id, level)
		end)
		local boxCFrame, size = model:GetBoundingBox()
		center = boxCFrame.Position
		distance = size.Magnitude / (2 * math.tan(math.rad(camera.FieldOfView / 2))) * 0.7
		model.Parent = viewport
		current = model
	end)

	cleanup(RunService.RenderStepped:Connect(function(dt: number)
		angle += dt * 0.35
		local offset = Vector3.new(math.sin(angle), 0.55, math.cos(angle)).Unit * distance
		camera.CFrame = CFrame.lookAt(center + offset, center)
	end))
	cleanup(function()
		if current then
			current:Destroy()
		end
	end)

	return viewport
end

-- Build menu (opened from the hotbar); lists every building by tier (pinned ones on top)
-- with a spinning preview, the cost and what each tier gives. Buildings not unlocked yet are
-- hidden and tiers past the next reachable one only show their requirement (no spoilers).
-- Maxed-out buildings stay listed with the reason. Later the player will order buildings from the Builder instead.
local function BuildMenu(props: Props)
	local open = ColonyStore.BuildOpen
	local selected: vide.Source<BuildingId?> = source(nil :: BuildingId?)
	local tier = source(1)
	local townHallLevel = attributeSource("TownHallLevel")

	local builderHutLevel = function(): number
		local builderHut = ColonyStore.GetBuilding("BuilderHut")
		return if builderHut then builderHut.Level else 0
	end

	local benchLevel = function(): number
		local bench = ColonyStore.GetBuilding("Workshop")
		return if bench then bench.Level else 0
	end

	-- Why a building can't be placed now (nil = it can)
	local function getBlockedReason(id: BuildingId): string?
		if
			not BuildingUnlocks.IsUnlocked(
				id,
				townHallLevel() or 0,
				builderHutLevel(),
				benchLevel()
			)
		then
			return BuildingUnlocks.GetLockReason(id)
		end
		local info = BuildingData[id]
		local buildings = ColonyStore.Buildings()
		if info.Limit == nil and info.LimitPerTier == nil then
			return if ColonyStore.GetBuilding(id) then "Already built" else nil
		end
		if not BuildingUnlocks.IsAtLimit(buildings, id) then
			return nil
		end
		return if info.LimitPerTier
			then `Max {BuildingUnlocks.GetLimit(buildings, id)} - upgrade the Town Hall`
			else "Already built"
	end

	local function isUnlocked(id: BuildingId): boolean
		return BuildingUnlocks.IsUnlocked(id, townHallLevel() or 0, builderHutLevel(), benchLevel())
	end

	-- Highest tier whose details are shown: the levels the colony can reach right now
	local function tierCap(id: BuildingId): number
		if id == "TownHall" then
			return math.clamp(builderHutLevel(), 1, BuildingUnlocks.MAX_LEVEL)
		end
		return math.max(1, BuildingUnlocks.GetMaxLevel(id, townHallLevel() or 0))
	end

	-- Unlocked buildings only (locked ones stay hidden)
	local all = derive(function()
		local ids: { BuildingId } = {}
		for _, info in BuildingData do
			if not info.Components.Teleporter and isUnlocked(info.Id :: BuildingId) then
				table.insert(ids, info.Id :: BuildingId)
			end
		end
		table.sort(ids, function(a: BuildingId, b: BuildingId)
			local infoA, infoB = BuildingData[a], BuildingData[b]
			local orderA, orderB =
				BuildingUnlocks.GetStartOrder(a), BuildingUnlocks.GetStartOrder(b)
			if orderA ~= orderB then
				return orderA < orderB
			end
			if infoA.UnlockLevel ~= infoB.UnlockLevel then
				return infoA.UnlockLevel < infoB.UnlockLevel
			end
			return infoA.Name < infoB.Name
		end)
		return ids
	end)

	-- Opening from the hotbar starts on the first building
	effect(function()
		if open() and not untrack(selected) then
			selected(untrack(all)[1])
		end
	end)

	local hasLocked = derive(function()
		for _, info in BuildingData do
			if not info.Components.Teleporter and not isUnlocked(info.Id :: BuildingId) then
				return true
			end
		end
		return false
	end)

	local visiblePinned = derive(function()
		local list: { BuildingId } = {}
		for _, id in pinned() do
			if isUnlocked(id) then
				table.insert(list, id)
			end
		end
		return list
	end)

	local function togglePin(id: BuildingId)
		local list = table.clone(pinned())
		local index = table.find(list, id)
		if index then
			table.remove(list, index)
		else
			table.insert(list, id)
		end
		pinned(list)
	end

	local function place(id: BuildingId)
		if getBlockedReason(id) then
			return
		end
		open(false)
		props.OnPlace(id)
	end

	local function row(id: BuildingId, index: () -> number)
		local info = BuildingData[id]
		return card({
			Name = id,
			LayoutOrder = index,
			Size = UDim2.new(1, 0, 0, 46),
			Activated = function()
				selected(id)
				tier(1)
			end,

			label({
				Name = "BuildingName",
				Position = UDim2.fromOffset(10, 5),
				Size = UDim2.new(1, -46, 0, 20),
				Text = info.Name,
				FontFace = FONT_BOLD,
				TextColor3 = function()
					return if getBlockedReason(id) then MUTED_COLOR else TEXT_COLOR
				end,
				TextXAlignment = Enum.TextXAlignment.Left,
				MaxTextSize = 17,
			}),
			label({
				Name = "Status",
				Position = UDim2.fromOffset(10, 26),
				Size = UDim2.new(1, -46, 0, 15),
				Text = function()
					return `{tierMark(info.UnlockLevel)}  {getBlockedReason(id) or "Ready to build"}`
				end,
				TextColor3 = MUTED_COLOR,
				TextXAlignment = Enum.TextXAlignment.Left,
				MaxTextSize = 13,
			}),
			create("TextButton")({
				Name = "Pin",
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -6, 0.5, 0),
				Size = UDim2.fromOffset(28, 28),
				BackgroundTransparency = 1,
				FontFace = FONT_BOLD,
				TextSize = 22,
				Text = "★",
				TextColor3 = function()
					return if table.find(pinned(), id)
						then ACCENT_COLOR
						else Color3.fromRGB(90, 80, 70)
				end,
				Activated = function()
					togglePin(id)
				end,
			}),
		}, function()
			return selected() == id
		end)
	end

	local function sidebar()
		return create("Frame")({
			Name = "BuildingList",
			Size = UDim2.new(1 / 3, -5, 1, 0),
			BackgroundColor3 = SIDEBAR_COLOR,

			corner(12),
			padding(10),

			create("Frame")({
				Name = "PinnedBuildHolder",
				Size = UDim2.fromScale(1, 0.3),
				BackgroundTransparency = 1,

				sectionTitle("★  Pinned"),
				scrollList("PinnedBuildings", {
					show(function()
						return #visiblePinned() == 0
					end, function()
						return label({
							Size = UDim2.new(1, 0, 0, 30),
							Text = "Click a building's ★ to pin it here",
							TextColor3 = MUTED_COLOR,
							TextWrapped = true,
							MaxTextSize = 14,
						})
					end),
					values(visiblePinned, row),
				}),
			}),
			create("Frame")({
				Name = "Divider",
				Position = UDim2.new(0, 0, 0.3, 4),
				Size = UDim2.new(1, 0, 0, 1),
				BackgroundColor3 = BORDER_COLOR,
				BorderSizePixel = 0,
			}),
			create("Frame")({
				Name = "BuildingHolder",
				Position = UDim2.new(0, 0, 0.3, 12),
				Size = UDim2.new(1, 0, 0.7, -12),
				BackgroundTransparency = 1,

				sectionTitle(function()
					return `Buildings  <font color="#A59886">(Town Hall level {townHallLevel() or 0})</font>`
				end),
				scrollList("BuildingTypes", {
					values(all, row),
					show(hasLocked, function()
						return label({
							Name = "LockedHint",
							LayoutOrder = 10000,
							Size = UDim2.new(1, 0, 0, 30),
							Text = "🔒  More buildings unlock as your Town Hall grows",
							TextColor3 = MUTED_COLOR,
							TextWrapped = true,
							MaxTextSize = 14,
						})
					end),
				}),
			}),
		})
	end

	local function title()
		return create("Frame")({
			Name = "Title",
			LayoutOrder = 1,
			Size = UDim2.fromScale(1, 0.16),
			BackgroundTransparency = 1,

			label({
				Name = "BuildingName",
				Size = UDim2.new(1, -170, 0.45, 0),
				Text = function()
					local id = selected()
					return if id then BuildingData[id].Name else ""
				end,
				FontFace = FONT_BOLD,
				TextXAlignment = Enum.TextXAlignment.Left,
				MaxTextSize = 30,
			}),
			label({
				Name = "BuildingTier",
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -40, 0, 0),
				Size = UDim2.new(0, 120, 0.3, 0),
				Text = function()
					return tierMark(tier())
				end,
				FontFace = FONT_BOLD,
				TextXAlignment = Enum.TextXAlignment.Right,
				MaxTextSize = 22,
			}),
			label({
				Name = "IsPlayerOnly",
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -40, 0.3, 2),
				Size = UDim2.new(0, 120, 0.16, 0),
				Visible = function()
					local id = selected()
					return id ~= nil and isPlayerOnly(BuildingData[id])
				end,
				Text = "Player Only",
				FontFace = FONT_BOLD,
				TextColor3 = PLAYER_ONLY_COLOR,
				TextXAlignment = Enum.TextXAlignment.Right,
				MaxTextSize = 14,
			}),
			label({
				Name = "Description",
				Position = UDim2.fromScale(0, 0.5),
				Size = UDim2.fromScale(1, 0.5),
				Text = function()
					local id = selected()
					return if id then BuildingData[id].Description else ""
				end,
				TextColor3 = MUTED_COLOR,
				TextWrapped = true,
				TextXAlignment = Enum.TextXAlignment.Left,
				TextYAlignment = Enum.TextYAlignment.Top,
				MaxTextSize = 15,
			}),
		})
	end

	local function buildButton()
		local blocked = function(): string?
			local id = selected()
			return if id then getBlockedReason(id) else "Pick a building"
		end
		return create("TextButton")({
			Name = "BuildButton",
			AnchorPoint = Vector2.new(0.5, 1),
			Position = UDim2.new(0.5, 0, 1, -10),
			Size = UDim2.fromScale(0.36, 0.18),
			ZIndex = 2,
			FontFace = FONT_BOLD,
			TextScaled = true,
			TextColor3 = TEXT_COLOR,
			AutoButtonColor = function()
				return blocked() == nil
			end,
			BackgroundColor3 = function()
				return if blocked() then BLOCKED_COLOR else BUILD_COLOR
			end,
			Text = function()
				return blocked() or (if tier() > 1 then "Build (starts at Tier 1)" else "Build")
			end,
			Activated = function()
				local id = selected()
				if id then
					place(id)
				end
			end,

			corner(8),
			stroke(Color3.fromRGB(20, 18, 14), 2),
			create("UITextSizeConstraint")({ MaxTextSize = 20 }),
			padding(8, 4),
		})
	end

	local cost = derive(function()
		local id = selected()
		local items: { { Item: string, Count: number } } = {}
		if not id then
			return items
		end
		for item, count in BuildingCosts.Get(id, tier()) do
			table.insert(items, { Item = item, Count = count })
		end
		table.sort(items, function(a, b)
			return a.Item < b.Item
		end)
		return items
	end)

	local function requiredItems()
		return create("Frame")({
			Name = "RequiredItems",
			LayoutOrder = 3,
			Size = UDim2.new(1, 0, 0, 54),
			BackgroundTransparency = 1,

			sectionTitle(function()
				return `Required Items  <font color="#A59886">(Tier {tier()})</font>`
			end),
			create("Frame")({
				Name = "Items",
				Position = UDim2.fromOffset(0, 24),
				Size = UDim2.new(1, 0, 0, 28),
				BackgroundTransparency = 1,

				create("UIListLayout")({
					FillDirection = Enum.FillDirection.Horizontal,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 6),
				}),
				show(function()
					return #cost() == 0
				end, function()
					return label({
						Size = UDim2.fromScale(0.5, 1),
						Text = "Free",
						TextColor3 = MUTED_COLOR,
						TextXAlignment = Enum.TextXAlignment.Left,
						MaxTextSize = 15,
					})
				end),
				values(cost, function(entry, index)
					return create("TextLabel")({
						Name = entry.Item,
						LayoutOrder = index,
						AutomaticSize = Enum.AutomaticSize.X,
						Size = UDim2.fromScale(0, 1),
						BackgroundColor3 = CARD_COLOR,
						FontFace = FONT,
						TextSize = 16,
						RichText = true,
						TextColor3 = TEXT_COLOR,
						Text = `<b>{entry.Count}</b>  {itemName(entry.Item)}`,

						corner(6),
						stroke(),
						padding(10, 0),
					})
				end),
			}),
		})
	end

	local tiers = derive(function()
		local id = selected()
		local list: { number } = {}
		if id then
			for level = 1, BuildingUnlocks.GetLevelCap(id) do
				table.insert(list, level)
			end
		end
		return list
	end)

	local function tierRow(level: number, index: () -> number)
		local locked = function(): boolean
			local id = selected()
			return id ~= nil and level > tierCap(id)
		end
		return card({
			Name = `Tier{level}`,
			LayoutOrder = index,
			Size = UDim2.fromScale(1, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			Activated = function()
				if not locked() then
					tier(level)
				end
			end,

			padding(10, 6),
			create("TextLabel")({
				Name = "TextLabel",
				Size = UDim2.fromScale(1, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				FontFace = FONT,
				RichText = true,
				TextWrapped = true,
				TextSize = 16,
				TextColor3 = function()
					return if locked() then MUTED_COLOR else TEXT_COLOR
				end,
				TextXAlignment = Enum.TextXAlignment.Left,
				Text = function()
					local id = selected()
					if not id then
						return ""
					end
					if locked() then
						local need = if id == "TownHall"
							then `Builder's Hut level {level}`
							else `Town Hall level {level - 1}`
						return `{tierMark(level)}   🔒  Locked - needs {need}`
					end
					local lines = getTierLines(BuildingData[id], level)
					return `{tierMark(level)}   {table.concat(
						lines,
						'  <font color="#A59886">•</font>  '
					)}`
				end,
			}),
		}, function()
			return tier() == level
		end)
	end

	local function buildingInfo()
		return create("Frame")({
			Name = "BuildingInfo",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.fromScale(1, 0),
			Size = UDim2.new(2 / 3, -5, 1, 0),
			BackgroundTransparency = 1,

			create("UIListLayout")({
				SortOrder = Enum.SortOrder.LayoutOrder,
				Padding = UDim.new(0, 8),
			}),
			title(),
			create("Frame")({
				Name = "viewportHolder",
				LayoutOrder = 2,
				Size = UDim2.fromScale(1, 0.42),
				BackgroundTransparency = 1,

				preview(selected, tier),
				buildButton(),
			}),
			requiredItems(),
			create("Frame")({
				Name = "TierDifferences",
				LayoutOrder = 4,
				Size = UDim2.new(1, 0, 0.42, -78),
				BackgroundTransparency = 1,

				sectionTitle('Tiers  <font color="#A59886">(click one to preview it)</font>'),
				scrollList("ScrollingFrame", { values(tiers, tierRow) }),
			}),
		})
	end

	-- Shown once the colony is named (the name prompt comes first)
	return show(function()
		return ColonyStore.Loaded() and ColonyStore.Name() ~= nil
	end, function()
		return {
			show(open, function()
				return create("Frame")({
					Name = "BuildingUI",
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					Size = UDim2.fromScale(0.6, 0.6),
					BackgroundColor3 = PANEL_COLOR,
					BackgroundTransparency = 0.02,

					create("UIAspectRatioConstraint")({ AspectRatio = 1.55 }),
					create("UISizeConstraint")({ MinSize = Vector2.new(720, 465) }),
					corner(14),
					stroke(BORDER_COLOR, 2),

					create("Frame")({
						Name = "Content",
						Size = UDim2.fromScale(1, 1),
						BackgroundTransparency = 1,
						padding(10),
						sidebar(),
						buildingInfo(),
					}),

					create("TextButton")({
						Name = "Close",
						AnchorPoint = Vector2.new(1, 0),
						Position = UDim2.new(1, -10, 0, 10),
						Size = UDim2.fromOffset(30, 30),
						ZIndex = 2,
						BackgroundColor3 = Color3.fromRGB(120, 50, 45),
						FontFace = FONT_BOLD,
						TextColor3 = TEXT_COLOR,
						TextSize = 18,
						Text = "X",
						Activated = function()
							open(false)
						end,

						corner(6),
					}),
				})
			end),
		}
	end)
end

return BuildMenu
