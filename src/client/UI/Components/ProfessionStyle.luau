--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const vide = require(ReplicatedStorage.Packages.vide)

const create = vide.create
const source = vide.source

-- Shared look of the crafting and professions windows (dark leather, gold trim)
const ProfessionStyle = {}

ProfessionStyle.WINDOW_COLOR = Color3.fromRGB(28, 22, 16)
ProfessionStyle.INSET_COLOR = Color3.fromRGB(18, 14, 10)
ProfessionStyle.TRIM_COLOR = Color3.fromRGB(150, 118, 60)
ProfessionStyle.GOLD_COLOR = Color3.fromRGB(255, 209, 0)
ProfessionStyle.HEADER_COLOR = Color3.fromRGB(230, 150, 60)
ProfessionStyle.TEXT_COLOR = Color3.fromRGB(235, 225, 200)
ProfessionStyle.MUTED_COLOR = Color3.fromRGB(150, 140, 120)
ProfessionStyle.LOCKED_COLOR = Color3.fromRGB(205, 85, 70)
ProfessionStyle.GOOD_COLOR = Color3.fromRGB(120, 210, 90)
ProfessionStyle.BAR_COLOR = Color3.fromRGB(40, 90, 200)
ProfessionStyle.SELECTED_COLOR = Color3.fromRGB(120, 95, 30)
ProfessionStyle.BUTTON_COLOR = Color3.fromRGB(110, 20, 15)
ProfessionStyle.DISABLED_COLOR = Color3.fromRGB(60, 55, 50)
ProfessionStyle.FONT = Font.new("rbxasset://fonts/families/Merriweather.json")
ProfessionStyle.BOLD_FONT =
	Font.new("rbxasset://fonts/families/Merriweather.json", Enum.FontWeight.Bold)

function ProfessionStyle.Stroke(color: Color3?, thickness: number?)
	return create("UIStroke")({
		ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
		Color = color or ProfessionStyle.TRIM_COLOR,
		Thickness = thickness or 1,
	})
end

function ProfessionStyle.Label(props: {
	Name: string?,
	Text: string | () -> string,
	Size: UDim2?,
	Position: UDim2?,
	AnchorPoint: Vector2?,
	LayoutOrder: number?,
	Color: Color3 | (() -> Color3)?,
	TextSize: number?,
	Bold: boolean?,
	XAlignment: Enum.TextXAlignment?,
	AutoY: boolean?,
})
	return create("TextLabel")({
		Name = props.Name or "Label",
		Text = props.Text,
		Size = props.Size or UDim2.new(1, 0, 0, 18),
		Position = props.Position,
		AnchorPoint = props.AnchorPoint,
		LayoutOrder = props.LayoutOrder,
		AutomaticSize = if props.AutoY then Enum.AutomaticSize.Y else Enum.AutomaticSize.None,
		BackgroundTransparency = 1,
		FontFace = if props.Bold then ProfessionStyle.BOLD_FONT else ProfessionStyle.FONT,
		TextColor3 = props.Color or ProfessionStyle.TEXT_COLOR,
		TextSize = props.TextSize or 14,
		TextWrapped = props.AutoY == true,
		TextTruncate = if props.AutoY then Enum.TextTruncate.None else Enum.TextTruncate.AtEnd,
		TextXAlignment = props.XAlignment or Enum.TextXAlignment.Left,
	})
end

-- Blue fill bar with its text centred over it ("340 / 600")
function ProfessionStyle.Bar(
	props: {
		Text: () -> string,
		-- 0..1
		Fill: () -> number,
		Size: UDim2?,
		Position: UDim2?,
		LayoutOrder: number?,
	}
)
	return create("Frame")({
		Name = "XpBar",
		Size = props.Size or UDim2.new(1, 0, 0, 18),
		Position = props.Position,
		LayoutOrder = props.LayoutOrder,
		BackgroundColor3 = ProfessionStyle.INSET_COLOR,
		ProfessionStyle.Stroke(),
		create("Frame")({
			Name = "Fill",
			Size = function()
				return UDim2.fromScale(math.clamp(props.Fill(), 0, 1), 1)
			end,
			BackgroundColor3 = ProfessionStyle.BAR_COLOR,
			BorderSizePixel = 0,
			create("UIGradient")({
				Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(150, 150, 150)),
				Rotation = 90,
			}),
		}),
		create("TextLabel")({
			Name = "Text",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			FontFace = ProfessionStyle.BOLD_FONT,
			TextColor3 = Color3.new(1, 1, 1),
			TextSize = 12,
			TextStrokeTransparency = 0.4,
			Text = props.Text,
			ZIndex = 2,
		}),
	})
end

