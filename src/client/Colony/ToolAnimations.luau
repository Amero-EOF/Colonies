--!strict

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared

const Net = require(Packages.Net)
const EquipmentData = require(Shared.Equipment.EquipmentData)
const RigAnimator = require(Shared.Animation.RigAnimator)

-- Players holding crafted tools: Equip then a looping ToolIdle while held, and the tool's swing
-- (SwingPickaxe, SwingAxe, SwingScythe, SwordSlash) on every click. Played with RigAnimator
-- (Crunchyroll, no uploaded animations) over the joints those clips pose, so the Animate script
-- keeps the legs and takes the arms back once the tool is put away. Motor6D.Transform doesn't
-- replicate, so every client animates every R15 character it sees: the local player's clicks
-- directly, other players' swings from the server's "ToolSwing" (ToolController). R6
-- characters and missing animation assets just play nothing.
const ToolAnimations = {}

const ANIMATIONS = EquipmentData.ANIMATIONS
const FADE = 0.2
-- Other players' swings play within this distance of the camera (ColonistView's ANIMATE_RANGE)
const ANIMATE_RANGE = 200
const MAX_SWING_SPEED = 10

type Holder = {
	Animator: RigAnimator.Animator,
	Tool: Tool?,
}

local started = false
const holders: { [Model]: Holder } = {}

local function onTool(character: Model, holder: Holder, tool: Tool, isLocal: boolean)
	local itemType = tool:GetAttribute("ItemType")
	local info = if typeof(itemType) == "string" then EquipmentData.GetTool(itemType) else nil
	if not info then
		return
	end
	holder.Tool = tool
	local animator = holder.Animator
	local now = os.clock()
	RigAnimator.Play(animator, "Base", RigAnimator.GetClip(ANIMATIONS.Idle), now, 1, true, FADE)
	RigAnimator.Play(animator, "Action", RigAnimator.GetClip(ANIMATIONS.Equip), now, 1, true, FADE)
	local activated: RBXScriptConnection? = nil
	if isLocal then
		activated = tool.Activated:Connect(function()
			-- Faster tools swing faster
			RigAnimator.Play(
				animator,
				"Action",
				RigAnimator.GetClip(info.Animation),
				os.clock(),
				info.Speed,
				true,
				0.05
			)
		end)
	end
	local removed: RBXScriptConnection? = nil
	removed = tool.AncestryChanged:Connect(function()
		if tool.Parent == character then
			return
		end
		if activated then
			activated:Disconnect()
		end
		if removed then
			removed:Disconnect()
		end
		if holder.Tool == tool then
			holder.Tool = nil
			local later = os.clock()
			RigAnimator.Play(animator, "Base", nil, later, 1, false, FADE)
			RigAnimator.Play(animator, "Action", nil, later, 1, false, FADE)
		end
	end)
end

-- Plays the held tool's Equip/ToolIdle from now on (again after the character streams back in)
local function bind(character: Model, isLocal: boolean)
	if holders[character] then
		return
	end
	local animator = RigAnimator.Bind(character, true)
	if not animator then
		return
	end
	local holder: Holder = { Animator = animator, Tool = nil }
	holders[character] = holder
	for _, child in character:GetChildren() do
		if child:IsA("Tool") then
			onTool(character, holder, child, isLocal)
		end
	end
end

local function onCharacter(character: Model, isLocal: boolean)
	-- The joints exist once the character is assembled
	if not character:WaitForChild("LowerTorso", 10) or not character:IsDescendantOf(workspace) then
		return
	end
	bind(character, isLocal)
	character.ChildAdded:Connect(function(child)
		local holder = holders[character]
		if holder and child:IsA("Tool") then
			onTool(character, holder, child, isLocal)
		end
	end)
	-- With StreamingEnabled other players' characters leave and come back
	character.AncestryChanged:Connect(function()
		if not character:IsDescendantOf(workspace) then
			holders[character] = nil
		elseif character:FindFirstChild("LowerTorso") then
			bind(character, isLocal)
		end
	end)
end

-- Another player's swing (the server picked the clip and speed from their held tool); nil
-- character when it isn't streamed in here
local function onRemoteSwing(character: unknown, clipName: unknown, speed: unknown)
	if
		typeof(character) ~= "Instance"
		or typeof(clipName) ~= "string"
		or typeof(speed) ~= "number"
		or speed ~= speed
	then
		return
	end
	local holder = holders[character :: Model]
	local camera = workspace.CurrentCamera
	if not holder or not holder.Tool or not camera or not (character :: Model).PrimaryPart then
		return
	end
	local root = (character :: Model).PrimaryPart :: BasePart
	if (root.Position - camera.CFrame.Position).Magnitude > ANIMATE_RANGE then
		return
	end
	local clip = RigAnimator.GetClip(clipName)
	if not clip then
		return
	end
	RigAnimator.Play(
		holder.Animator,
		"Action",
		clip,
		os.clock(),
		math.clamp(speed, 0.1, MAX_SWING_SPEED),
		true,
		0.05
	)
end

local function onPlayer(player: Player)
	local isLocal = player == Players.LocalPlayer
	player.CharacterAdded:Connect(function(character)
		onCharacter(character, isLocal)
	end)
	if player.Character then
		task.spawn(onCharacter, player.Character, isLocal)
	end
end

function ToolAnimations.Start()
	if started then
		return
	end
	started = true
	Net:Connect("ToolSwing", onRemoteSwing)
	Players.PlayerAdded:Connect(onPlayer)
	for _, player in Players:GetPlayers() do
		onPlayer(player)
	end
	-- After the Animator's step (PreAnimation), so these joints end up ours
	RunService.PreSimulation:Connect(function()
		local now = os.clock()
		for _, holder in holders do
			RigAnimator.Step(holder.Animator, now)
		end
	end)
end

return ToolAnimations
