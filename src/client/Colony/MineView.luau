--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Shared = ReplicatedStorage.Shared

const ColonistTypes = require(Shared.Colonist.ColonistTypes)
const MineData = require(Shared.Mine.MineData)
const PlotData = require(Shared.Plot.PlotData)
const ColonistStore = require(script.Parent.ColonistStore)
const ColonyStore = require(script.Parent.ColonyStore)

type Motion = ColonistTypes.Motion

-- Plays a Miner's trip (Action "Mine", MineData.GetRide) in the local player's drawn colony:
-- rolls his Mine's cart (Movables.Cart1 and its wheel sets) into the adit and back, and tells
-- ColonistView where he stands meanwhile (walking to the cart, riding in it, or out of sight
-- underground). Everything follows from the motion's StartTime, so a late joiner sees the
-- trip where it is.
const MineView = {}

-- Rest pivots of the movables, captured the first time they're seen (before they move)
const restPivots: { [Model]: CFrame } = setmetatable({}, { __mode = "k" }) :: any

local started = false

local function getRest(model: Model): CFrame
	local rest = restPivots[model]
	if not rest then
		rest = model:GetPivot()
		restPivots[model] = rest
	end
	return rest
end

local function getMovable(building: Model, name: string): Model?
	local movables = building:FindFirstChild("Movables")
	local movable = movables and movables:FindFirstChild(name)
	return if movable and movable:IsA("Model") then movable else nil
end

-- The cart of the Mine colonist `id` works at
local function getCart(id: number): (Model?, Model?)
	const colonist = ColonistStore.Get(id)
	const building = if colonist and colonist.Workplace
		then ColonyStore.Models[colonist.Workplace]
		else nil
	if building and building.Parent then
		return building, getMovable(building, MineData.CART)
	end
	return nil, nil
end

local function getTrip(motion: Motion, now: number): (MineData.Phase, number, number)
	if motion.Action ~= "Mine" or motion.Speed > 0 then
		return "Done", 0, 0
	end
	return MineData.GetRide(now - motion.StartTime, MineData.GetTripTime())
end

-- Shows or hides a model's parts locally (the cart vanishes underground with its rider)
local function setVisible(model: Model, visible: boolean)
	local modifier = if visible then 0 else 1
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.LocalTransparencyModifier = modifier
		end
	end
end

-- Rolls a cart and its wheels `offset` studs into the adit (or back to rest at 0), hiding them
-- while it is out of sight underground
local function placeCart(building: Model, cart: Model, offset: number, visible: boolean)
	cart:PivotTo(getRest(cart) * CFrame.new(0, 0, offset))
	setVisible(cart, visible)
	for _, name in MineData.WHEELS do
		local wheels = getMovable(building, name)
		if wheels then
			local turn = offset / MineData.WHEEL_RADIUS
			wheels:PivotTo(getRest(wheels) * CFrame.new(0, 0, offset) * CFrame.Angles(turn, 0, 0))
			setVisible(wheels, visible)
		end
	end
end

-- Where colonist `id` is while on a mine trip: hidden (underground) or the world CFrame of his
-- feet facing the way he looks, plus the trip phase (to pose him walking or riding); nothing
-- when he isn't on a trip. `position` is his plot-local motion position (his work spot).
function MineView.GetRider(
	id: number,
	motion: Motion,
	position: Vector3,
	now: number
): (boolean, CFrame?, MineData.Phase)
	local phase: MineData.Phase, offset, alpha = getTrip(motion, now)
	if phase == "Done" then
		return false, nil, phase
	elseif phase == "Under" then
		return true, nil, phase
	end
	local _, cart = getCart(id)
	if not cart then
		-- No cart drawn: he simply vanishes for the ride
		return phase == "Down" or phase == "Up", nil, phase
	end
	local rest = getRest(cart)
	if phase == "Down" or phase == "Up" then
		-- Standing in the tub, facing the way it rolls (the rig faces -Z)
		local turn = if phase == "Down" then CFrame.Angles(0, math.pi, 0) else CFrame.identity
		return false, rest * CFrame.new(0, MineData.RIDER_HEIGHT, offset) * turn, phase
	end
	-- Board / Leave: walking between his spot and the cart's yard side, facing the cart
	local spot = PlotData.SURFACE * position
	local side = rest * Vector3.new(MineData.BOARD_SIDE, 0, 0)
	local at = spot:Lerp(Vector3.new(side.X, spot.Y, side.Z), alpha)
	local target = Vector3.new(rest.Position.X, at.Y, rest.Position.Z)
	if (target - at).Magnitude < 0.01 then
		return false, CFrame.new(at), phase
	end
	return false, CFrame.lookAt(at, target), phase
end

function MineView.Start()
	if started then
		return
	end
	started = true

	-- Carts that were moved last frame, to put back once their trip is over
	local moved: { [Model]: Model } = {}

	RunService.RenderStepped:Connect(function()
		local now = workspace:GetServerTimeNow()
		local active: { [Model]: number } = {}
		local owners: { [Model]: Model } = {}
		local under: { [Model]: boolean } = {}
		for id, motion in ColonistStore.Motions do
			local phase, offset = getTrip(motion, now)
			if phase == "Done" then
				continue
			end
			local building, cart = getCart(id)
			if building and cart then
				-- Two miners sharing a cart: the one further in wins
				active[cart] = math.max(active[cart] or 0, offset)
				owners[cart] = building
				under[cart] = under[cart] or phase == "Under"
			end
		end
		for cart, offset in active do
			placeCart(owners[cart], cart, offset, not under[cart])
			moved[cart] = owners[cart]
		end
		for cart, building in moved do
			if not active[cart] then
				if cart.Parent then
					placeCart(building, cart, 0, true)
				end
				moved[cart] = nil
			end
		end
	end)
end

return MineView
