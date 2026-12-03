--!strict

-- Carriages bringing new colonists to the hub (ColonistController.sendCarriage). Each trip
-- follows CarriageData's shared route and timings: it drives in from the plot's front edge,
-- stops beside the hub while its colonists step out (the server creates them there), turns
-- round and drives back off the plot. Horses and wheels are animated by hand every frame.

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared

const Net = require(Packages.Net)
const CarriageData = require(Shared.Colonist.CarriageData)
const PlotData = require(Shared.Plot.PlotData)

type Trip = CarriageData.Trip
type Route = CarriageData.Route

type Kind = "Leg" | "Head" | "Tail" | "Wheel"

-- A part animated on top of its rest pivot (relative to Root)
type Mover = {
	Instance: PVInstance,
	Rest: CFrame,
	Kind: Kind,
	-- Radians added to the gait (diagonal leg pairs are half a stride apart)
	Phase: number,
	-- Studs, for wheels
	Radius: number,
}

type Carriage = {
	Trip: Trip,
	Route: Route,
	Model: Model,
	Movers: { Mover },
	-- 0 (stopped) to 1 (walking), eased so the legs settle rather than snap to rest
	Walk: number,
}

-- Studs travelled per full stride (one swing of each leg)
const STRIDE = 6
-- Radians either side of rest the legs swing
const LEG_SWING = math.rad(25)
-- Radians the heads nod per step, and while standing
const HEAD_BOB = math.rad(6)
const HEAD_IDLE = math.rad(3)
-- Radians and radians per second of tail sway
const TAIL_SWAY = math.rad(18)
const TAIL_SPEED = 3
-- How fast Walk eases towards its target, per second
const WALK_EASE = 5
const LEGS: { [string]: number } = {
	LegFL = 0,
	LegBR = 0,
	LegFR = math.pi,
	LegBL = math.pi,
}
const WHEELS = { "Wheel_FL", "Wheel_FR", "Wheel_BL", "Wheel_BR" }
const HORSES = 2

const CarriageView = {}

local started = false
local warnedMissing = false

-- Placeholder parts --------------------------------------------------------------------------

local function newPart(
	model: Model,
	name: string,
	size: Vector3,
	cframe: CFrame,
	color: Color3,
	pivot: Vector3?
): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Size = size
	part.CFrame = cframe
	part.Color = color
	part.Material = Enum.Material.SmoothPlastic
	part.TopSurface = Enum.SurfaceType.Smooth
	part.BottomSurface = Enum.SurfaceType.Smooth
	if pivot then
		-- World-space joint to the part's own space
		part.PivotOffset = cframe:ToObjectSpace(CFrame.new(pivot))
	end
	part.Parent = model
	return part
end

