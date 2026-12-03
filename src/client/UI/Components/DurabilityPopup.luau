--!strict

-- When a gathering tool in the inventory wears ("ToolWear" from GatherController), a small
-- frame slides up from the bottom of the screen, its bar drains from the old durability to the
-- new one (the lost part flashes red first), then it slides back off
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const TweenService = game:GetService("TweenService")

const Packages = ReplicatedStorage.Packages

const vide = require(Packages.vide)
const Net = require(Packages.Net)
const ItemsList = require(ReplicatedStorage.Shared.Inventory.ItemsList)

const create = vide.create
const source = vide.source
const action = vide.action
const cleanup = vide.cleanup

const HIDDEN = UDim2.new(0.5, 0, 1, 70)
const SHOWN = UDim2.new(0.5, 0, 1, -16)
const SLIDE_TIME = 0.3
const DRAIN_DELAY = 0.2
const DRAIN_TIME = 0.35
const LOST_DELAY = 0.35
const HOLD_TIME = 1.4
const FILL_COLOR = Color3.fromRGB(110, 190, 90)
const LOW_COLOR = Color3.fromRGB(220, 170, 60)
const LOST_COLOR = Color3.fromRGB(210, 60, 50)

local function tween(instance: Instance, time: number, goal: { [string]: any }, delay: number?)
	TweenService:Create(
		instance,
		TweenInfo.new(time, Enum.EasingStyle.Quad, Enum.EasingDirection.Out, 0, false, delay or 0),
		goal
	):Play()
end

local function DurabilityPopup()
	local title = source("")
	local detail = source("")

	local frame: Frame? = nil
	local fill: Frame? = nil
	local lost: Frame? = nil
	-- Bumped per wear so an older popup's slide-off doesn't hide a newer one
	local showing = 0

	local function onWear(
		itemType: string,
		before: number,
		after: number,
		max: number,
		broke: boolean
	)
		if not frame or not fill or not lost or max <= 0 then
			return
		end
		showing += 1
		local this = showing

		local id = ItemsList.GetItemId(itemType)
		title((id and ItemsList.GetDisplayName(id)) or itemType)
		detail(if broke then "Broke!" else `-{before - after}  ({after}/{max})`)

		local from = math.clamp(before / max, 0, 1)
		local to = math.clamp(after / max, 0, 1)
		fill.Size = UDim2.fromScale(from, 1)
		fill.BackgroundColor3 = if to < 0.25 then LOW_COLOR else FILL_COLOR
		lost.Size = UDim2.fromScale(from, 1)

		tween(frame, SLIDE_TIME, { Position = SHOWN })
		tween(fill, DRAIN_TIME, { Size = UDim2.fromScale(to, 1) }, SLIDE_TIME + DRAIN_DELAY)
		tween(
			lost,
			DRAIN_TIME,
			{ Size = UDim2.fromScale(to, 1) },
			SLIDE_TIME + DRAIN_DELAY + LOST_DELAY
		)

		task.delay(SLIDE_TIME + DRAIN_DELAY + LOST_DELAY + DRAIN_TIME + HOLD_TIME, function()
			if showing == this and frame then
				tween(frame, SLIDE_TIME, { Position = HIDDEN })
			end
		end)
	end

	const connection = Net:Connect("ToolWear", onWear)
	cleanup(function()
		connection:Disconnect()
	end)

	return create("Frame")({
		Name = "DurabilityPopup",
		AnchorPoint = Vector2.new(0.5, 1),
		Position = HIDDEN,
		Size = UDim2.fromOffset(240, 52),
		BackgroundColor3 = Color3.fromRGB(28, 26, 24),
		BackgroundTransparency = 0.15,

		action(function(instance)
			frame = instance :: Frame
		end),

		create("UICorner")({}),
		create("UIStroke")({ Color = Color3.fromRGB(190, 160, 90), Thickness = 1 }),

		create("TextLabel")({
			Name = "Title",
			Position = UDim2.fromOffset(10, 4),
			Size = UDim2.new(0.6, -10, 0, 20),
			BackgroundTransparency = 1,
			TextColor3 = Color3.new(1, 1, 1),
			TextXAlignment = Enum.TextXAlignment.Left,
			TextScaled = true,
			Text = title,
		}),

		create("TextLabel")({
			Name = "Detail",
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -10, 0, 6),
			Size = UDim2.new(0.4, -10, 0, 16),
			BackgroundTransparency = 1,
			TextColor3 = Color3.fromRGB(235, 140, 120),
			TextXAlignment = Enum.TextXAlignment.Right,
			TextScaled = true,
			Text = detail,
		}),

		create("Frame")({
			Name = "Bar",
			Position = UDim2.new(0, 10, 1, -20),
			Size = UDim2.new(1, -20, 0, 12),
			BackgroundColor3 = Color3.fromRGB(45, 42, 40),

			create("UICorner")({}),

			create("Frame")({
				Name = "Lost",
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = LOST_COLOR,
				ZIndex = 2,

				action(function(instance)
					lost = instance :: Frame
				end),

				create("UICorner")({}),
			}),

			create("Frame")({
				Name = "Fill",
				Size = UDim2.fromScale(1, 1),
				BackgroundColor3 = FILL_COLOR,
				ZIndex = 3,

				action(function(instance)
					fill = instance :: Frame
				end),

				create("UICorner")({}),
			}),
		}),
	})
end

return DurabilityPopup
