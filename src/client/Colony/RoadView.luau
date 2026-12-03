--!strict

const AssetService = game:GetService("AssetService")
const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared

const vide = require(Packages.vide)
const BuildingPlacement = require(Shared.Buildings.BuildingPlacement)
const PlotData = require(Shared.Plot.PlotData)
const RoadNetwork = require(Shared.Roads.RoadNetwork)
const ColonyStore = require(script.Parent.ColonyStore)

type Network = RoadNetwork.Network

-- One quad: corners in any winding (fixed to face Normal), with a UV per corner
type Quad = {
	Corners: { Vector3 },
	UVs: { Vector2 },
	Normal: Vector3,
}

-- Road surface height above the plot
const HEIGHT = 0.2
-- Studs per texture repeat
const TILE = 8
-- Quads per EditableMesh (2 triangles each), well under the per-mesh limits
const MAX_QUADS = 6000
const COLOR = Color3.fromRGB(150, 128, 98)
const MATERIAL = Enum.Material.Cobblestone

-- Draws the colony's roads (RoadNetwork) as EditableMesh MeshParts under
-- workspace.MyColony.Roads, rebuilt whenever buildings, work orders or the plot size change.
-- Falls back to plain Parts if EditableMesh isn't available.
const RoadView = {}

-- The last generated network, for anything that wants to query roads on the client
RoadView.Network = nil :: Network?

local started = false
local version = 0
local holderFolder: Folder? = nil
-- EditableMeshes behind the roads now shown (destroyed with them)
local shownMeshes: { EditableMesh } = {}

local function addQuad(quads: { Quad }, corners: { Vector3 }, uvs: { Vector2 }, normal: Vector3)
	-- Triangles face their counter-clockwise side; flip the winding if it faces away
	local a, b, c = corners[1], corners[2], corners[3]
	if (b - a):Cross(c - a):Dot(normal) < 0 then
		corners = { corners[1], corners[4], corners[3], corners[2] }
		uvs = { uvs[1], uvs[4], uvs[3], uvs[2] }
	end
	table.insert(quads, { Corners = corners, UVs = uvs, Normal = normal })
end

-- One straight road piece, for the Part fallback
type Piece = {
	CFrame: CFrame,
	Length: number,
}

-- Top and side quads for a straight piece of road from `from` to `to` (plot-local X/Z). The end
-- runs half a width past `to` (and past `from` unless it starts at a door) so pieces overlap
-- into clean corners and junctions.
local function addPiece(
	quads: { Quad },
	pieces: { Piece },
	from: Vector2,
	to: Vector2,
	direction: Vector2,
	width: number,
	fromDoor: boolean
)
	local half = width / 2
	local first = if fromDoor then from else from - direction * half
	local last = to + direction * half
	local side = Vector2.new(-direction.Y, direction.X) * half
	local flat = { first + side, last + side, last - side, first - side }
	local top, uvs = {}, {}
	for index, point in flat do
		top[index] = Vector3.new(point.X, HEIGHT, point.Y)
		uvs[index] = point / TILE
	end
	addQuad(quads, top, uvs, Vector3.yAxis)

	local middle = (first + last) / 2
	local sideUV = HEIGHT / TILE
	for index, a in flat do
		local b = flat[index % 4 + 1]
		local outward = ((a + b) / 2 - middle).Unit
		local length = (b - a).Magnitude / TILE
		addQuad(quads, {
			Vector3.new(a.X, 0, a.Y),
			Vector3.new(a.X, HEIGHT, a.Y),
			Vector3.new(b.X, HEIGHT, b.Y),
			Vector3.new(b.X, 0, b.Y),
		}, {
			Vector2.new(0, 0),
			Vector2.new(0, sideUV),
			Vector2.new(length, sideUV),
			Vector2.new(length, 0),
		}, Vector3.new(outward.X, 0, outward.Y))
	end

	local centre = Vector3.new(middle.X, HEIGHT / 2, middle.Y)
	table.insert(pieces, {
		CFrame = CFrame.lookAt(centre, centre + Vector3.new(direction.X, 0, direction.Y)),
		Length = (last - first).Magnitude,
	})
end

-- Quads (and fallback pieces) for every path's centreline, in plot-local space
local function getQuads(network: Network): ({ Quad }, { Piece })
	local quads: { Quad } = {}
	local pieces: { Piece } = {}
	for _, path in network.Paths do
		local points = path.Points
		if #points == 1 then
			addPiece(quads, pieces, points[1], points[1], path.Facing, network.Cell, true)
			continue
		end
		for index = 1, #points - 1 do
			local from, to = points[index], points[index + 1]
			local direction = if (to - from).Magnitude > 1e-3 then (to - from).Unit else path.Facing
			addPiece(quads, pieces, from, to, direction, network.Cell, index == 1)
		end
	end
	return quads, pieces
end

local function styleRoad(part: BasePart)
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Color = COLOR
	part.Material = MATERIAL
end