-- Same names, pivots and DropOff as the Studio model, built from blocks
local function buildPlaceholder(): Model
	local model = Instance.new("Model")
	model.Name = CarriageData.MODEL_NAME

	local root =
		newPart(model, "Root", Vector3.new(1, 0.2, 1), CFrame.new(0, 0.1, 0), Color3.new(1, 1, 1))
	root.Transparency = 1
	root.PivotOffset = CFrame.new(0, -0.1, 0)
	model.PrimaryPart = root
	local dropOff = Instance.new("Attachment")
	dropOff.Name = "DropOff"
	dropOff.Position = CarriageData.DEFAULT_DROP_OFF + Vector3.new(0, -0.1, 0)
	dropOff.Parent = root

	-- The cab sits behind the middle (+Z); the horses pull it from the front (-Z)
	local wood = Color3.fromRGB(124, 84, 52)
	local dark = Color3.fromRGB(70, 48, 32)
	newPart(model, "Cab", Vector3.new(5, 4, 7), CFrame.new(0, 4, 3.5), wood)
	newPart(model, "Shaft", Vector3.new(0.4, 0.4, 7), CFrame.new(0, 3, -3.5), dark)
	for _, name in WHEELS do
		local x = if string.sub(name, -1) == "L" then -2.9 else 2.9
		local z = if string.sub(name, -2, -2) == "F" then 1 else 6
		local centre = CFrame.new(x, 1.5, z)
		local wheel = newPart(model, name, Vector3.new(0.5, 3, 3), centre, dark)
		wheel.Shape = Enum.PartType.Cylinder
	end

	local coats = { Color3.fromRGB(110, 70, 40), Color3.fromRGB(60, 45, 35) }
	for n = 1, HORSES do
		local coat = coats[n]
		local x = if n == 1 then -1.2 else 1.2
		local prefix = `Horse{n}_`
		newPart(model, prefix .. "Body", Vector3.new(1.4, 1.6, 3.6), CFrame.new(x, 4, -5), coat)
		newPart(
			model,
			prefix .. "Head",
			Vector3.new(0.8, 1, 2),
			CFrame.new(x, 5.3, -7.2) * CFrame.Angles(math.rad(30), 0, 0),
			coat,
			Vector3.new(x, 4.6, -6.6)
		)
		newPart(
			model,
			prefix .. "Tail",
			Vector3.new(0.3, 1.6, 0.3),
			CFrame.new(x, 3.9, -3.05) * CFrame.Angles(math.rad(-20), 0, 0),
			dark,
			Vector3.new(x, 4.6, -3.2)
		)
		for leg in LEGS do
			local side = if string.sub(leg, -1) == "L" then -0.45 else 0.45
			local z = if string.sub(leg, -2, -2) == "F" then -6.3 else -3.7
			newPart(
				model,
				prefix .. leg,
				Vector3.new(0.4, 3.2, 0.4),
				CFrame.new(x + side, 1.6, z),
				coat,
				Vector3.new(x + side, 3.2, z)
			)
		end
	end
	return model
end

-- A fresh copy of the Studio model, or a placeholder while it's missing
local function newModel(): Model
	local template = ReplicatedStorage:FindFirstChild(CarriageData.MODEL_NAME)
	if template and template:IsA("Model") then
		return template:Clone()
	end
	if not warnedMissing then
		warnedMissing = true
		warn("[CarriageView] ReplicatedStorage.Carriage is missing; using a placeholder")
	end
	return buildPlaceholder()
end

-- Carriages ------------------------------------------------------------------------------------

local function getRadius(instance: PVInstance): number
	if instance:IsA("BasePart") then
		return instance.Size.Y / 2
	elseif instance:IsA("Model") then
		return instance:GetExtentsSize().Y / 2
	end
	return 1
end

local function getDepth(instance: Instance): number
	local depth = 0
	local parent = instance.Parent
	while parent do
		depth += 1
		parent = parent.Parent
	end
	return depth
end

local function addMover(
	movers: { Mover },
	model: Model,
	rootPivot: CFrame,
	name: string,
	kind: Kind,
	phase: number
)
	local instance = model:FindFirstChild(name, true)
	if not instance or not instance:IsA("PVInstance") then
		return
	end
	table.insert(movers, {
		Instance = instance,
		Rest = rootPivot:ToObjectSpace(instance:GetPivot()),
		Kind = kind,
		Phase = phase,
		Radius = if kind == "Wheel" then math.max(getRadius(instance), 0.1) else 0,
	})
end

local function createCarriage(trip: Trip, folder: Folder): Carriage
	local model = newModel()
	model.Name = `Carriage{trip.Id}`
	for _, part in model:GetDescendants() do
		if part:IsA("BasePart") then
			part.Anchored = true
			part.CanCollide = false
			part.CanTouch = false
			part.CanQuery = false
		end
	end

	-- Rest pivots are measured before the model moves, relative to Root
	local rootPivot = model:GetPivot()
	local movers: { Mover } = {}
	for n = 1, HORSES do
		local prefix = `Horse{n}_`
		-- The second horse is a touch out of step with the first
		local offset = (n - 1) * 0.6
		addMover(movers, model, rootPivot, prefix .. "Head", "Head", offset)
		addMover(movers, model, rootPivot, prefix .. "Tail", "Tail", offset * 2)
		for leg, phase in LEGS do
			addMover(movers, model, rootPivot, prefix .. leg, "Leg", phase + offset)
		end
	end
	for _, name in WHEELS do
		addMover(movers, model, rootPivot, name, "Wheel", 0)
	end
	-- Parents before children, so a moving part nested in another lands on top of it
	table.sort(movers, function(a, b)
		return getDepth(a.Instance) < getDepth(b.Instance)
	end)

	local route = CarriageData.NewRoute(trip.Path)
	model:PivotTo(PlotData.SURFACE * CarriageData.GetCFrame(route, 0))
	model.Parent = folder
	return {
		Trip = trip,
		Route = route,
		Model = model,
		Movers = movers,
		Walk = 0,
	}
