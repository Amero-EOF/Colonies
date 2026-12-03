--!strict

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const ServerStorage = game:GetService("ServerStorage")

const Net = require(ReplicatedStorage.Packages.Net)
const InventoryTypes = require(ReplicatedStorage.Shared.Inventory.InventoryTypes)
const ItemsList = require(ReplicatedStorage.Shared.Inventory.ItemsList)
const EquipmentData = require(ReplicatedStorage.Shared.Equipment.EquipmentData)
const EquipmentVisuals = require(ReplicatedStorage.Shared.Equipment.EquipmentVisuals)
const RaidData = require(ReplicatedStorage.Shared.Raid.RaidData)
const Bag = require(script.Parent.Parent.Inventory.Components.Bag)

type BagData = InventoryTypes.Bag

const HANDLE_COLOR = Color3.fromRGB(105, 64, 40)
const HEAD_COLOR = Color3.fromRGB(150, 150, 150)
const SCROLL_COLOR = Color3.fromRGB(236, 222, 180)
-- Attribute on Tools made from inventory items (the client finds the held Work Scroll by it)
const ITEM_ATTRIBUTE = "ItemType"
-- Other clients only animate swings this close to the swinger (their own cut-off is 200 studs
-- from the camera, ColonistView's ANIMATE_RANGE)
const SWING_BROADCAST_RANGE = 250

const ToolController = {}

local started = false

-- Holdable item types each player's backpack holds, from the last SyncItems
const heldItems: { [Player]: { [string]: boolean } } = {}
-- os.clock() of each player's last broadcast swing
const lastSwing: { [Player]: number } = {}

local function weld(part0: BasePart, part1: BasePart)
	local constraint = Instance.new("WeldConstraint")
	constraint.Part0 = part0
	constraint.Part1 = part1
	constraint.Parent = part0
end

local function addPart(tool: Tool, name: string, size: Vector3, color: Color3, cframe: CFrame): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.CanCollide = false
	part.Massless = name ~= "Handle"
	part.CFrame = cframe
	part.Parent = tool
	return part
end

-- A crafted tool was clicked (Tool.Activated replicates to the server): tells the other nearby
-- clients to play its swing, which the swinger's client (ToolAnimations) already plays. The clip
-- and speed come from the tool's EquipmentData, never the client, and swings are capped at the
-- raid attack cooldown (shortened by the tool's speed, as AttackRaider does for swords).
local function onSwing(tool: Tool, info: EquipmentData.ToolInfo)
	local character = tool.Parent
	local player = if character then Players:GetPlayerFromCharacter(character) else nil
	if not player or not character or player.Character ~= character then
		return
	end
	local humanoid = character:FindFirstChildOfClass("Humanoid")
	local root = character:FindFirstChild("HumanoidRootPart")
	if not humanoid or humanoid.Health <= 0 or not root or not root:IsA("BasePart") then
		return
	end
	local now = os.clock()
	local last = lastSwing[player]
	local cooldown = RaidData.PLAYER_ATTACK_COOLDOWN / info.Speed
	if last and now - last < cooldown - RaidData.ATTACK_COOLDOWN_TOLERANCE then
		return
	end
	lastSwing[player] = now

	local remote = Net:RemoteEvent("ToolSwing")
	local position = root.Position
	for _, other in Players:GetPlayers() do
		local otherCharacter = other.Character
		local otherRoot = otherCharacter and otherCharacter:FindFirstChild("HumanoidRootPart")
		if
			other ~= player
			and otherRoot
			and otherRoot:IsA("BasePart")
			and (otherRoot.Position - position).Magnitude < SWING_BROADCAST_RANGE
		then
			remote:FireClient(other, character, info.Animation, info.Speed)
		end
	end
end

-- Clone of ServerStorage.Tools.<ItemType>, or a placeholder look (shovel or rolled scroll)
local function createItemTool(itemType: string, name: string): Tool
	local folder = ServerStorage:FindFirstChild("Tools")
	local template = folder and folder:FindFirstChild(itemType)

	local tool: Tool
	-- Crafted tools use their model from ReplicatedStorage.Assets.Equipment when there is one
	local equipment = EquipmentData.GetTool(itemType)
	local built = if equipment then EquipmentVisuals.BuildTool(itemType, name) else nil
	if built then
		tool = built
	elseif template and template:IsA("Tool") then
		tool = template:Clone()
	else
		tool = Instance.new("Tool")
		if itemType == "WorkScroll" then
			-- Rolled paper with wooden ends; the cylinder's axis is its X
			local handle = addPart(
				tool,
				"Handle",
				Vector3.new(1.6, 0.5, 0.5),
				SCROLL_COLOR,
				CFrame.Angles(0, 0, math.pi / 2)
			)
			handle.Shape = Enum.PartType.Cylinder
			for _, side in { -1, 1 } do
				local rod = addPart(
					tool,
					"Rod",
					Vector3.new(0.2, 0.6, 0.6),
					HANDLE_COLOR,
					handle.CFrame * CFrame.new(side * 0.85, 0, 0)
				)
				rod.Shape = Enum.PartType.Cylinder
				weld(handle, rod)
			end
		elseif itemType == "ItemCompass" then
			-- Flat brass disc with a red needle on its face
			local handle = addPart(
				tool,
				"Handle",
				Vector3.new(0.2, 1, 1),
				HEAD_COLOR,
				CFrame.Angles(0, 0, math.pi / 2)
			)
			handle.Shape = Enum.PartType.Cylinder
			local needle = addPart(
				tool,
				"Needle",
				Vector3.new(0.1, 0.05, 0.8),
				Color3.fromRGB(200, 50, 40),
				handle.CFrame * CFrame.new(0.12, 0, 0)
			)
			weld(handle, needle)
		elseif itemType == "Sword" or (equipment and equipment.Kind == "Sword") then
			-- Short grip, a crossguard and a long blade above it
			local handle =
				addPart(tool, "Handle", Vector3.new(0.3, 1.2, 0.3), HANDLE_COLOR, CFrame.new())
			local guard = addPart(
				tool,
				"Guard",
				Vector3.new(0.3, 0.25, 1.3),
				HEAD_COLOR,
				handle.CFrame * CFrame.new(0, 0.7, 0)
			)
			local blade = addPart(
				tool,
				"Blade",
				Vector3.new(0.15, 3.2, 0.5),
				HEAD_COLOR,
				handle.CFrame * CFrame.new(0, 2.4, 0)
			)
			weld(handle, guard)
			weld(handle, blade)
		else
			-- Long wooden shaft with a flat metal blade
			local handle =
				addPart(tool, "Handle", Vector3.new(0.3, 4, 0.3), HANDLE_COLOR, CFrame.new())
			local blade = addPart(
				tool,
				"Blade",
				Vector3.new(1.1, 1.3, 0.15),
				HEAD_COLOR,
				handle.CFrame * CFrame.new(0, -2.5, 0)
			)
			weld(handle, blade)
		end
	end

	tool.Name = name
	tool.CanBeDropped = false
	tool:SetAttribute(ITEM_ATTRIBUTE, itemType)
	if equipment then
		tool.Activated:Connect(function()
			onSwing(tool, equipment)
		end)
	end

	return tool
end

-- Item Tools the player has, in the hotbar or equipped, by item type
local function getItemTools(player: Player): { [string]: Tool }
	local tools: { [string]: Tool } = {}
	local containers: { Instance } = {}
	local backpack = player:FindFirstChildOfClass("Backpack")
	if backpack then
		table.insert(containers, backpack)
	end
	if player.Character then
		table.insert(containers, player.Character)
	end
	for _, container in containers do
		for _, child in container:GetChildren() do
			local itemType = child:GetAttribute(ITEM_ATTRIBUTE)
			if child:IsA("Tool") and typeof(itemType) == "string" then
				if tools[itemType] then
					child:Destroy()
				else
					tools[itemType] = child
				end
			end
		end
	end
	return tools
end

-- Adds a Tool for every held item type the player owns and removes the rest
local function applyHeldItems(player: Player)
	local backpack = player:FindFirstChildOfClass("Backpack")
	local owned: { [string]: boolean } = heldItems[player] or {}
	local tools = getItemTools(player)

	for itemType, tool in tools do
		if not owned[itemType] then
			tool:Destroy()
		end
	end
	if not backpack then
		return
	end
	for itemType in owned do
		if not tools[itemType] then
			local id = ItemsList.GetItemId(itemType)
			local name = (id and ItemsList.GetDisplayName(id)) or itemType
			createItemTool(itemType, name).Parent = backpack
		end
	end
end

-- Holds an item Tool (parents it to the character) or puts it away; nil puts any away. The
-- hotbar is hidden, so this is the only way Tools reach the hand
local function hold(player: Player, itemType: string?)
	local character = player.Character
	local humanoid = character and character:FindFirstChildOfClass("Humanoid")
	if not humanoid then
		return
	end
	humanoid:UnequipTools()
	local tool = if itemType then getItemTools(player)[itemType] else nil
	if tool then
		humanoid:EquipTool(tool)
	end
end

-- The sword worn in the equipment slot, held whenever nothing else is
local function swordOf(player: Player): string?
	const owned: { [string]: boolean } = heldItems[player] or {}
	for itemType in owned do
		local info = EquipmentData.GetTool(itemType)
		if info and info.Kind == "Sword" then
			return itemType
		end
	end
	return nil
end

local function onPlayerAdded(player: Player)
	player.CharacterAdded:Connect(function()
		applyHeldItems(player)
		local sword = swordOf(player)
		if sword then
			task.defer(hold, player, sword)
		end
	end)

	if player.Character then
		applyHeldItems(player)
	end
end

-- One hotbar Tool per holdable item type (Landscaping Shovel, Work Scroll...) in the
-- player's backpack bag; called whenever the colony state is synced
-- Item Tools follow what the player owns: the sword in the equipment slot, plus holdable
-- non-equipment items (Work Scroll, Item Compass, shovel) in the backpack. Gathering tools
-- and fishing rods stay plain inventory items
function ToolController.SyncItems(player: Player, backpack: BagData?, equipment: BagData?)
	local owned: { [string]: boolean } = {}
	if backpack then
		for _, stack in backpack.Items do
			local itemType = ItemsList.GetItemName(stack.UniqueID)
			if
				itemType
				and ItemsList.IsHoldable(stack.UniqueID)
				and not EquipmentData.GetTool(itemType)
			then
				owned[itemType] = true
			end
		end
	end
	local swordStack = if equipment then Bag.GetStack(equipment, EquipmentData.TOOL_SLOT) else nil
	local sword = if swordStack then ItemsList.GetItemName(swordStack.UniqueID) else nil
	const swordInfo = EquipmentData.GetTool(sword)
	if sword and swordInfo and swordInfo.Kind == "Sword" then
		owned[sword] = true
	end
	heldItems[player] = owned
	applyHeldItems(player)

	local character = player.Character
	local current = character and character:FindFirstChildOfClass("Tool")
	if not current and sword and owned[sword] then
		hold(player, sword)
	end
end

-- Double-clicking a holdable in the backpack: hold it, or put it back (the sword returns)
local function onToggleHeld(player: Player, itemType: unknown)
	const owned: { [string]: boolean } = heldItems[player] or {}
	if typeof(itemType) ~= "string" or not owned[itemType] then
		return
	end
	local character = player.Character
	local current = character and character:FindFirstChildOfClass("Tool")
	if current and current:GetAttribute("ItemType") == itemType then
		local sword = swordOf(player)
		hold(player, if sword ~= itemType then sword else nil)
	else
		hold(player, itemType)
	end
end

function ToolController.Start()
	if started then
		return
	end
	started = true

	Net:RemoteEvent("ToolSwing")
	Net:Connect("ToggleHeld", onToggleHeld)
	Players.PlayerAdded:Connect(onPlayerAdded)
	Players.PlayerRemoving:Connect(function(player)
		heldItems[player] = nil
		lastSwing[player] = nil
	end)
	for _, player in Players:GetPlayers() do
		task.spawn(onPlayerAdded, player)
	end
end

return ToolController
