--!strict

-- Click targets for wild gathering and fishing. Tools stay in the inventory, so instead of a
-- held Tool, nearby resource nodes get a pooled ClickDetector (only the nodes within
-- CLICK_RADIUS of the character have one), and a hidden overlay part with a ClickDetector
-- floats on the water surface while the player is near water.
const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const UserInputService = game:GetService("UserInputService")

const Shared = ReplicatedStorage.Shared

const ResourceData = require(Shared.Resources.ResourceData)
const WildTerrain = require(Shared.Wilds.WildTerrain)

type NodeHandler = (node: Model) -> ()
type WaterHandler = (position: Vector3) -> ()

-- Nodes within this many studs of the character get a ClickDetector
const CLICK_RADIUS = ResourceData.GATHER_RANGE * 3
-- Seconds between refreshes of which nodes have a detector
const REFRESH_TIME = 0.25
-- The water overlay covers the cast reach plus a margin, shown within this distance of a shore
const OVERLAY_SIZE = ResourceData.FISH_RANGE * 2 + 8
const OVERLAY_LIFT = 0.05
const RAY_LENGTH = 500

const ClickTargets = {}

const player = Players.LocalPlayer
const nodeHandlers: { NodeHandler } = {}
const waterHandlers: { WaterHandler } = {}
-- Spare detectors, the node each active one sits on, and the detector of each node
const free: { ClickDetector } = {}
const owners: { [ClickDetector]: Model } = {}
const detectors: { [Model]: ClickDetector } = {}

const overlapParams = OverlapParams.new()
overlapParams.FilterType = Enum.RaycastFilterType.Include

local overlay: Part? = nil
local lastTouch: Vector3? = nil
local started = false

local function getRoot(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

local function getNodesFolder(): Instance?
	local wilds = workspace:FindFirstChild("Wilds")
	return wilds and wilds:FindFirstChild("Nodes")
end

local function newDetector(): ClickDetector
	local detector = Instance.new("ClickDetector")
	detector.Name = "GatherClick"
	detector.MaxActivationDistance = CLICK_RADIUS
	detector.MouseClick:Connect(function()
		local node = owners[detector]
		if node then
			for _, handler in table.clone(nodeHandlers) do
				task.spawn(handler, node)
			end
		end
	end)
	return detector
end

local function release(node: Model)
	local detector = detectors[node]
	detectors[node] = nil
	if not detector then
		return
	end
	owners[detector] = nil
	-- The node may have been destroyed (streamed out or used up) along with its detector
	if pcall(function()
		detector.Parent = nil
	end) then
		table.insert(free, detector)
	end
end

local function attach(node: Model)
	local detector = table.remove(free) or newDetector()
	owners[detector] = node
	detectors[node] = detector
	detector.Parent = node
end

local function refreshNodes(root: BasePart)
	local folder = getNodesFolder()
	local near: { [Model]: boolean } = {}
	if folder then
		overlapParams.FilterDescendantsInstances = { folder }
		for _, part in workspace:GetPartBoundsInRadius(root.Position, CLICK_RADIUS, overlapParams) do
			local hit: Instance? = part
			while hit and hit.Parent ~= folder do
				hit = hit.Parent
			end
			if hit and hit:IsA("Model") then
				near[hit] = true
			end
		end
	end

	for node, detector in detectors do
		if not near[node] or detector.Parent ~= node then
			release(node)
		end
	end
	for node in near do
		if not detectors[node] then
			attach(node)
		end
	end
end

local function getOverlay(): Part
	if overlay then
		return overlay
	end
	local part = Instance.new("Part")
	part.Name = "WaterOverlay"
	part.Size = Vector3.new(OVERLAY_SIZE, 0.2, OVERLAY_SIZE)
	part.Transparency = 1
	part.Anchored = true
	part.CanCollide = false
	part.CanTouch = false
	part.CastShadow = false

	local detector = Instance.new("ClickDetector")
	detector.Name = "FishClick"
	detector.MaxActivationDistance = ResourceData.FISH_RANGE + 20
	detector.MouseClick:Connect(function()
		local position = ClickTargets.GetPointer(part)
		if position then
			for _, handler in table.clone(waterHandlers) do
				task.spawn(handler, position)
			end
		end
	end)
	detector.Parent = part

	overlay = part
	return part
end

-- Only floats on the water while the character is close enough to a shore to cast
local function refreshOverlay(root: BasePart)
	local layout = WildTerrain.Find(root.Position)
	local near = false
	if layout then
		local point = WildTerrain.ToLocal(layout, root.Position)
		local shore = WildTerrain.GetWater(layout.Info.Terrain, point.X, point.Y)
		near = shore < ResourceData.FISH_RANGE
	end

	if not near or not layout then
		if overlay then
			overlay.Parent = nil
		end
		return
	end

	local part = getOverlay()
	part.CFrame =
		CFrame.new(root.Position.X, WildTerrain.GetWaterY(layout) + OVERLAY_LIFT, root.Position.Z)
	part.Parent = workspace
end

-- Where the last click/tap landed on `part`, if it was over it
function ClickTargets.GetPointer(part: BasePart): Vector3?
	local camera = workspace.CurrentCamera
	local ray = if lastTouch
			and UserInputService:GetLastInputType() == Enum.UserInputType.Touch
		then camera:ScreenPointToRay(lastTouch.X, lastTouch.Y)
		else (function()
			local mouse = UserInputService:GetMouseLocation()
			return camera:ViewportPointToRay(mouse.X, mouse.Y)
		end)()

	local params = RaycastParams.new()
	params.FilterType = Enum.RaycastFilterType.Include
	params.FilterDescendantsInstances = { part }
	local result = workspace:Raycast(ray.Origin, ray.Direction * RAY_LENGTH, params)
	return result and result.Position
end

-- Calls `handler` with the node whenever a nearby resource node is clicked; returns a disconnect
function ClickTargets.OnNode(handler: NodeHandler): () -> ()
	table.insert(nodeHandlers, handler)
	return function()
		local index = table.find(nodeHandlers, handler)
		if index then
			table.remove(nodeHandlers, index)
		end
	end
end

-- Calls `handler` with the water surface point whenever the water is clicked; returns a disconnect
function ClickTargets.OnWater(handler: WaterHandler): () -> ()
	table.insert(waterHandlers, handler)
	return function()
		local index = table.find(waterHandlers, handler)
		if index then
			table.remove(waterHandlers, index)
		end
	end
end

function ClickTargets.Start()
	if started then
		return
	end
	started = true

	UserInputService.InputBegan:Connect(function(input)
		if input.UserInputType == Enum.UserInputType.Touch then
			lastTouch = input.Position
		end
	end)

	task.spawn(function()
		while true do
			local root = getRoot()
			if root then
				refreshNodes(root)
				refreshOverlay(root)
			end
			task.wait(REFRESH_TIME)
		end
	end)
end

return ClickTargets
