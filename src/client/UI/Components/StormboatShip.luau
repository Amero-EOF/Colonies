--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared

const vide = require(Packages.vide)
const StormboatData = require(Shared.Merchant.StormboatData)
const ColonyStore = require(script.Parent.Parent.Parent.Colony.ColonyStore)
const StormboatFx = require(script.Parent.Parent.Parent.Colony.StormboatFx)

const cleanup = vide.cleanup
const derive = vide.derive
const effect = vide.effect

type Props = {
	-- Opens (true) or closes (false) the shop; closes when the player walks away
	OnTrade: (open: boolean) -> (),
}

const HULL_COLOR = Color3.fromRGB(110, 75, 45)
const DECK_COLOR = Color3.fromRGB(160, 120, 75)
const BALLOON_COLOR = Color3.fromRGB(70, 80, 120)
const METAL_COLOR = Color3.fromRGB(150, 150, 160)
-- Propeller turns per second, and the bob's height (studs) and speed. The bob only plays in the
-- air (scaled by how far away the ship is): once landed the hull and its walkable Colliders stay
-- put, because anchored parts moved by PivotTo don't carry the players standing on them.
const PROPELLER_SPEED = 2.5
const BOB_HEIGHT = 0.6
const BOB_SPEED = 1.1
-- Fly-in/out comes from behind as well as above (fraction of FLY_HEIGHT)
const FLY_BACK = 0.8

