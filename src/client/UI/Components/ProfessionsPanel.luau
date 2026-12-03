--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Packages = ReplicatedStorage.Packages
const Shared = ReplicatedStorage.Shared

const vide = require(Packages.vide)
const Net = require(Packages.Net)
const ItemsList = require(Shared.Inventory.ItemsList)
const ProfessionData = require(Shared.Profession.ProfessionData)
const ProfessionTypes = require(Shared.Profession.ProfessionTypes)
const ColonyStore = require(script.Parent.Parent.Parent.Colony.ColonyStore)
const WorkOrderMaterials = require(script.Parent.Parent.Parent.Colony.WorkOrderMaterials)

const create = vide.create
const source = vide.source
const show = vide.show

type Profession = ProfessionTypes.Profession
type Progress = ProfessionTypes.Progress

const TEXT_COLOR = Color3.new(1, 1, 1)
const MUTED_COLOR = Color3.fromRGB(190, 190, 190)
const ROW_COLOR = Color3.fromRGB(45, 45, 45)
const BAR_BACK_COLOR = Color3.fromRGB(25, 25, 25)
const BAR_COLOR = Color3.fromRGB(110, 170, 230)
const BUTTON_COLOR = Color3.fromRGB(70, 110, 60)
const DANGER_COLOR = Color3.fromRGB(130, 55, 55)
const DISABLED_COLOR = Color3.fromRGB(55, 55, 55)
const BUTTON_WIDTH = 96

local busy = false

local function countItem(itemType: string): number
	const id = ItemsList.GetItemId(itemType)
	return if id then WorkOrderMaterials.CountItem(ColonyStore.Inventory().Bags[1], id) else 0
end

-- Shown professions: learnable ones only (Enchanting stays hidden)
local function visible(): { Profession }
	const shown = {}
	for _, id in ProfessionData.ORDER do
		const profession = ProfessionData.PROFESSIONS[id]
		if profession.Learnable then
			table.insert(shown, profession)
		end
	end
	return shown
end

local function invoke(remote: string, arg: string)
	if busy then
		return
	end
	busy = true
	task.spawn(function()
		local ok, result = pcall(function(): string
			local _, message = Net:Invoke(remote, arg)
			return tostring(message)
		end)
		busy = false
		ColonyStore.Notify(if ok then result else "Couldn't reach the server")
	end)
end

