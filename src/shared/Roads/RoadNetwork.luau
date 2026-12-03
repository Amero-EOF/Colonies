--!strict

const Shared = script.Parent.Parent

const BuildingData = require(Shared.Buildings.BuildingData)
const BuildingModels = require(Shared.Buildings.BuildingModels)
const BuildingPlacement = require(Shared.Buildings.BuildingPlacement)
const BuildingSpots = require(Shared.Buildings.BuildingSpots)
const BuildingTypes = require(Shared.Buildings.BuildingTypes)
const BuildingUnlocks = require(Shared.Buildings.BuildingUnlocks)
const ColonyTypes = require(Shared.Colony.ColonyTypes)

type BuildingId = BuildingTypes.BuildingId
type SavedBuilding = ColonyTypes.SavedBuilding
type WorkOrder = ColonyTypes.WorkOrder

-- Side of one road cell in studs; roads are one cell wide
const CELL = 6
-- Gap kept between a road and any building footprint
const CLEARANCE = 0.5
-- Path costs: a step, a turn, and a step beside an existing road (so roads join at a T
-- instead of running alongside each other)
const STEP_COST = 1
const TURN_COST = 0.75
const NEAR_ROAD_COST = 1.5
-- How many cells a door may be walked outward to leave its own building's footprint
const MAX_FRONT_WALK = 16
-- Search cap per building, so a walled-in building can't stall the client
const MAX_EXPANSIONS = 80000
-- Marks a cell blocked by more than one building
const MIXED = "*"

-- Grid directions: +X, -X, +Z, -Z
const DIRECTIONS = {
	Vector2.new(1, 0),
	Vector2.new(-1, 0),
	Vector2.new(0, 1),
	Vector2.new(0, -1),
}

export type Path = {
	Id: BuildingId,
	-- Plot-local X/Z centreline from the door (exact) to where it joins the network
	Points: { Vector2 },
	-- Unit plot-local X/Z direction the door faces; the road leaves the door along it
	Facing: Vector2,
}

export type Network = {
	-- Cell side in studs; also the road width
	Cell: number,
	-- Cells per plot side
	Count: number,
	-- Plot-local X/Z of the grid's low corner
	Origin: number,
	-- Road cells, keyed by iz * Count + ix
	Cells: { [number]: boolean },
	-- One centreline per connected building, in the order they were routed
	Paths: { Path },
	Connected: { BuildingId },
	-- Placed, built buildings with no road: front blocked or no route to the network
	Skipped: { BuildingId },
}

type Front = {
	Id: BuildingId,
	Key: number,
	Direction: number,
	Door: Vector2,
	Facing: Vector2,
}

-- Roads between every built building's front, generated on a grid over the plot. The Town
-- Hall's front is the root; every other building routes (Dijkstra) from its front to the
-- nearest road cell. A building whose front faces into another building, or that has no route,
-- is skipped. Pure data: the client draws it (RoadView), the server can query the same result.
const RoadNetwork = {}

RoadNetwork.CELL = CELL

local function getDirectionIndex(direction: Vector2): number
	if math.abs(direction.X) > math.abs(direction.Y) then
		return if direction.X > 0 then 1 else 2
	end
	return if direction.Y > 0 then 3 else 4
end

-- Plot-local X/Z of a building's door and the unit direction it faces out of the building.
-- The authored Door attachment's LookVector points into the building.
local function getDoor(saved: SavedBuilding): (Vector2, Vector2)
	local placement = saved.Placement :: ColonyTypes.Placement
	local base = CFrame.new(placement.X, 0, placement.Z)
		* CFrame.Angles(0, placement.Rotation * math.pi / 2, 0)
	local point, facing
	local door = BuildingSpots.GetAt(saved.Id, saved.Level, "Door", 1)
	if door then
		point = base * door.Position
		facing = base:VectorToWorldSpace(-door.LookVector)
	else
		-- Same fallback as the colonists' Navigation.GetDoor: crop fields enter from local -Z
		local footprint = BuildingModels.GetFootprint(saved.Id, saved.Level)
		local side = if BuildingData[saved.Id].Components.Field then -1 else 1
		point = base * Vector3.new(0, 0, side * footprint.Y / 2)
		facing = base:VectorToWorldSpace(Vector3.new(0, 0, side))
	end
	local flat = Vector2.new(facing.X, facing.Z)
	if flat.Magnitude < 1e-3 then
		flat = Vector2.new(0, 1)
	end
	return Vector2.new(point.X, point.Z), flat.Unit
