--!strict

const RunService = game:GetService("RunService")

-- Decaying camera shake layered on top of whatever camera script runs. The offset is undone just
-- before the camera updates and re-applied right after, so it never accumulates into the camera.
const ScreenShake = {}

type Shake = { Magnitude: number, Duration: number, Start: number, Seed: number }

const UNDO_BIND = "ScreenShakeUndo"
const APPLY_BIND = "ScreenShakeApply"
-- Noise samples per second; higher is more jittery
const FREQUENCY = 16
-- At magnitude 1
const MAX_ANGLE = math.rad(1.5)
const MAX_OFFSET = 0.3

local shakes: { Shake } = {}
local applied = CFrame.identity
local bound = false

local function undo()
	local camera = workspace.CurrentCamera
	if camera and applied ~= CFrame.identity then
		camera.CFrame *= applied:Inverse()
	end
	applied = CFrame.identity
end

local function unbind()
	bound = false
	RunService:UnbindFromRenderStep(UNDO_BIND)
	RunService:UnbindFromRenderStep(APPLY_BIND)
end

local function apply()
	local camera = workspace.CurrentCamera
	local now = os.clock()
	local t = now * FREQUENCY
	local x, y, roll = 0, 0, 0
	for i = #shakes, 1, -1 do
		local shake = shakes[i]
		local alpha = (now - shake.Start) / shake.Duration
		if alpha >= 1 then
			table.remove(shakes, i)
		else
			-- math.noise is roughly -0.5..0.5
			local strength = shake.Magnitude * (1 - alpha) * (1 - alpha) * 2
			x += math.noise(t, shake.Seed, 0) * strength
			y += math.noise(shake.Seed, t, 0) * strength
			roll += math.noise(0, shake.Seed, t) * strength
		end
	end

	if #shakes == 0 then
		unbind()
		return
	end
	if camera then
		applied = CFrame.new(x * MAX_OFFSET, y * MAX_OFFSET, 0)
			* CFrame.Angles(y * MAX_ANGLE, x * MAX_ANGLE, roll * MAX_ANGLE)
		camera.CFrame *= applied
	end
end

-- Shakes the camera; `magnitude` 1 is a strong jolt, it eases out over `duration` seconds
function ScreenShake.Shake(magnitude: number, duration: number)
	if duration <= 0 or magnitude <= 0 then
		return
	end
	table.insert(shakes, {
		Magnitude = magnitude,
		Duration = duration,
		Start = os.clock(),
		Seed = math.random() * 1000,
	})
	if not bound then
		bound = true
		local priority = Enum.RenderPriority.Camera.Value
		RunService:BindToRenderStep(UNDO_BIND, priority - 1, undo)
		RunService:BindToRenderStep(APPLY_BIND, priority + 1, apply)
	end
end

return ScreenShake
