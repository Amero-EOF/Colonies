--!strict

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Packages = ReplicatedStorage.Packages
const Colony = script.Parent.Parent.Parent.Colony
const Shared = ReplicatedStorage.Shared

const vide = require(Packages.vide)
const Net = require(Packages.Net)
const ResourceData = require(Shared.Resources.ResourceData)
const ClickTargets = require(Colony.ClickTargets)

const create = vide.create
const source = vide.source
const cleanup = vide.cleanup

type Props = {
	-- False while something else owns mouse clicks (e.g. building placement)
	Enabled: () -> boolean,
}

type State = "Idle" | "Casting" | "Waiting" | "Bite" | "Reeling"

const MESSAGE_TIME = 2.5
-- How far the bobber bobs while waiting, and dips on a bite
const BOB_HEIGHT = 0.15
const BITE_DIP = 0.8
-- Walking this much past the cast reach snaps the line
const REACH_TOLERANCE = 4

const player = Players.LocalPlayer

local function getRoot(): BasePart?
	local character = player.Character
	local root = character and character:FindFirstChild("HumanoidRootPart")
	return if root and root:IsA("BasePart") then root else nil
end

-- The hand the fishing line runs from (R15 or R6)
local function getHand(): BasePart?
	local character = player.Character
	local hand = character
		and (character:FindFirstChild("RightHand") or character:FindFirstChild("Right Arm"))
	return if hand and hand:IsA("BasePart") then hand else nil
end

local function createBobber(position: Vector3, hand: BasePart?): Part
	local bobber = Instance.new("Part")
	bobber.Name = "Bobber"
	bobber.Shape = Enum.PartType.Ball
	bobber.Size = Vector3.one * 0.8
	bobber.Color = Color3.fromRGB(220, 50, 40)
	bobber.Material = Enum.Material.SmoothPlastic
	bobber.Anchored = true
	bobber.CanCollide = false
	bobber.CanQuery = false
	bobber.CFrame = CFrame.new(position)

	-- Fishing line from the player's hand (the rod itself stays in the inventory)
	if hand then
		local tip = Instance.new("Attachment")
		tip.Position = Vector3.new(0, -hand.Size.Y / 2, 0)
		tip.Parent = hand
		local float = Instance.new("Attachment")
		float.Parent = bobber
		local line = Instance.new("Beam")
		line.Attachment0 = tip
		line.Attachment1 = float
		line.Width0 = 0.05
		line.Width1 = 0.05
		line.Color = ColorSequence.new(Color3.fromRGB(235, 235, 235))
		line.FaceCamera = true
		line.Parent = bobber
		bobber.Destroying:Connect(function()
			tip:Destroy()
		end)
	end

	bobber.Parent = workspace
	return bobber
end

-- Click the water (its overlay part) to cast; click it again when the bobber dips
local function Fishing(props: Props)
	local message = source("")
	local state: State = "Idle"
	local bobber: Part? = nil
	local surface = Vector3.zero
	local biteAt = 0

	local function showMessage(text: string)
		message(text)
		task.delay(MESSAGE_TIME, function()
			if message() == text then
				message("")
			end
		end)
	end

	local function reset()
		state = "Idle"
		if bobber then
			bobber:Destroy()
			bobber = nil
		end
	end

	local function cast(target: Vector3)
		state = "Casting"
		task.spawn(function()
			local ok, reason = Net:Invoke("CastLine", target)
			if state ~= "Casting" then
				return
			end
			if not ok then
				reset()
				showMessage(tostring(reason))
				return
			end
			state = "Waiting"
			surface = target
			bobber = createBobber(target, getHand())
			showMessage("Waiting for a bite...")
		end)
	end

	local function reel()
		state = "Reeling"
		task.spawn(function()
			local _, result = Net:Invoke("ReelIn")
			reset()
			showMessage(tostring(result))
		end)
	end

	local connections = {
		Net:Connect("FishBite", function()
			if state == "Waiting" then
				state = "Bite"
				biteAt = os.clock()
				showMessage("Bite! Click to reel in!")
			end
		end),

		RunService.RenderStepped:Connect(function()
			local current = bobber
			if not current then
				return
			end

			-- Walking away snaps the line, as does leaving it in too long after a bite
			local root = getRoot()
			local offset = if root then surface - root.Position else Vector3.zero
			if
				not root
				or Vector2.new(offset.X, offset.Z).Magnitude
					> ResourceData.FISH_RANGE + REACH_TOLERANCE
			then
				Net:RemoteEvent("CancelFishing"):FireServer()
				reset()
				showMessage("Line snapped")
				return
			end
			if state == "Bite" and os.clock() - biteAt > ResourceData.BITE_WINDOW + 0.5 then
				Net:RemoteEvent("CancelFishing"):FireServer()
				reset()
				showMessage("It got away...")
				return
			end

			local bob = if state == "Bite"
				then -BITE_DIP * math.abs(math.sin(os.clock() * 18))
				else BOB_HEIGHT * math.sin(os.clock() * 3)
			current.CFrame = CFrame.new(surface + Vector3.new(0, bob, 0))
		end),
	}

	local disconnectClick = ClickTargets.OnWater(function(target)
		if not props.Enabled() then
			return
		end
		if state == "Waiting" or state == "Bite" then
			reel()
		elseif state == "Idle" then
			cast(target)
		end
	end)

	cleanup(function()
		disconnectClick()
		for _, connection in connections do
			connection:Disconnect()
		end
		reset()
	end)

	return create("TextLabel")({
		Name = "Fishing",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = UDim2.new(0.5, 0, 1, -170),
		Size = UDim2.fromOffset(320, 24),
		BackgroundTransparency = 1,
		TextColor3 = Color3.fromRGB(180, 225, 255),
		TextStrokeTransparency = 0.4,
		TextScaled = true,
		Text = message,
		Visible = function()
			return message() ~= ""
		end,
	})
end

return Fishing
