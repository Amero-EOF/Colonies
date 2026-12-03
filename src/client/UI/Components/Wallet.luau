--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const vide = require(ReplicatedStorage.Packages.vide)
const Currency = require(ReplicatedStorage.Shared.Currency.Currency)
const attributeSource = require(script.Parent.Parent.attributeSource)

const create = vide.create
const source = vide.source
const cleanup = vide.cleanup

type Tier = Currency.Tier

const ICON_SIZE = 16
-- Each coin spins a full turn (two half-turn loops), then rests; tiers ripple left to right
const SPIN_FRAMES = Currency.ICON_FRAMES * 2
const SPIN_EVERY = 40 -- ticks of ICON_FRAME_SECONDS (~2.8s)
const RIPPLE = 3 -- ticks between neighbouring coins

-- The player's money as "12 [gold] 5 [silver] 3 [copper]", top right under the clock.
-- Empty tiers are hidden; no money at all shows "0 [copper]".
local function Wallet()
	local coins = attributeSource("Coins")
	local parts = function()
		return Currency.Split(tonumber(coins()) or 0)
	end

	-- Animation ticks; only changes ~14 times a second
	local tick = source(0)
	local connection = RunService.Heartbeat:Connect(function()
		local now = os.clock() // Currency.ICON_FRAME_SECONDS
		if now ~= tick() then
			tick(now)
		end
	end)
	cleanup(function()
		connection:Disconnect()
	end)

	local entries = {}
	for order, tier: Tier in Currency.TIERS do
		table.insert(
			entries,
			create("Frame")({
				Name = tier,
				LayoutOrder = order,
				AutomaticSize = Enum.AutomaticSize.X,
				Size = UDim2.fromOffset(0, ICON_SIZE),
				BackgroundTransparency = 1,
				Visible = function()
					local p = parts()
					local empty = p.Platinum + p.Gold + p.Silver + p.Copper == 0
					return p[tier] > 0 or (tier == "Copper" and empty)
				end,

				create("UIListLayout")({
					FillDirection = Enum.FillDirection.Horizontal,
					VerticalAlignment = Enum.VerticalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 3),
				}),
				create("TextLabel")({
					Name = "Amount",
					LayoutOrder = 1,
					AutomaticSize = Enum.AutomaticSize.X,
					Size = UDim2.fromOffset(0, ICON_SIZE),
					BackgroundTransparency = 1,
					TextColor3 = Currency.COLOR[tier],
					TextSize = 16,
					Font = Enum.Font.GothamMedium,
					Text = function()
						return tostring(parts()[tier])
					end,
				}),
				create("ImageLabel")({
					Name = "Icon",
					LayoutOrder = 2,
					Size = UDim2.fromOffset(ICON_SIZE, ICON_SIZE),
					BackgroundTransparency = 1,
					Image = Currency.ICON_SHEET,
					ImageRectSize = Vector2.new(Currency.ICON_SIZE, Currency.ICON_SIZE),
					ImageRectOffset = function()
						local step = (tick() - order * RIPPLE) % SPIN_EVERY
						return Currency.IconOffset(tier, if step < SPIN_FRAMES then step else 0)
					end,
					ResampleMode = Enum.ResamplerMode.Pixelated,
				}),
			})
		)
	end

	return create("Frame")({
		Name = "Wallet",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -16, 0, 44),
		Size = UDim2.fromOffset(0, 26),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundColor3 = Color3.fromRGB(30, 30, 30),
		BackgroundTransparency = 0.3,

		create("UICorner")({}),
		create("UIPadding")({
			PaddingLeft = UDim.new(0, 8),
			PaddingRight = UDim.new(0, 8),
		}),
		create("UIListLayout")({
			FillDirection = Enum.FillDirection.Horizontal,
			HorizontalAlignment = Enum.HorizontalAlignment.Right,
			VerticalAlignment = Enum.VerticalAlignment.Center,
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 8),
		}),
		entries,
	})
end

return Wallet
