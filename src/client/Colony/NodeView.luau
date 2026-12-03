--!strict

-- Hit feedback for resource nodes: the node wobbles and chips fly off with every gather, and it
-- bursts apart when it's used up
const Debris = game:GetService("Debris")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Net = require(ReplicatedStorage.Packages.Net)

type Wobble = {
	Pivot: CFrame,
	Axis: Vector3,
	Elapsed: number,
}

-- Wobble angle (radians), frequency (Hz) and length (seconds)
const WOBBLE_ANGLE = math.rad(7)
const WOBBLE_FREQUENCY = 7
const WOBBLE_TIME = 0.45
-- Chips thrown per hit, and per hit once the node breaks
const CHIPS = 5
const BREAK_CHIPS = 14
const CHIP_SPEED = 28
const CHIP_LIFETIME = 1.2

const NodeView = {}

const wobbles: { [Model]: Wobble } = {}
const rng = Random.new()
local started = false

local function getColor(node: Model?): Color3
	local part = node and node:FindFirstChildWhichIsA("BasePart", true)
	return if part then part.Color else Color3.fromRGB(150, 140, 120)
end

local function throwChips(position: Vector3, color: Color3, count: number)
	for _ = 1, count do
		local chip = Instance.new("Part")
		chip.Size = Vector3.one * rng:NextNumber(0.4, 0.9)
		chip.Color = color
		chip.Material = Enum.Material.SmoothPlastic
		chip.CanCollide = false
		chip.CanQuery = false
		chip.CanTouch = false
		chip.CFrame = CFrame.new(position + Vector3.new(0, rng:NextNumber(2, 5), 0))
		chip.AssemblyLinearVelocity = Vector3.new(
			rng:NextNumber(-1, 1),
			rng:NextNumber(0.8, 1.6),
			rng:NextNumber(-1, 1)
		) * CHIP_SPEED
		chip.AssemblyAngularVelocity =
			Vector3.new(rng:NextNumber(-10, 10), rng:NextNumber(-10, 10), 0)
		chip.Parent = workspace
		Debris:AddItem(chip, CHIP_LIFETIME)
	end
end

local function step(deltaTime: number)
	for node, wobble in wobbles do
		wobble.Elapsed += deltaTime
		local alpha = wobble.Elapsed / WOBBLE_TIME
		if alpha >= 1 or not node.Parent then
			wobbles[node] = nil
			if node.Parent then
				node:PivotTo(wobble.Pivot)
			end
			continue
		end

		local angle = WOBBLE_ANGLE
			* (1 - alpha)
			* math.sin(wobble.Elapsed * WOBBLE_FREQUENCY * 2 * math.pi)
		node:PivotTo(wobble.Pivot * CFrame.fromAxisAngle(wobble.Axis, angle))
	end
end

-- Shakes a node about a random horizontal axis (restarting any shake already playing)
function NodeView.Wobble(node: Model)
	local current = wobbles[node]
	local angle = rng:NextNumber(0, 2 * math.pi)
	wobbles[node] = {
		Pivot = if current then current.Pivot else node:GetPivot(),
		Axis = Vector3.new(math.cos(angle), 0, math.sin(angle)),
		Elapsed = 0,
	}
end

local function onHit(node: Instance?, position: Vector3, hitsLeft: number)
	local model = if node and node:IsA("Model") then node else nil
	throwChips(position, getColor(model), if hitsLeft > 0 then CHIPS else BREAK_CHIPS)

	if model and hitsLeft > 0 then
		NodeView.Wobble(model)
	end
end

function NodeView.Start()
	if started then
		return
	end
	started = true

	Net:Connect("NodeHit", onHit)
	RunService.RenderStepped:Connect(step)
end

return NodeView