-- Dark button with a gold border; greys out while disabled
function ProfessionStyle.Button(props: {
	Name: string,
	Text: string | () -> string,
	Size: UDim2,
	Position: UDim2?,
	AnchorPoint: Vector2?,
	LayoutOrder: number?,
	Color: Color3?,
	Enabled: (() -> boolean)?,
	OnClick: () -> (),
})
	const enabled = props.Enabled or function()
		return true
	end
	return create("TextButton")({
		Name = props.Name,
		Size = props.Size,
		Position = props.Position,
		AnchorPoint = props.AnchorPoint,
		LayoutOrder = props.LayoutOrder,
		AutoButtonColor = enabled,
		BackgroundColor3 = function()
			return if enabled()
				then props.Color or ProfessionStyle.BUTTON_COLOR
				else ProfessionStyle.DISABLED_COLOR
		end,
		FontFace = ProfessionStyle.BOLD_FONT,
		TextColor3 = function()
			return if enabled() then ProfessionStyle.GOLD_COLOR else ProfessionStyle.MUTED_COLOR
		end,
		TextSize = 14,
		Text = props.Text,
		Activated = function()
			if enabled() then
				props.OnClick()
			end
		end,
		create("UICorner")({ CornerRadius = UDim.new(0, 3) }),
		ProfessionStyle.Stroke(),
	})
end

-- Top tab ("Learned" style): gold text and a lighter fill while active
function ProfessionStyle.Tab(props: {
	Text: () -> string,
	LayoutOrder: number,
	Active: () -> boolean,
	Enabled: () -> boolean,
	OnClick: () -> (),
})
	const hovered = source(false)
	return create("TextButton")({
		Name = "Tab",
		LayoutOrder = props.LayoutOrder,
		Size = UDim2.fromOffset(130, 26),
		AutoButtonColor = false,
		BackgroundColor3 = function()
			return if props.Active()
				then ProfessionStyle.SELECTED_COLOR
				elseif hovered() and props.Enabled() then Color3.fromRGB(55, 44, 28)
				else ProfessionStyle.INSET_COLOR
		end,
		FontFace = ProfessionStyle.BOLD_FONT,
		TextColor3 = function()
			return if not props.Enabled()
				then ProfessionStyle.MUTED_COLOR
				elseif props.Active() then ProfessionStyle.GOLD_COLOR
				else ProfessionStyle.TEXT_COLOR
		end,
		TextSize = 13,
		Text = props.Text,
		MouseEnter = function()
			hovered(true)
		end,
		MouseLeave = function()
			hovered(false)
		end,
		Activated = function()
			if props.Enabled() then
				props.OnClick()
			end
		end,
		create("UICorner")({ CornerRadius = UDim.new(0, 3) }),
		ProfessionStyle.Stroke(),
	})
end

-- Window frame with a title bar and a red X; children go in its "Body" frame
function ProfessionStyle.Window(props: {
	Name: string,
	Title: string | () -> string,
	Size: UDim2,
	Position: UDim2?,
	AnchorPoint: Vector2?,
	OnClose: () -> (),
	Children: { any },
})
	return create("Frame")({
		Name = props.Name,
		Size = props.Size,
		AnchorPoint = props.AnchorPoint or Vector2.new(0.5, 0.5),
		Position = props.Position or UDim2.fromScale(0.5, 0.5),
		BackgroundColor3 = ProfessionStyle.WINDOW_COLOR,
		Active = true,
		create("UICorner")({ CornerRadius = UDim.new(0, 6) }),
		ProfessionStyle.Stroke(ProfessionStyle.TRIM_COLOR, 2),

		create("Frame")({
			Name = "TitleBar",
			Size = UDim2.new(1, 0, 0, 28),
			BackgroundColor3 = ProfessionStyle.INSET_COLOR,
			create("UICorner")({ CornerRadius = UDim.new(0, 6) }),
			ProfessionStyle.Label({
				Name = "Title",
				Text = props.Title,
				Size = UDim2.fromScale(1, 1),
				Color = ProfessionStyle.GOLD_COLOR,
				TextSize = 16,
				Bold = true,
				XAlignment = Enum.TextXAlignment.Center,
			}),
			ProfessionStyle.Button({
				Name = "Close",
				Text = "X",
				Size = UDim2.fromOffset(22, 22),
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -4, 0.5, 0),
				OnClick = props.OnClose,
			}),
		}),

		create("Frame")({
			Name = "Body",
			Position = UDim2.fromOffset(10, 34),
			Size = UDim2.new(1, -20, 1, -44),
			BackgroundTransparency = 1,
			props.Children,
		}),
	})
end

-- "Iron Pickaxe" -> "IP": placeholder item icon text until items get images
function ProfessionStyle.Initials(name: string): string
	local letters = ""
	for word in string.gmatch(name, "%a+") do
		letters ..= string.sub(word, 1, 1)
		if #letters >= 2 then
			break
		end
	end
	return string.upper(letters)
end

-- Square item tile with the item's initials
function ProfessionStyle.Icon(name: string | () -> string, size: number, layoutOrder: number?)
	return create("Frame")({
		Name = "Icon",
		Size = UDim2.fromOffset(size, size),
		LayoutOrder = layoutOrder,
		BackgroundColor3 = Color3.fromRGB(45, 36, 24),
		ProfessionStyle.Stroke(ProfessionStyle.TRIM_COLOR, 2),
		create("UIGradient")({
			Color = ColorSequence.new(Color3.new(1, 1, 1), Color3.fromRGB(120, 120, 120)),
			Rotation = 90,
		}),
		create("TextLabel")({
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			FontFace = ProfessionStyle.BOLD_FONT,
			TextColor3 = ProfessionStyle.GOLD_COLOR,
			TextSize = math.floor(size * 0.4),
			Text = function()
				return ProfessionStyle.Initials(if typeof(name) == "function" then name() else name)
			end,
		}),
	})
end

return table.freeze(ProfessionStyle)
