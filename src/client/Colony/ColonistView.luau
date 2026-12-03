--!strict

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared

const vide = require(Packages.vide)
const ColonistAnimations = require(Shared.Colonist.ColonistAnimations)
const ColonistData = require(Shared.Colonist.ColonistData)
const ColonistMotion = require(Shared.Colonist.ColonistMotion)
const ColonistOutfits = require(Shared.Colonist.ColonistOutfits)
const ColonistRig = require(Shared.Colonist.ColonistRig)
const ColonistTypes = require(Shared.Colonist.ColonistTypes)
const EquipmentData = require(Shared.Equipment.EquipmentData)
const EquipmentVisuals = require(Shared.Equipment.EquipmentVisuals)
const InventoryTypes = require(Shared.Inventory.InventoryTypes)
const ItemsList = require(Shared.Inventory.ItemsList)
const HairData = require(Shared.Colonist.HairData)
const PlotData = require(Shared.Plot.PlotData)
const RigAnimator = require(Shared.Animation.RigAnimator)
const ColonistStore = require(script.Parent.ColonistStore)
const ColonyStore = require(script.Parent.ColonyStore)
const MineView = require(script.Parent.MineView)

const effect = vide.effect

type Colonist = ColonistTypes.Colonist

-- A blocky R15 rig (ColonistRig, no Humanoid) the client moves by its anchored root and poses
-- with RigAnimator: code-defined clips (ColonistAnimations) and the tools' swing animations
type Rig = {
	Model: Model,
	Root: BasePart,
	Animator: RigAnimator.Animator,
	-- Name tag (BillboardGui sized in studs): name, job underneath, then its status line
	Label: TextLabel,
	JobLabel: TextLabel,
	StatusLabel: TextLabel,
	-- Clicking the colonist talks to it (the conversation has a Stats button)
	Detector: ClickDetector,
	-- Yellow "!" shown while the colonist has a quest
	QuestMarker: BillboardGui,
	-- Equipped tool, for its swing animation while working or fighting
	Tool: EquipmentData.ToolInfo?,
	-- What its job plays for the "Work" action without a tool
	WorkClip: RigAnimator.Clip,
	Scale: number,
	-- The way it is drawn facing, turned towards where it is headed (placeRig)
	Facing: Vector3,
	-- Drawn at least once since it appeared: turns from then on, rather than snapping round
	Placed: boolean,
}

