--!strict

-- Carriages bringing new colonists. Timings and path maths are shared so the server (which
-- creates the colonists when their carriage reaches the hub) and CarriageView (which draws the
-- carriage) agree on every moment of a trip. Paths are plot-local (PlotData.SURFACE space,
-- Y = 0). The model faces -Z with its pivot (Root) at its ground centre.

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const DayCycle = require(script.Parent.Parent.Time.DayCycle)

-- A trip as replicated to the owner ("ColonistCarriage" remote, "GetCarriages" for late joins)
export type Trip = {
	Id: number,
	-- Server time (workspace:GetServerTimeNow()) the carriage enters at Path[1]
	Start: number,
	-- Plot-local points: off the plot's front edge, then round buildings to its stop at the hub
	Path: { Vector3 },
	-- Colonists on board; they have no agent (and no model) until it reaches the hub
	Colonists: { number },
	-- "Spire" or "TownHall" (BuildingUnlocks.GetHubId when the trip started)
	Hub: string,
}

-- Seconds after a trip's Start: reaches the hub, drives off, has turned round, is gone
export type Times = {
	Arrive: number,
	Leave: number,
	Turned: number,
	Finish: number,
}

-- A trip's path there, the same path back, and its timings
export type Route = {
	Path: { Vector3 },
	Back: { Vector3 },
	Length: number,
	Times: Times,
}

const FORWARD = Vector3.new(0, 0, -1)

-- Studs per second driving in to drop colonists off at the hub (before DayCycle.TIME_SCALE)
const DROP_OFF_SPEED = 3.2
-- Studs per second driving back out after the drop-off (before DayCycle.TIME_SCALE)
const RETURN_SPEED = 3.2

