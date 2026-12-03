--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared

const vide = require(Packages.vide)
const Net = require(Packages.Net)
const BuildingUnlocks = require(Shared.Buildings.BuildingUnlocks)
const ColonistTypes = require(Shared.Colonist.ColonistTypes)
const HairData = require(Shared.Colonist.HairData)
const ColonistStore = require(script.Parent.Parent.Parent.Colony.ColonistStore)
const ColonyStore = require(script.Parent.Parent.Parent.Colony.ColonyStore)

const create = vide.create
const derive = vide.derive
const effect = vide.effect
const indexes = vide.indexes
const show = vide.show
const source = vide.source
const untrack = vide.untrack

type Colonist = ColonistTypes.Colonist

const TEXT_COLOR = Color3.new(1, 1, 1)
const MUTED_COLOR = Color3.fromRGB(190, 190, 190)
const BUTTON_COLOR = Color3.fromRGB(55, 55, 55)
const SELECTED_COLOR = Color3.fromRGB(70, 110, 60)

local function label(text: string, layoutOrder: number, color: Color3?)
	return create("TextLabel")({
		LayoutOrder = layoutOrder,
		Size = UDim2.new(1, 0, 0, 20),
		BackgroundTransparency = 1,
		TextColor3 = color or TEXT_COLOR,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextSize = 15,
		Font = Enum.Font.GothamMedium,
		Text = text,
	})
end

local function grid(name: string, layoutOrder: number, cell: UDim2, children: any)
	return create("Frame")({
		Name = name,
		LayoutOrder = layoutOrder,
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		create("UIGridLayout")({
			SortOrder = Enum.SortOrder.LayoutOrder,
			CellSize = cell,
			CellPadding = UDim2.fromOffset(6, 6),
		}),
		children,
	})
end

local function button(props: { [any]: any })
	props.TextColor3 = TEXT_COLOR
	props.TextSize = 13
	props.TextWrapped = true
	table.insert(props, create("UICorner")({}))
	return create("TextButton")(props)
end

-- Barbershop page: pick a colonist, then a haircut for their gender and a natural or dyed colour
local function BarbershopPanel(layoutOrder: number)
	local built = function(): boolean
		local saved = ColonyStore.GetBuilding("Barbershop")
		return saved ~= nil and BuildingUnlocks.IsBuilt(saved.Id, saved.Level)
	end

	local selectedId = source(nil :: number?)
	local style = source("")
	local color = source("")
	local busy = source(false)

	local selected = function(): Colonist?
		return ColonistStore.Get(selectedId())
	end

	-- Picking a colonist starts the draft from their current look
	effect(function()
		local colonist = ColonistStore.Get(selectedId())
		untrack(function()
			style(if colonist then colonist.HairStyle else "")
			color(if colonist then colonist.HairColor else "")
			return nil
		end)
	end)

	local styles = derive(function()
		local colonist = selected()
		return if colonist then HairData.GetStylesFor(colonist.Gender) else {}
	end)

	local function apply()
		local id = selectedId()
		if not id or busy() then
			return
		end
		busy(true)
		task.spawn(function()
			local _, message = Net:Invoke("SetColonistHair", id, style(), color())
			busy(false)
			if ColonistStore.OnMessage then
				ColonistStore.OnMessage(tostring(message))
			end
		end)
	end

	return create("Frame")({
		Name = "Barbershop",
		LayoutOrder = layoutOrder,
		Size = UDim2.fromScale(1, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,

		create("UIListLayout")({
			SortOrder = Enum.SortOrder.LayoutOrder,
			Padding = UDim.new(0, 6),
		}),

		show(function()
			return not built()
		end, function()
			return label("Finish building the Barbershop to restyle colonists.", 1, MUTED_COLOR)
		end),

		show(built, function()
			return create("Frame")({
				Name = "Content",
				LayoutOrder = 2,
				Size = UDim2.fromScale(1, 0),
				AutomaticSize = Enum.AutomaticSize.Y,
				BackgroundTransparency = 1,
				create("UIListLayout")({
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 6),
				}),

				label("Colonist", 1),
				create("ScrollingFrame")({
					Name = "Colonists",
					LayoutOrder = 2,
					Size = UDim2.new(1, 0, 0, 96),
					BackgroundTransparency = 1,
					ScrollBarThickness = 6,
					CanvasSize = UDim2.new(),
					AutomaticCanvasSize = Enum.AutomaticSize.Y,
					create("UIGridLayout")({
						SortOrder = Enum.SortOrder.LayoutOrder,
						CellSize = UDim2.new(1 / 3, -10, 0, 26),
						CellPadding = UDim2.fromOffset(6, 4),
					}),
					indexes(ColonistStore.Colonists, function(value: () -> Colonist, index: number)
						return button({
							Name = `Colonist{index}`,
							LayoutOrder = index,
							BackgroundColor3 = function()
								return if selectedId() == value().Id
									then SELECTED_COLOR
									else BUTTON_COLOR
							end,
							Text = function()
								return value().Name
							end,
							Activated = function()
								selectedId(value().Id)
							end,
						})
					end),
				}),

				show(function()
					return selected() ~= nil
				end, function()
					return create("Frame")({
						Name = "Look",
						LayoutOrder = 3,
						Size = UDim2.fromScale(1, 0),
						AutomaticSize = Enum.AutomaticSize.Y,
						BackgroundTransparency = 1,
						create("UIListLayout")({
							SortOrder = Enum.SortOrder.LayoutOrder,
							Padding = UDim.new(0, 6),
						}),

						label("Haircut", 1),
						grid(
							"Styles",
							2,
							UDim2.new(1 / 3, -4, 0, 28),
							indexes(styles, function(value: () -> HairData.HairStyle, index: number)
								return button({
									Name = `Style{index}`,
									LayoutOrder = index,
									BackgroundColor3 = function()
										return if style() == value().Id
											then SELECTED_COLOR
											else BUTTON_COLOR
									end,
									Text = function()
										return value().Name
									end,
									Activated = function()
										style(value().Id)
									end,
								})
							end)
						),

						label("Colour", 3),
						grid(
							"Colors",
							4,
							UDim2.new(0.25, -5, 0, 28),
							(function()
								local swatches = {}
								for index, info in HairData.COLORS do
									table.insert(
										swatches,
										button({
											Name = info.Id,
											LayoutOrder = index,
											BackgroundColor3 = info.Color,
											Text = info.Name,
											TextStrokeTransparency = 0.3,
											create("UIStroke")({
												ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
												Thickness = 2,
												Color = Color3.new(1, 1, 1),
												Enabled = function()
													return color() == info.Id
												end,
											}),
											Activated = function()
												color(info.Id)
											end,
										})
									)
								end
								return swatches
							end)()
						),

						button({
							Name = "Apply",
							LayoutOrder = 5,
							Size = UDim2.new(1, 0, 0, 32),
							BackgroundColor3 = SELECTED_COLOR,
							TextSize = 15,
							Text = function()
								local colonist = selected()
								if busy() then
									return "Cutting..."
								elseif
									colonist
									and colonist.HairStyle == style()
									and colonist.HairColor == color()
								then
									return "Current look"
								end
								return "Give haircut"
							end,
							Activated = apply,
						}),
					})
				end),
			})
		end),
	})
end

return BarbershopPanel