local function label(text: string | () -> string, order: number, color: Color3, size: number)
	return create("TextLabel")({
		LayoutOrder = order,
		Size = UDim2.new(1, 0, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundTransparency = 1,
		TextColor3 = color,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		TextSize = size,
		Text = text,
	})
end

local function button(
	order: number,
	text: () -> string,
	color: Color3,
	enabled: () -> boolean,
	onClick: () -> ()
)
	return create("TextButton")({
		LayoutOrder = order,
		Size = UDim2.fromOffset(BUTTON_WIDTH, 26),
		BackgroundColor3 = function()
			return if enabled() then color else DISABLED_COLOR
		end,
		AutoButtonColor = enabled,
		TextColor3 = function()
			return if enabled() then TEXT_COLOR else MUTED_COLOR
		end,
		TextSize = 13,
		Text = text,
		Activated = function()
			if enabled() then
				onClick()
			end
		end,
		create("UICorner")({}),
	})
end

-- Level, XP bar, unlocked research, and the Use scroll / Unlearn buttons of one profession
local function professionRow(profession: Profession, order: number)
	-- Asks again before spending the Unlearn Scroll
	const confirming = source(false)

	const progress = function(): Progress?
		return ColonyStore.Professions()[profession.Id]
	end
	const scrolls = function(): number
		return if profession.ScrollItem then countItem(profession.ScrollItem) else 0
	end
	const canUnlearn = function(): boolean
		return progress() ~= nil and countItem(ProfessionData.UNLEARN_SCROLL) > 0
	end

	return create("Frame")({
		Name = profession.Id,
		LayoutOrder = order,
		Size = UDim2.new(1, -8, 0, 0),
		AutomaticSize = Enum.AutomaticSize.Y,
		BackgroundColor3 = ROW_COLOR,

		create("UICorner")({}),
		create("UIPadding")({
			PaddingLeft = UDim.new(0, 8),
			PaddingRight = UDim.new(0, 8),
			PaddingTop = UDim.new(0, 6),
			PaddingBottom = UDim.new(0, 6),
		}),
		create("UIListLayout")({ SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 4) }),

		label(function()
			const current = progress()
			const free = if profession.Free then " (free)" else ""
			if not current then
				return `{profession.Name}{free}: not learned. Ask a {profession.TeacherJob} to teach you.`
			end
			return `{profession.Name}{free}: level {current.Level}/{ProfessionData.MAX_LEVEL}`
		end, 1, TEXT_COLOR, 15),

		show(function()
			return progress() ~= nil
		end, function()
			return {
				create("Frame")({
					Name = "XpBar",
					LayoutOrder = 2,
					Size = UDim2.new(1, 0, 0, 10),
					BackgroundColor3 = BAR_BACK_COLOR,
					create("UICorner")({ CornerRadius = UDim.new(0, 4) }),
					create("Frame")({
						Size = function()
							const current = progress()
							const needed = if current
								then ProfessionData.XpToNext(current.Level)
								else 0
							const fill = if current and needed > 0 then current.Xp / needed else 1
							return UDim2.fromScale(math.clamp(fill, 0, 1), 1)
						end,
						BackgroundColor3 = BAR_COLOR,
						create("UICorner")({ CornerRadius = UDim.new(0, 4) }),
					}),
				}),
				label(function()
					const current = progress()
					if not current then
						return ""
					end
					const needed = ProfessionData.XpToNext(current.Level)
					return if needed > 0 then `{current.Xp}/{needed} XP` else "Max level"
				end, 3, MUTED_COLOR, 12),
				label(function()
					const current = progress()
					const names = {}
					const unlocked: { string } = if current then current.Research else {}
					for _, researchId in unlocked do
						const research = ProfessionData.GetResearch(profession, researchId)
						table.insert(names, if research then research.Name else researchId)
					end
					return if #names == 0
						then `Research: none yet (0/{#profession.Research})`
						else `Research ({#names}/{#profession.Research}): {table.concat(
							names,
							", "
						)}`
				end, 4, MUTED_COLOR, 13),

				create("Frame")({
					Name = "Buttons",
					LayoutOrder = 5,
					Size = UDim2.new(1, 0, 0, 26),
					BackgroundTransparency = 1,
					create("UIListLayout")({
						FillDirection = Enum.FillDirection.Horizontal,
						HorizontalAlignment = Enum.HorizontalAlignment.Right,
						SortOrder = Enum.SortOrder.LayoutOrder,
						Padding = UDim.new(0, 6),
					}),
					show(function()
						return scrolls() > 0
					end, function()
						return button(
							1,
							function()
								return `Use scroll ({scrolls()})`
							end,
							BUTTON_COLOR,
							function()
								return true
							end,
							function()
								invoke("UseResearchScroll", profession.ScrollItem :: string)
							end
						)
					end),
					button(
						2,
						function()
							return if confirming() then "Confirm?" else "Unlearn"
						end,
						DANGER_COLOR,
						canUnlearn,
						function()
							if not confirming() then
								confirming(true)
								task.delay(4, function()
									confirming(false)
								end)
								return
							end
							confirming(false)
							invoke("UnlearnProfession", profession.Id)
						end
					),
				}),
			}
		end),
	})
end

-- Colony menu "Professions" tab
local function ProfessionsPanel()
	const rows = {}
	for i, profession in visible() do
		table.insert(rows, professionRow(profession, 10 + i))
	end

	return create("ScrollingFrame")({
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.Y,
		ScrollBarThickness = 6,

		create("UIListLayout")({ SortOrder = Enum.SortOrder.LayoutOrder, Padding = UDim.new(0, 6) }),

		create("TextLabel")({
			LayoutOrder = 1,
			Size = UDim2.new(1, -8, 0, 0),
			AutomaticSize = Enum.AutomaticSize.Y,
			BackgroundTransparency = 1,
			TextColor3 = TEXT_COLOR,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextWrapped = true,
			TextSize = 15,
			Text = function()
				const used = ProfessionData.CountSlots(ColonyStore.Professions())
				return `Professions: {used}/{ProfessionData.MAX_PROFESSIONS} slots used (free ones don't count). `
					.. `Unlearn Scrolls: {countItem(ProfessionData.UNLEARN_SCROLL)}`
			end,
		}),

		rows,
	})
end

return ProfessionsPanel