const CarriageData = {
	-- ReplicatedStorage model (CarriageView builds a placeholder while it's missing)
	MODEL_NAME = "Carriage",
	-- Studs per second in and back out (sped up with DayCycle.TIME_SCALE, like the stop and turn times)
	SPEED = DayCycle.Speed(DROP_OFF_SPEED),
	RETURN_SPEED = DayCycle.Speed(RETURN_SPEED),
	-- Seconds stopped beside the hub while colonists step out
	STOP_TIME = DayCycle.Duration(10),
	-- Seconds to turn round on the spot before driving back out
	TURN_TIME = DayCycle.Duration(7.5),
	-- Studs the horses walk while turning round (drives their legs and the wheels)
	TURN_DISTANCE = 8,
	-- Studs past the plot's front edge (+Z, where buildings face) a trip starts and ends
	OFFSTAGE = 30,
	-- Studs inside the front edge the carriage joins the colonists' walkable grid
	EDGE_INSET = 2,
	-- Studs short of the hub's door the carriage stops, so its horses stay clear of the building
	HUB_GAP = 10,
	-- Studs between colonists stepping out together (along the carriage)
	STEP_OUT_SPACING = 2,
	-- Studs of path ahead and behind averaged into the heading (rounds the corners)
	TURN_SMOOTHING = 5,
	-- Where colonists step out (relative to Root) while the model has no DropOff attachment
	DEFAULT_DROP_OFF = Vector3.new(4.5, 0, 2),
}

local function getLength(path: { Vector3 }): number
	local length = 0
	for i = 2, #path do
		length += (path[i] - path[i - 1]).Magnitude
	end
	return length
end

-- Point `distance` studs along a path (clamped to its ends)
local function getPoint(path: { Vector3 }, distance: number): Vector3
	local left = math.max(distance, 0)
	for i = 2, #path do
		local from, to = path[i - 1], path[i]
		local segment = (to - from).Magnitude
		if left <= segment then
			return if segment > 0 then from:Lerp(to, left / segment) else to
		end
		left -= segment
	end
	return path[#path] or Vector3.zero
end

-- Smoothed horizontal travel direction `distance` studs along a path
local function getHeading(path: { Vector3 }, length: number, distance: number): Vector3
	local smoothing = CarriageData.TURN_SMOOTHING
	local behind = getPoint(path, math.max(distance - smoothing, 0))
	local ahead = getPoint(path, math.min(distance + smoothing, length))
	local heading = Vector3.new(ahead.X - behind.X, 0, ahead.Z - behind.Z)
	return if heading.Magnitude > 0.01 then heading.Unit else FORWARD
end

local function getPose(path: { Vector3 }, length: number, distance: number): CFrame
	local position = getPoint(path, distance)
	return CFrame.lookAt(position, position + getHeading(path, length, distance))
end

-- Where a trip starts (off the plot) and where it joins the walkable grid, on the front edge
function CarriageData.GetEntry(plotSize: number): (Vector3, Vector3)
	local half = plotSize / 2
	return Vector3.new(0, 0, half + CarriageData.OFFSTAGE),
		Vector3.new(0, 0, half - CarriageData.EDGE_INSET)
end

-- The path without its last `distance` studs (at least its first point)
function CarriageData.TrimEnd(path: { Vector3 }, distance: number): { Vector3 }
	local keep = getLength(path) - distance
	if keep <= 0 then
		return { path[1] }
	end
	local trimmed = { path[1] }
	local left = keep
	for i = 2, #path do
		local from, to = path[i - 1], path[i]
		local segment = (to - from).Magnitude
		if segment <= 0 then
			continue
		end
		if left <= segment then
			table.insert(trimmed, from:Lerp(to, left / segment))
			break
		end
		table.insert(trimmed, to)
		left -= segment
	end
	return trimmed
end

function CarriageData.NewRoute(path: { Vector3 }): Route
	local back = {}
	for i = #path, 1, -1 do
		table.insert(back, path[i])
	end
	local length = getLength(path)
	local arrive = length / CarriageData.SPEED
	local leave = arrive + CarriageData.STOP_TIME
	local turned = leave + CarriageData.TURN_TIME
	return {
		Path = path,
		Back = back,
		Length = length,
		Times = {
			Arrive = arrive,
			Leave = leave,
			Turned = turned,
			Finish = turned + length / CarriageData.RETURN_SPEED,
		},
	}
end

-- Plot-local CFrame where the carriage stands at the hub, facing the way it came in
function CarriageData.GetStopCFrame(route: Route): CFrame
	return getPose(route.Path, route.Length, route.Length)
end

-- Plot-local CFrame of the carriage's Root `elapsed` seconds into its trip
function CarriageData.GetCFrame(route: Route, elapsed: number): CFrame
	local times = route.Times
	if elapsed < times.Arrive then
		return getPose(route.Path, route.Length, math.max(elapsed, 0) * CarriageData.SPEED)
	elseif elapsed < times.Leave then
		return CarriageData.GetStopCFrame(route)
	elseif elapsed < times.Turned then
		local alpha = (elapsed - times.Leave) / CarriageData.TURN_TIME
		alpha = alpha * alpha * (3 - 2 * alpha)
		return CarriageData.GetStopCFrame(route) * CFrame.Angles(0, math.pi * alpha, 0)
	end
	local distance = math.min((elapsed - times.Turned) * CarriageData.RETURN_SPEED, route.Length)
	return getPose(route.Back, route.Length, distance)
end

-- Studs walked `elapsed` seconds into a trip (keeps counting through the turn, not the stop)
function CarriageData.GetDistance(route: Route, elapsed: number): number
	local times = route.Times
	if elapsed < times.Arrive then
		return math.max(elapsed, 0) * CarriageData.SPEED
	elseif elapsed < times.Leave then
		return route.Length
	elseif elapsed < times.Turned then
		local alpha = (elapsed - times.Leave) / CarriageData.TURN_TIME
		return route.Length + alpha * CarriageData.TURN_DISTANCE
	end
	return route.Length
		+ CarriageData.TURN_DISTANCE
		+ math.min(elapsed - times.Turned, times.Finish - times.Turned)
			* CarriageData.RETURN_SPEED
end

-- The DropOff attachment's offset from Root in the Studio model, else DEFAULT_DROP_OFF
function CarriageData.GetDropOffOffset(): Vector3
	local model = ReplicatedStorage:FindFirstChild(CarriageData.MODEL_NAME)
	local dropOff = model and model:FindFirstChild("DropOff", true)
	if model and model:IsA("Model") and dropOff and dropOff:IsA("Attachment") then
		return model:GetPivot():PointToObjectSpace(dropOff.WorldPosition)
	end
	return CarriageData.DEFAULT_DROP_OFF
end

-- Plot-local ground spots where `count` colonists step out, side by side along the carriage
function CarriageData.GetDropOffSpots(route: Route, count: number): { Vector3 }
	local stop = CarriageData.GetStopCFrame(route)
	local offset = CarriageData.GetDropOffOffset()
	local spots = {}
	for i = 1, count do
		local along = (i - (count + 1) / 2) * CarriageData.STEP_OUT_SPACING
		local spot = stop * Vector3.new(offset.X, 0, offset.Z + along)
		table.insert(spots, Vector3.new(spot.X, 0, spot.Z))
	end
	return spots
end

return CarriageData