local function makePart(
	parent: Instance,
	name: string,
	size: Vector3,
	color: Color3,
	cframe: CFrame
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.Color = color
	part.CFrame = cframe
	part.Anchored = true
	part.CanTouch = false
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	part.Parent = parent
	return part
end

local function makePropeller(model: Model, name: string, hub: CFrame)
	local propeller = Instance.new("Model")
	propeller.Name = name
	makePart(propeller, "Hub", Vector3.new(1, 1, 1), METAL_COLOR, hub)
	makePart(propeller, "BladeA", Vector3.new(6, 0.6, 0.3), METAL_COLOR, hub)
	makePart(propeller, "BladeB", Vector3.new(0.6, 6, 0.3), METAL_COLOR, hub)
	propeller.WorldPivot = hub
	propeller.Parent = model
end

-- Plain-part stand-in while ReplicatedStorage.Stormboat is missing, same contract: Root at the
-- hull bottom centre (front -Z), TradePrompt at the gangplank foot on the ground, propellers
-- pivoting on their hubs about local Z, and a Balloon
local function buildPlaceholder(): Model
	local model = Instance.new("Model")
	model.Name = StormboatData.MODEL_NAME
	const hover = StormboatData.STORMBOAT_HOVER
	local root = makePart(model, "Root", Vector3.new(1, 1, 1), HULL_COLOR, CFrame.new())
	root.Transparency = 1
	root.CanCollide = false
	root.CanQuery = false
	makePart(model, "Hull", Vector3.new(10, 4, 26), HULL_COLOR, CFrame.new(0, 2, 0))
	makePart(model, "Deck", Vector3.new(9, 0.4, 24), DECK_COLOR, CFrame.new(0, 4.2, 0))
	makePart(model, "Mast", Vector3.new(0.6, 8, 0.6), HULL_COLOR, CFrame.new(0, 8, 0))
	local balloon =
		makePart(model, "Balloon", Vector3.new(12, 12, 12), BALLOON_COLOR, CFrame.new(0, 16, 0))
	balloon.Shape = Enum.PartType.Ball
	balloon.CanCollide = false
	makePropeller(model, "PropellerL", CFrame.new(-4, 3, 13.5))
	makePropeller(model, "PropellerR", CFrame.new(4, 3, 13.5))
	-- Gangplank down the right side to the ground
	const foot = Vector3.new(11, -hover, 0)
	const top = Vector3.new(5, 4, 0)
	const length = (top - foot).Magnitude
	makePart(
		model,
		"Gangplank",
		Vector3.new(3, 0.4, length),
		DECK_COLOR,
		CFrame.lookAt((top + foot) / 2, top)
	)
	local attachment = Instance.new("Attachment")
	attachment.Name = "TradePrompt"
	attachment.Position = foot + Vector3.new(0, 1.5, 0)
	attachment.Parent = root
	model.PrimaryPart = root
	return model
end

-- The Blockbench ship from ReplicatedStorage, or the stand-in
local function getShip(): Model
	local template = ReplicatedStorage:FindFirstChild(StormboatData.MODEL_NAME)
	if template and template:IsA("Model") and template:FindFirstChild("Root") then
		local ship = template:Clone()
		ship.PrimaryPart = ship:FindFirstChild("Root") :: BasePart
		for _, part in ship:GetDescendants() do
			if part:IsA("BasePart") then
				part.Anchored = true
				part.CanTouch = false
			end
		end
		return ship
	end
	warn("[StormboatShip] ReplicatedStorage.Stormboat is missing; using a placeholder")
	return buildPlaceholder()
end

local function smooth(alpha: number): number
	local a = math.clamp(alpha, 0, 1)
	return a * a * (3 - 2 * a)
end

-- The Stormboat hovering beside the Town Hall with its "Trade" prompt at the gangplank foot.
-- Flies in when mounted and out when unmounted. A world object: mount it with show().
local function StormboatShip(props: Props): Model
	local model = getShip()
	local root = model.PrimaryPart :: BasePart
	local rootPivot = model:GetPivot()

	-- Propellers spin about their own Z, posed relative to the Root each frame
	local propellers: { { Instance: PVInstance, Offset: CFrame } } = {}
	for _, name in { "PropellerL", "PropellerR" } do
		local propeller = model:FindFirstChild(name, true)
		if propeller and propeller:IsA("PVInstance") then
			table.insert(
				propellers,
				{ Instance = propeller, Offset = rootPivot:ToObjectSpace(propeller:GetPivot()) }
			)
		end
	end

	local prompt = Instance.new("ProximityPrompt")
	prompt.Name = "TradePrompt"
	prompt.ActionText = "Trade"
	prompt.ObjectText = StormboatData.NAME
	prompt.HoldDuration = 0
	prompt.KeyboardKeyCode = Enum.KeyCode.T
	prompt.GamepadKeyCode = Enum.KeyCode.ButtonY
	prompt.RequiresLineOfSight = false
	prompt.MaxActivationDistance = StormboatData.TRADE_REACH
	prompt.Enabled = false
	local attachment = model:FindFirstChild("TradePrompt", true)
	if not (attachment and attachment:IsA("Attachment")) then
		local fallback = Instance.new("Attachment")
		fallback.Name = "TradePrompt"
		fallback.Parent = root
		attachment = fallback
	end
	prompt.Parent = attachment

	prompt.Triggered:Connect(function()
		props.OnTrade(true)
	end)
	prompt.PromptHidden:Connect(function()
		task.defer(function()
			if prompt.Enabled and prompt.Parent then
				props.OnTrade(false)
			end
		end)
	end)

	local spot = derive(function()
		return StormboatData.GetSpot(ColonyStore.Buildings())
	end)
	local target: CFrame? = nil
	effect(function()
		target = spot()
		model.Parent = if target then workspace:FindFirstChild("MyColony") or workspace else nil
	end)

	const flyHeight = StormboatData.FLY_HEIGHT
	const flyTime = StormboatData.FLY_TIME
	local arriveAt = os.clock()
	local leaveAt: number? = nil

	local fx = StormboatFx.new(model)
	local ship = rootPivot
	-- Hover spot the landed ship was last placed at (nil while flying)
	local placedAt: CFrame? = nil

	local connection: RBXScriptConnection
	connection = RunService.RenderStepped:Connect(function(dt: number)
		local now = os.clock()
		local away = 1 - smooth((now - arriveAt) / flyTime)
		if leaveAt then
			away = smooth((now - leaveAt) / flyTime)
			if away >= 1 then
				connection:Disconnect()
				fx.Destroy()
				model:Destroy()
				return
			end
		end
		local landed = away <= 0 and leaveAt == nil
		prompt.Enabled = landed
		local hover = target
		if not hover then
			return
		end
		if landed then
			-- Placed once; only moved again if the hover spot itself changes (Town Hall moved)
			if placedAt ~= hover then
				placedAt = hover
				ship = hover
				model:PivotTo(ship)
			end
		else
			placedAt = nil
			local bob = math.sin(now * BOB_SPEED) * BOB_HEIGHT * math.min(away * 4, 1)
			ship = hover * CFrame.new(0, bob + flyHeight * away, flyHeight * FLY_BACK * away)
			model:PivotTo(ship)
		end
		fx.Update(now, dt, ship, away, landed)
		local angle = now * PROPELLER_SPEED * math.pi * 2
		for _, propeller in propellers do
			propeller.Instance:PivotTo(ship * propeller.Offset * CFrame.Angles(0, 0, angle))
		end
	end)

	-- Flies off before it's removed (the render loop destroys it once it's gone)
	cleanup(function()
		leaveAt = os.clock()
		prompt.Enabled = false
	end)

	return model
end

return StormboatShip