const SKIN_COLORS = {
	Color3.fromRGB(255, 220, 177),
	Color3.fromRGB(229, 184, 143),
	Color3.fromRGB(198, 134, 66),
	Color3.fromRGB(141, 85, 36),
}
const JOB_COLORS: { [string]: Color3 } = {
	Builder = Color3.fromRGB(214, 160, 60),
	Guard = Color3.fromRGB(70, 85, 150),
}
const SHIRT_COLOR = Color3.fromRGB(120, 140, 170)
const PANTS_COLOR = Color3.fromRGB(70, 60, 50)
const CHILD_SCALE = 0.7
-- Studs from the character a colonist can be clicked from; its menus close past this
const CLICK_REACH = 10
-- ClickDetector range: CLICK_REACH decides (from the character, not the camera)
const DETECTOR_DISTANCE = 1000
-- Seconds between checks that the colonist being talked to is still in reach
const REACH_CHECK_INTERVAL = 0.25
const QUEST_COLOR = Color3.fromRGB(255, 205, 40)
-- Name tag size in studs (BillboardGui scale), shrunk with children
const NAME_TAG_SIZE = Vector2.new(4, 1.3)
const JOB_TAG_COLOR = Color3.fromRGB(255, 220, 140)
const STATUS_TAG_COLOR = Color3.fromRGB(200, 200, 200)
-- Colonists further from the camera keep moving but hold their pose
const ANIMATE_RANGE = 200
-- Walk cycle rate per stud/second of speed (ColonistAnimations.Walk matches WALK_SPEED)
const WALK_RATE = 1 / ColonistData.WALK_SPEED
-- Faster than this is a run (Guards, Couriers)
const RUN_SPEED = ColonistData.WALK_SPEED * 1.25
-- Turning to a new heading: closes this share of the angle left each second (easing in to
-- it), no faster than TURN_SPEED radians a second
const TURN_RATE = 12
const TURN_SPEED = math.rad(540)
-- Actions done with the equipped tool's swing (else a hand-made clip)
const TOOL_ACTIONS: { [string]: true } = { Work = true, Build = true, Attack = true, Mine = true }
-- Played over the idle while standing ("Work" is the rig's WorkClip; "Sleep" lies down instead)
const ACTION_CLIPS: { [string]: RigAnimator.Clip } = {
	Build = ColonistAnimations.Hammer,
	Mine = ColonistAnimations.Till,
	Eat = ColonistAnimations.Eat,
	Mourn = ColonistAnimations.Mourn,
	Attack = ColonistAnimations.Strike,
	Talk = ColonistAnimations.Talk,
	Wait = ColonistAnimations.Wait,
	Carry = ColonistAnimations.Carry,
	Jump = ColonistAnimations.Jump,
}
const TOOL_IDLE = EquipmentData.ANIMATIONS.Idle
-- A standing rig laid face up, its head where its front was
const LIE_ON_BACK = CFrame.Angles(0, math.pi, 0) * CFrame.Angles(math.pi / 2, 0, 0)

const ColonistView = {}

local started = false

-- Horizontal studs from the local character to `position`, or nil without a character
local function getCharacterDistance(position: Vector3): number?
	local character = Players.LocalPlayer.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	if not root or not root:IsA("BasePart") then
		return nil
	end
	local offset = position - root.Position
	return Vector2.new(offset.X, offset.Z).Magnitude
end

-- Armor (BodyPart + Offset) and the job tool (in the right hand) from
-- ReplicatedStorage.Assets.Equipment; missing models show nothing
local function dressRig(model: Model, colonist: Colonist): EquipmentData.ToolInfo?
	const items: { InventoryTypes.ItemStack } = if colonist.Equipment
		then colonist.Equipment.Items
		else {}
	local armor: { string } = {}
	local toolInfo: EquipmentData.ToolInfo? = nil
	for _, stack in items do
		local itemType = ItemsList.GetItemName(stack.UniqueID)
		if not itemType then
			continue
		end
		local tool = EquipmentData.GetTool(itemType)
		if tool then
			-- Swung even without a model
			toolInfo = tool
			EquipmentVisuals.HoldTool(model, itemType)
		else
			table.insert(armor, itemType)
		end
	end
	EquipmentVisuals.DressCharacter(model, armor)
	return toolInfo
end

local function addHair(colonist: Colonist, model: Model, head: BasePart)
	local style = HairData.GetStyle(colonist.HairStyle)
	local hairColor = HairData.GetColor(colonist.HairColor)
	if not (style and hairColor) then
		return
	end
	for i, block in style.Blocks do
		if not ColonistOutfits.ShowsHair(colonist.Job, block.Offset, block.Size) then
			continue
		end
		local hair = Instance.new("Part")
		hair.Name = `Hair{i}`
		hair.Size = block.Size
		hair.Color = hairColor.Color
		hair.Material = Enum.Material.SmoothPlastic
		hair.CastShadow = false
		hair.Massless = true
		hair.CanCollide = false
		hair.CanQuery = false
		hair.CanTouch = false
		hair.TopSurface = Enum.SurfaceType.Smooth
		hair.BottomSurface = Enum.SurfaceType.Smooth
		hair.CFrame = head.CFrame * CFrame.new(block.Offset)
		local weld = Instance.new("WeldConstraint")
		weld.Part0 = head
		weld.Part1 = hair
		weld.Parent = hair
		hair.Parent = model
	end
end

local function createRig(colonist: Colonist, folder: Folder): Rig?
	local scale = if colonist.Age == "Child" then CHILD_SCALE else 1
	local model, parts = ColonistRig.Build(colonist.Name, {
		Skin = SKIN_COLORS[(colonist.Id % #SKIN_COLORS) + 1],
		Shirt = JOB_COLORS[colonist.Job or ""] or SHIRT_COLOR,
		Pants = PANTS_COLOR,
	})
	model:SetAttribute("ColonistId", colonist.Id)
	local head = parts.Head
	addHair(colonist, model, head)
	ColonistOutfits.Dress(model, colonist.Job)
	local tool = dressRig(model, colonist)
	if scale ~= 1 then
		model:ScaleTo(scale)
	end
	-- Looped clips start at different points, so colonists don't move in step
	local animator = RigAnimator.Bind(model, false, colonist.Id * 1.7)
	if not animator then
		model:Destroy()
		return nil
	end

	local rig: Rig = {
		Model = model,
		Root = parts.HumanoidRootPart,
		Animator = animator,
		Label = Instance.new("TextLabel"),
		JobLabel = Instance.new("TextLabel"),
		StatusLabel = Instance.new("TextLabel"),
		Detector = Instance.new("ClickDetector"),
		QuestMarker = Instance.new("BillboardGui"),
		Tool = tool,
		WorkClip = ColonistAnimations.GetWorkClip(colonist.Job),
		Scale = scale,
		Facing = Vector3.new(0, 0, -1),
		Placed = false,
	}

	-- Scale size is in studs, so the tag shrinks with distance like the rig does
	local billboard = Instance.new("BillboardGui")
	billboard.Name = "NameTag"
	billboard.Size = UDim2.fromScale(NAME_TAG_SIZE.X * scale, NAME_TAG_SIZE.Y * scale)
	billboard.StudsOffsetWorldSpace = Vector3.new(0, 2.6 * scale, 0)
	billboard.MaxDistance = 60
	billboard.AlwaysOnTop = false
	billboard.LightInfluence = 0
	billboard.Adornee = head
	billboard.Parent = head
	local function tagLine(
		label: TextLabel,
		top: number,
		height: number,
		color: Color3,
		font: Enum.Font
	)
		label.Position = UDim2.fromScale(0, top)
		label.Size = UDim2.fromScale(1, height)
		label.BackgroundTransparency = 1
		label.TextScaled = true
		label.TextColor3 = color
		label.TextStrokeTransparency = 0.4
		label.Font = font
		label.Parent = billboard
	end
	tagLine(rig.Label, 0, 0.42, Color3.new(1, 1, 1), Enum.Font.GothamBold)
	tagLine(rig.JobLabel, 0.42, 0.3, JOB_TAG_COLOR, Enum.Font.GothamMedium)
	tagLine(rig.StatusLabel, 0.74, 0.26, STATUS_TAG_COLOR, Enum.Font.Gotham)
	rig.Label.Text = colonist.Name
	rig.JobLabel.Text = colonist.Job or "Unemployed"

	local marker = rig.QuestMarker
	marker.Name = "QuestMarker"
	marker.Size = UDim2.fromOffset(40, 50)
	marker.StudsOffsetWorldSpace = Vector3.new(0, 4.2 * scale, 0)
	marker.MaxDistance = 120
	marker.Enabled = colonist.Quest ~= nil
	marker.Adornee = head
	marker.Parent = head
	local mark = Instance.new("TextLabel")
	mark.Size = UDim2.fromScale(1, 1)
	mark.BackgroundTransparency = 1
	mark.Text = "!"
	mark.TextScaled = true
	mark.Font = Enum.Font.GothamBlack
	mark.TextColor3 = QUEST_COLOR
	mark.TextStrokeTransparency = 0
	mark.TextStrokeColor3 = Color3.fromRGB(60, 40, 0)
	mark.Parent = marker

	local detector = rig.Detector
	detector.MaxActivationDistance = DETECTOR_DISTANCE
	detector.Parent = model
	local id = colonist.Id
	detector.MouseClick:Connect(function()
		if ColonyStore.Placing() then
			return
		end
		local distance = getCharacterDistance(rig.Root.Position)
		if not distance then
			return
		elseif distance > CLICK_REACH then
			ColonyStore.Notify(`Walk closer to {colonist.Name}`)
			return
		end
		ColonistStore.Talk(id)
	end)

	model.Parent = folder
	return rig
end

local function gearKey(colonist: Colonist): string
	local list = {}
	const items: { InventoryTypes.ItemStack } = if colonist.Equipment
		then colonist.Equipment.Items
		else {}
	for _, stack in items do
		table.insert(list, `{stack.Slot}={stack.UniqueID}`)
	end
	table.sort(list)
	return table.concat(list, ",")
end

-- `from` turned about the Y axis towards `to` (both unit XZ) for dt seconds
local function turnToward(from: Vector3, to: Vector3, dt: number): Vector3
	local angle = math.atan2(from.X * to.Z - from.Z * to.X, from.X * to.X + from.Z * to.Z)
	local step = math.min(math.abs(angle) * (1 - math.exp(-TURN_RATE * dt)), TURN_SPEED * dt)
	if math.abs(angle) - step < 0.001 then
		return to
	end
	step *= math.sign(angle)
	local cos, sin = math.cos(step), math.sin(step)
	return Vector3.new(from.X * cos - from.Z * sin, 0, from.X * sin + from.Z * cos)
end

-- The root's CFrame for this moment, and whether it is walking / riding
local function placeRig(
	rig: Rig,
	motion: ColonistTypes.Motion,
	now: number,
	dt: number,
	rider: CFrame?,
	ride: string?
): (CFrame, boolean, boolean)
	local position, heading, finished = ColonistMotion.Evaluate(motion, now)
	local s = rig.Scale
	-- Climbing in or out of a mine cart (MineView) walks too
	local walking = (not finished and motion.Speed > 0) or ride == "Board" or ride == "Leave"
	local riding = ride == "Down" or ride == "Up"
	local world = PlotData.SURFACE * position
	if motion.Action == "Sleep" and not walking and not riding then
		-- Lie on its back in its Bed attachment (head toward its LookVector), else on the ground
		-- by the door
		local bed = if motion.Pose
			then PlotData.SURFACE * motion.Pose
			else CFrame.lookAt(world, world + rig.Facing)
		return bed * CFrame.new(0, 0.5 * s, 0) * LIE_ON_BACK, false, false
	end
	if motion.Action == "Talk" and not walking and not riding then
		-- Turns to the player it is talking with
		local character = Players.LocalPlayer.Character
		local root = if character then character.PrimaryPart else nil
		local toward = if root then (root.Position - world) * Vector3.new(1, 0, 1) else Vector3.zero
		if toward.Magnitude > 0.5 then
			heading = toward.Unit
		end
	end
	if heading.Magnitude > 0.01 then
		rig.Facing = if rig.Placed then turnToward(rig.Facing, heading, dt) else heading
	end
	rig.Placed = true
	-- On a mine trip (MineView): walking to the cart or riding in it
	local base = rider or CFrame.lookAt(world, world + rig.Facing)
	return base * CFrame.new(0, ColonistRig.ROOT_HEIGHT * s, 0), walking, riding
end

-- Picks the clips for what the colonist is doing (RigAnimator crossfades between them)
local function animateRig(
	rig: Rig,
	motion: ColonistTypes.Motion,
	now: number,
	walking: boolean,
	riding: boolean
)
	local animator = rig.Animator
	local action = motion.Action
	local tool = rig.Tool
	local base: RigAnimator.Clip? = nil
	local actionClip: RigAnimator.Clip? = nil
	local actionSpeed = 1
	if riding then
		base, actionClip = ColonistAnimations.Idle, ColonistAnimations.Ride
	elseif walking then
		base = if motion.Speed > RUN_SPEED then ColonistAnimations.Run else ColonistAnimations.Walk
	elseif action == "Sleep" then
		base = ColonistAnimations.Sleep
	else
		base = ColonistAnimations.Idle
		local swing = if tool and TOOL_ACTIONS[action]
			then RigAnimator.GetClip(tool.Animation)
			else nil
		if swing and tool then
			actionClip, actionSpeed = swing, tool.Speed
		elseif action == "Work" then
			actionClip = rig.WorkClip
		else
			-- With nothing else to do, a tool is held at the ready
			actionClip = ACTION_CLIPS[action]
				or (if tool then RigAnimator.GetClip(TOOL_IDLE) else nil)
		end
	end

	-- Strides match the ground covered: shorter legs (children) step faster, a run's go further
	local baseSpeed = 1
	if base == ColonistAnimations.Walk then
		baseSpeed = math.clamp(motion.Speed * WALK_RATE / rig.Scale, 0.5, 2)
	elseif base == ColonistAnimations.Run then
		local stride = ColonistAnimations.RUN_STRIDE * rig.Scale
		baseSpeed = math.clamp(motion.Speed * WALK_RATE / stride, 0.5, 2)
	end
	RigAnimator.Play(animator, "Base", base, now, baseSpeed)
	-- Tool swings are one-shots, repeated while the work goes on
	local again = actionClip ~= nil
		and animator.Action.Clip == actionClip
		and not actionClip.Looped
		and not RigAnimator.IsPlaying(animator, "Action", now)
	RigAnimator.Play(
		animator,
		"Action",
		actionClip,
		now,
		actionSpeed,
		again,
		if again then 0.05 else nil
	)
	RigAnimator.Step(animator, now)
end

function ColonistView.Start()
	if started then
		return
	end
	started = true

	local folder = Instance.new("Folder")
	folder.Name = "MyColonists"
	folder.Parent = workspace

	local rigs: { [number]: Rig } = {}
	-- Rebuilt when age, job, hair or gear changes (size, shirt colour, haircut, armor)
	local looks: { [number]: string } = {}

	vide.root(function()
		effect(function()
			local alive: { [number]: boolean } = {}
			for _, colonist in ColonistStore.Colonists() do
				alive[colonist.Id] = true
				local look =
					`{colonist.Age}:{colonist.Job or ""}:{colonist.HairStyle}:{colonist.HairColor}:{gearKey(
						colonist
					)}`
				local rig = rigs[colonist.Id]
				if rig and looks[colonist.Id] ~= look then
					rig.Model:Destroy()
					rigs[colonist.Id] = nil
				end
				if not rigs[colonist.Id] then
					local newRig = createRig(colonist, folder)
					if newRig then
						rigs[colonist.Id] = newRig
						looks[colonist.Id] = look
					end
				end
			end
			for id, rig in rigs do
				if not alive[id] then
					rig.Model:Destroy()
					rigs[id] = nil
					looks[id] = nil
					ColonistStore.Motions[id] = nil
				end
			end
		end)

		effect(function()
			local status = ColonistStore.Status()
			for _, colonist in ColonistStore.Colonists() do
				local rig = rigs[colonist.Id]
				if rig then
					rig.QuestMarker.Enabled = colonist.Quest ~= nil
					local line = status[tostring(colonist.Id)]
					rig.Label.Text = colonist.Name
					rig.JobLabel.Text = colonist.Job or "Unemployed"
					rig.StatusLabel.Text = line or ""
				end
			end
		end)
	end)

	-- Walking away from the colonist being talked to (or whose stats are open) closes it
	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt: number)
		elapsed += dt
		if elapsed < REACH_CHECK_INTERVAL then
			return
		end
		elapsed = 0
		local dialogue = ColonistStore.Dialogue()
		local talkingId = dialogue and dialogue.Id
		local selectedId = ColonistStore.SelectedId()
		for _, id in { talkingId, selectedId } do
			local rig = rigs[id :: number]
			local distance = rig and rig.Model.Parent and getCharacterDistance(rig.Root.Position)
			if rig and distance and distance <= CLICK_REACH then
				continue
			end
			if id == talkingId then
				ColonistStore.EndTalk()
			end
			if id == selectedId then
				ColonistStore.SelectedId(nil)
			end
		end
	end)

	-- Reused every frame
	local roots: { BasePart } = {}
	local cframes: { CFrame } = {}
	RunService.RenderStepped:Connect(function(dt: number)
		local now = workspace:GetServerTimeNow()
		local camera = workspace.CurrentCamera
		local eye = if camera then camera.CFrame.Position else Vector3.zero
		table.clear(roots)
		table.clear(cframes)
		for id, rig in rigs do
			local motion = ColonistStore.Motions[id]
			-- Down in the mine (MineView) is out of sight too
			local underground, rider, ride = false, nil, nil
			if motion then
				underground, rider, ride =
					MineView.GetRider(id, motion, ColonistMotion.Evaluate(motion, now), now)
			end
			-- No motion yet: still on board its carriage (CarriageView), so not in the world
			local visible = motion ~= nil and not underground
			local parent = if visible then folder else nil
			if rig.Model.Parent ~= parent then
				rig.Model.Parent = parent
			end
			if not (motion and visible) then
				rig.Placed = false
				continue
			end
			local cframe, walking, riding = placeRig(rig, motion, now, dt, rider, ride)
			table.insert(roots, rig.Root)
			table.insert(cframes, cframe)
			if (cframe.Position - eye).Magnitude < ANIMATE_RANGE then
				animateRig(rig, motion, now, walking, riding)
			end
		end
		if #roots > 0 then
			workspace:BulkMoveTo(roots, cframes, Enum.BulkMoveMode.FireCFrameChanged)
		end
	end)
end

return ColonistView