end

local function getOffset(
	mover: Mover,
	gait: number,
	walk: number,
	clock: number,
	distance: number
): CFrame
	if mover.Kind == "Leg" then
		return CFrame.Angles(math.sin(gait + mover.Phase) * LEG_SWING * walk, 0, 0)
	elseif mover.Kind == "Head" then
		local bob = math.sin(2 * (gait + mover.Phase)) * HEAD_BOB * walk
		local idle = math.sin(clock * 1.3 + mover.Phase) * HEAD_IDLE * (1 - walk)
		return CFrame.Angles(bob + idle, 0, 0)
	elseif mover.Kind == "Tail" then
		local sway = math.sin(clock * TAIL_SPEED + mover.Phase) * TAIL_SWAY
		return CFrame.Angles(math.sin(gait) * 0.1 * walk, 0, sway)
	end
	-- Rolling forward (-Z) turns the top of the wheel forward: negative about X
	return CFrame.Angles(-distance / mover.Radius, 0, 0)
end

-- Poses a carriage `elapsed` seconds into its trip
local function poseCarriage(carriage: Carriage, elapsed: number, deltaTime: number, clock: number)
	local route = carriage.Route
	local times = route.Times
	local moving = elapsed < times.Arrive or elapsed >= times.Leave
	local target = if moving then 1 else 0
	carriage.Walk += (target - carriage.Walk) * math.min(deltaTime * WALK_EASE, 1)

	local root = PlotData.SURFACE * CarriageData.GetCFrame(route, elapsed)
	local distance = CarriageData.GetDistance(route, elapsed)
	local gait = distance / STRIDE * 2 * math.pi
	carriage.Model:PivotTo(root)
	for _, mover in carriage.Movers do
		mover.Instance:PivotTo(
			root * mover.Rest * getOffset(mover, gait, carriage.Walk, clock, distance)
		)
	end
end

-- Starts drawing a trip unless it's already shown or over
local function addTrip(carriages: { [number]: Carriage }, folder: Folder, trip: Trip)
	if carriages[trip.Id] or #trip.Path == 0 then
		return
	end
	local route = CarriageData.NewRoute(trip.Path)
	if workspace:GetServerTimeNow() - trip.Start >= route.Times.Finish then
		return
	end
	carriages[trip.Id] = createCarriage(trip, folder)
end

function CarriageView.Start()
	if started then
		return
	end
	started = true

	local folder = Instance.new("Folder")
	folder.Name = "MyCarriages"
	folder.Parent = workspace

	local carriages: { [number]: Carriage } = {}

	Net:Connect("ColonistCarriage", function(trip: Trip)
		addTrip(carriages, folder, trip)
	end)
	task.spawn(function()
		-- Trips already under way (rejoined or reloaded mid-trip); the colony may still be loading
		for _ = 1, 30 do
			local trips: { Trip }? = Net:Invoke("GetCarriages")
			if trips then
				for _, trip in trips do
					addTrip(carriages, folder, trip)
				end
				return
			end
			task.wait(1)
		end
	end)

	RunService.RenderStepped:Connect(function(deltaTime: number)
		if next(carriages) == nil then
			return
		end
		local now = workspace:GetServerTimeNow()
		local clock = os.clock()
		for id, carriage in carriages do
			local elapsed = now - carriage.Trip.Start
			if elapsed >= carriage.Route.Times.Finish then
				carriage.Model:Destroy()
				carriages[id] = nil
				continue
			end
			poseCarriage(carriage, elapsed, deltaTime, clock)
		end
	end)
end

return CarriageView