-- One MeshPart from quads[first..last], centred on its bounds
local function createMeshPart(
	quads: { Quad },
	first: number,
	last: number,
	created: { EditableMesh }
): MeshPart
	local low, high = Vector3.one * math.huge, -Vector3.one * math.huge
	for index = first, last do
		for _, corner in quads[index].Corners do
			low, high = low:Min(corner), high:Max(corner)
		end
	end
	local centre = (low + high) / 2

	local mesh = AssetService:CreateEditableMesh()
	table.insert(created, mesh)
	for index = first, last do
		local quad = quads[index]
		local vertices, uvs = {}, {}
		for corner = 1, 4 do
			vertices[corner] = mesh:AddVertex(quad.Corners[corner] - centre)
			uvs[corner] = mesh:AddUV(quad.UVs[corner])
		end
		local normal = mesh:AddNormal(quad.Normal)
		for _, triangle in { { 1, 2, 3 }, { 1, 3, 4 } } do
			local i, j, k = triangle[1], triangle[2], triangle[3]
			local face = mesh:AddTriangle(vertices[i], vertices[j], vertices[k])
			mesh:SetFaceNormals(face, { normal, normal, normal })
			mesh:SetFaceUVs(face, { uvs[i], uvs[j], uvs[k] })
		end
	end

	local part = AssetService:CreateMeshPartAsync(
		Content.fromObject(mesh),
		{ CollisionFidelity = Enum.CollisionFidelity.Box }
	)
	part.Name = "Road"
	part.CFrame = PlotData.SURFACE * CFrame.new(centre)
	styleRoad(part)
	return part
end

-- Plain Parts, one per road piece, when EditableMesh fails
local function createFallback(pieces: { Piece }, width: number): { BasePart }
	local parts: { BasePart } = {}
	for _, piece in pieces do
		local part = Instance.new("Part")
		part.Name = "Road"
		part.Size = Vector3.new(width, HEIGHT, piece.Length)
		part.CFrame = PlotData.SURFACE * piece.CFrame
		part.TopSurface = Enum.SurfaceType.Smooth
		styleRoad(part)
		table.insert(parts, part)
	end
	return parts
end

local function rebuild(plotSize: number)
	version += 1
	local current = version
	local network = RoadNetwork.Build(ColonyStore.Buildings(), ColonyStore.WorkOrders(), plotSize)
	RoadView.Network = network
	local quads, pieces = getQuads(network)

	task.spawn(function()
		local parts: { BasePart } = {}
		local created: { EditableMesh } = {}
		local ok, err = pcall(function()
			for first = 1, #quads, MAX_QUADS do
				local last = math.min(first + MAX_QUADS - 1, #quads)
				table.insert(parts, createMeshPart(quads, first, last, created))
			end
		end)
		if not ok then
			warn(`RoadView: EditableMesh failed, using Parts ({err})`)
			for _, part in parts do
				part:Destroy()
			end
			parts = createFallback(pieces, network.Cell)
		end

		local folder = holderFolder
		if current ~= version or not folder then
			-- A newer rebuild started while this one yielded
			for _, part in parts do
				part:Destroy()
			end
			for _, mesh in created do
				mesh:Destroy()
			end
			return
		end
		folder:ClearAllChildren()
		for _, mesh in shownMeshes do
			mesh:Destroy()
		end
		shownMeshes = created
		for _, part in parts do
			part.Parent = folder
		end
	end)
end

-- Everything the network depends on, so roads only rebuild when the layout changes. ColonyState
-- is resent for unrelated changes (inventory, equipping, gathering) with fresh WorkOrders tables.
local function getLayoutKey(plotSize: number): string
	local parts = { tostring(plotSize) }
	for _, obstacle in
		BuildingPlacement.GetObstacles(ColonyStore.Buildings(), ColonyStore.WorkOrders())
	do
		local placement = obstacle.Placement
		table.insert(
			parts,
			`{obstacle.Id},{placement.X},{placement.Z},{placement.Rotation},{obstacle.Footprint.X},{obstacle.Footprint.Y}`
		)
	end
	return table.concat(parts, ";")
end

function RoadView.Start()
	if started then
		return
	end
	started = true

	local folder = Instance.new("Folder")
	folder.Name = "Roads"
	folder.Parent = workspace:FindFirstChild("MyColony") or workspace
	holderFolder = folder

	local player = Players.LocalPlayer
	local townHallLevel = vide.source(player:GetAttribute("TownHallLevel") :: number?)
	player:GetAttributeChangedSignal("TownHallLevel"):Connect(function()
		townHallLevel(player:GetAttribute("TownHallLevel") :: number?)
	end)

	local lastKey = ""
	vide.root(function()
		vide.effect(function()
			ColonyStore.Buildings()
			ColonyStore.WorkOrders()
			local plotSize = PlotData.GetSize(townHallLevel() or 0)
			vide.untrack(function()
				local key = getLayoutKey(plotSize)
				if key ~= lastKey then
					lastKey = key
					rebuild(plotSize)
				end
			end)
		end)
	end)
end

return RoadView