end

local function newHeap()
	return { Costs = {} :: { number }, Values = {} :: { number } }
end

type Heap = typeof(newHeap())

local function push(heap: Heap, cost: number, value: number)
	local costs, values = heap.Costs, heap.Values
	local index = #costs + 1
	costs[index], values[index] = cost, value
	while index > 1 do
		local parent = math.floor(index / 2)
		if costs[parent] <= cost then
			break
		end
		costs[index], values[index] = costs[parent], values[parent]
		index = parent
	end
	costs[index], values[index] = cost, value
end

local function pop(heap: Heap): (number, number)
	local costs, values = heap.Costs, heap.Values
	local topCost, topValue = costs[1], values[1]
	local size = #costs
	local lastCost, lastValue = costs[size], values[size]
	costs[size], values[size] = nil, nil
	size -= 1
	if size > 0 then
		local index = 1
		while true do
			local child = index * 2
			if child > size then
				break
			end
			if child < size and costs[child + 1] < costs[child] then
				child += 1
			end
			if costs[child] >= lastCost then
				break
			end
			costs[index], values[index] = costs[child], values[child]
			index = child
		end
		costs[index], values[index] = lastCost, lastValue
	end
	return topCost, topValue
end

-- Builds the road network for a plot of side `plotSize`
function RoadNetwork.Build(
	buildings: { SavedBuilding },
	workOrders: { WorkOrder },
	plotSize: number
): Network
	local count = math.floor(plotSize / CELL)
	local origin = -count * CELL / 2
	local network: Network = {
		Cell = CELL,
		Count = count,
		Origin = origin,
		Cells = {},
		Paths = {},
		Connected = {},
		Skipped = {},
	}
	local road = network.Cells

	local function toKey(ix: number, iz: number): number?
		if ix < 0 or iz < 0 or ix >= count or iz >= count then
			return nil
		end
		return iz * count + ix
	end

	-- Which building blocks each cell (footprints now, and of ordered upgrades)
	local blocked: { [number]: string } = {}
	for _, obstacle in BuildingPlacement.GetObstacles(buildings, workOrders) do
		local placement = obstacle.Placement
		local size = if placement.Rotation % 2 == 1
			then Vector2.new(obstacle.Footprint.Y, obstacle.Footprint.X)
			else obstacle.Footprint
		local half = size / 2 + Vector2.new(CLEARANCE, CLEARANCE)
		local x0 = math.max(math.floor((placement.X - half.X - origin) / CELL + 1e-3), 0)
		local x1 = math.min(math.ceil((placement.X + half.X - origin) / CELL - 1e-3) - 1, count - 1)
		local z0 = math.max(math.floor((placement.Z - half.Y - origin) / CELL + 1e-3), 0)
		local z1 = math.min(math.ceil((placement.Z + half.Y - origin) / CELL - 1e-3) - 1, count - 1)
		for iz = z0, z1 do
			for ix = x0, x1 do
				local key = iz * count + ix
				local owner = blocked[key]
				blocked[key] = if owner and owner ~= obstacle.Id then MIXED else obstacle.Id
			end
		end
	end

	-- The first free cell straight out from a building's door, or nil when another building
	-- (or the plot edge) is in the way
	local function getFront(saved: SavedBuilding): Front?
		local door, facing = getDoor(saved)
		local direction = getDirectionIndex(facing)
		local step = DIRECTIONS[direction]
		local ix = math.floor((door.X - origin) / CELL + step.X * 1e-3)
		local iz = math.floor((door.Y - origin) / CELL + step.Y * 1e-3)
		for _ = 1, MAX_FRONT_WALK do
			local key = toKey(ix, iz)
			if not key then
				return nil
			end
			local owner = blocked[key]
			if not owner then
				return {
					Id = saved.Id,
					Key = key,
					Direction = direction,
					Door = door,
					Facing = facing,
				}
			elseif owner ~= saved.Id then
				return nil
			end
			ix += step.X
			iz += step.Y
		end
		return nil
	end

	local function isNearRoad(ix: number, iz: number): boolean
		for _, step in DIRECTIONS do
			local key = toKey(ix + step.X, iz + step.Y)
			if key and road[key] then
				return true
			end
		end
		return false
	end

	-- Cheapest path from `front` to any road cell (front first); marks it as road. Nil when none.
	local function connect(front: Front): { number }?
		if road[front.Key] then
			return { front.Key }
		end
		-- Search state = cell key * 4 + direction index - 1 (the way it was entered)
		local start = front.Key * 4 + front.Direction - 1
		local best: { [number]: number } = { [start] = 0 }
		local cameFrom: { [number]: number } = {}
		local heap = newHeap()
		push(heap, 0, start)
		local expansions = 0
		while #heap.Costs > 0 do
			local cost, state = pop(heap)
			if cost > (best[state] or math.huge) then
				continue
			end
			local key = math.floor(state / 4)
			if road[key] then
				local keys = {}
				local current: number? = state
				while current do
					local cell = math.floor(current / 4)
					road[cell] = true
					table.insert(keys, 1, cell)
					current = cameFrom[current]
				end
				return keys
			end
			expansions += 1
			if expansions > MAX_EXPANSIONS then
				return nil
			end
			local direction = state % 4 + 1
			local ix, iz = key % count, math.floor(key / count)
			for index, step in DIRECTIONS do
				local nextX, nextZ = ix + step.X, iz + step.Y
				local nextKey = toKey(nextX, nextZ)
				if not nextKey or blocked[nextKey] then
					continue
				end
				local nextCost = cost + STEP_COST
				if index ~= direction then
					nextCost += TURN_COST
				end
				if not road[nextKey] and isNearRoad(nextX, nextZ) then
					nextCost += NEAR_ROAD_COST
				end
				local nextState = nextKey * 4 + index - 1
				if nextCost < (best[nextState] or math.huge) then
					best[nextState] = nextCost
					cameFrom[nextState] = state
					push(heap, nextCost, nextState)
				end
			end
		end
		return nil
	end

	-- Where each road cell's centreline runs. The cells straight out from a door sit on the
	-- door's own line, so the road meets the door exactly; every other cell uses its grid centre.
	local centres: { [number]: Vector2 } = {}
	-- Axis of the door line each door-stretch cell's centre sits on
	local lineAxes: { [number]: Vector2 } = {}
	local function getGridCentre(key: number): Vector2
		return Vector2.new(
			origin + (key % count + 0.5) * CELL,
			origin + (math.floor(key / count) + 0.5) * CELL
		)
	end

	local function isRoadAt(ix: number, iz: number): boolean
		local key = toKey(ix, iz)
		return key ~= nil and road[key] == true
	end

	local function getMove(from: number, to: number): Vector2
		for _, direction in DIRECTIONS do
			if direction.X + direction.Y * count == to - from then
				return direction
			end
		end
		return DIRECTIONS[1]
	end

	local function addPath(front: Front, keys: { number })
		local length = #keys
		local last = keys[length]
		local joined = centres[last]
		local step = DIRECTIONS[front.Direction]
		local stretch = 0
		for index, key in keys do
			if centres[key] or (index > 1 and getMove(keys[index - 1], key) ~= step) then
				break
			end
			local t = (getGridCentre(key) - front.Door):Dot(step) / front.Facing:Dot(step)
			centres[key] = front.Door + front.Facing * t
			lineAxes[key] = step
			stretch = index
		end
		local line: { Vector2 } = { front.Door }
		for _, key in keys do
			table.insert(line, centres[key] or getGridCentre(key))
		end

		-- Meet the existing road square on, so no diagonal hop is left at the join
		if joined then
			local move = if length >= 2 then getMove(keys[length - 1], last) else step
			local side = Vector2.new(-move.Y, move.X)
			local ix, iz = last % count, math.floor(last / count)
			local axis = lineAxes[last]
			local crossing = if axis
				then math.abs(axis:Dot(move)) < 0.5
				else (isRoadAt(ix + side.X, iz + side.Y) or isRoadAt(ix - side.X, iz - side.Y))
					and not isRoadAt(ix + move.X, iz + move.Y)
			-- line[index + 1] is keys[index]'s centre
			local before = line[length]
			if crossing then
				-- A T: land on the crossing road's centreline
				line[length + 1] = joined + side * (before - joined):Dot(side)
			else
				-- Entering along the road: shift the entering run sideways onto its centreline.
				-- The own door stretch can only move where it turns into this run.
				local first = length
				for index = length - 1, 1, -1 do
					if index <= stretch and (index ~= stretch or move == step) then
						break
					end
					first = index
					if index == 1 or getMove(keys[index - 1], keys[index]) ~= move then
						break
					end
				end
				if first == length then
					-- Nothing can shift (a door's straight stretch): square elbow at the join
					table.insert(line, length + 1, before + move * (joined - before):Dot(move))
				else
					local offset = side * (joined - before):Dot(side)
					for index = first, length - 1 do
						line[index + 1] += offset
					end
				end
			end
		end
		for index, key in keys do
			if key ~= last or not joined then
				centres[key] = line[index + 1]
			end
		end

		local points = { front.Door }
		for index = 2, #line do
			local centre = line[index]
			local total = #points
			if total >= 2 then
				-- Merge straight runs into one segment
				local along, next = points[total] - points[total - 1], centre - points[total]
				if math.abs(along.X * next.Y - along.Y * next.X) < 1e-4 and along:Dot(next) > 0 then
					points[total] = centre
					continue
				end
			end
			if (centre - points[total]).Magnitude > 1e-3 then
				table.insert(points, centre)
			end
		end
		table.insert(network.Paths, { Id = front.Id, Points = points, Facing = front.Facing })
	end

	-- Fronts of every placed, built building; the Town Hall's goes first as the root
	local fronts: { Front } = {}
	for _, saved in buildings do
		if not saved.Placement or not BuildingUnlocks.IsBuilt(saved.Id, saved.Level) then
			continue
		end
		local front = getFront(saved)
		if not front then
			table.insert(network.Skipped, saved.Id)
		elseif saved.Id == "TownHall" then
			table.insert(fronts, 1, front)
		else
			table.insert(fronts, front)
		end
	end
	if #fronts == 0 then
		return network
	end

	local root = fronts[1]
	road[root.Key] = true
	addPath(root, { root.Key })
	table.insert(network.Connected, root.Id)
	local rootX, rootZ = root.Key % count, math.floor(root.Key / count)
	local function getDistance(front: Front): number
		return math.abs(front.Key % count - rootX) + math.abs(math.floor(front.Key / count) - rootZ)
	end
	local rest = table.move(fronts, 2, #fronts, 1, {})
	table.sort(rest, function(a: Front, b: Front)
		return getDistance(a) < getDistance(b)
	end)
	for _, front in rest do
		local keys = connect(front)
		if keys then
			addPath(front, keys)
			table.insert(network.Connected, front.Id)
		else
			table.insert(network.Skipped, front.Id)
		end
	end
	return network
end

-- Plot-local X/Z of a road cell's low corner
function RoadNetwork.GetCorner(network: Network, key: number): Vector2
	local ix, iz = key % network.Count, math.floor(key / network.Count)
	return Vector2.new(network.Origin + ix * network.Cell, network.Origin + iz * network.Cell)
end

-- Whether a plot-local position is on a road
function RoadNetwork.IsRoad(network: Network, position: Vector3): boolean
	local ix = math.floor((position.X - network.Origin) / network.Cell)
	local iz = math.floor((position.Z - network.Origin) / network.Cell)
	if ix < 0 or iz < 0 or ix >= network.Count or iz >= network.Count then
		return false
	end
	return network.Cells[iz * network.Count + ix] == true
end

return RoadNetwork
