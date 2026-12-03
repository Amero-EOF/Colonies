--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const Players = game:GetService("Players")
const RunService = game:GetService("RunService")
const UserInputService = game:GetService("UserInputService")

const Shared = ReplicatedStorage.Shared
const Packages = ReplicatedStorage.Packages

const vide = require(Packages.vide)
const Net = require(Packages.Net)
const BuildingModels = require(Shared.Buildings.BuildingModels)
const BuildingPlacement = require(Shared.Buildings.BuildingPlacement)
const BuildingTypes = require(Shared.Buildings.BuildingTypes)
const ColonyTypes = require(Shared.Colony.ColonyTypes)
const PlotData = require(Shared.Plot.PlotData)
const ColonyStore = require(script.Parent.Parent.Parent.Colony.ColonyStore)
const PlacementBase = require(script.Parent.PlacementBase)

const create = vide.create
const source = vide.source
const spring = vide.spring
const effect = vide.effect
const cleanup = vide.cleanup

type BuildingId = BuildingTypes.BuildingId
type Placement = ColonyTypes.Placement

type Obstacle = BuildingPlacement.Obstacle

type Props = {
	Id: BuildingId,
	Level: number,
	-- Current plot side length
	PlotSize: number,
	OnPlaced: () -> (),
	-- The already-placed model when moving: it turns into the ghost and the preview stays solid
	Original: Model?,
	-- Leaves placement without placing (touch Cancel button); nil hides the button
	OnCancel: (() -> ())?,
}

const GHOST_TRANSPARENCY = 0.5
const SPRING_PERIOD = 0.2
const RAY_LENGTH = 5000
const BLOCKED_COLOR = Color3.fromRGB(255, 60, 60)
const REACH_COLOR = Color3.fromRGB(255, 255, 255)
const REACH_HEIGHT = 0.2
const REACH_LIFT = 0.15
const OBSTACLE_COLOR = Color3.fromRGB(255, 190, 60)
const BUTTON_SIZE = UDim2.fromOffset(120, 56)
const BUTTON_COLOR = Color3.fromRGB(40, 40, 40)
const PLACE_COLOR = Color3.fromRGB(60, 150, 70)
const CANCEL_COLOR = Color3.fromRGB(150, 60, 60)

-- Big on-screen button for touch players
local function touchButton(props: {
	Name: string,
	Text: string,
	Order: number,
	Color: Color3 | () -> Color3,
	OnPress: () -> (),
}): TextButton
	return create("TextButton")({
		Name = props.Name,
		Size = BUTTON_SIZE,
		LayoutOrder = props.Order,
		BackgroundColor3 = props.Color,
		BackgroundTransparency = 0.1,
		TextColor3 = Color3.new(1, 1, 1),
		Font = Enum.Font.GothamBold,
		TextSize = 22,
		Text = props.Text,
		Activated = props.OnPress,

		create("UICorner")({ CornerRadius = UDim.new(0, 12) }),
		create("UIStroke")({
			ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
			Color = Color3.new(1, 1, 1),
			Transparency = 0.6,
			Thickness = 2,
		}),
	}) :: TextButton
end

-- Makes a model's parts see-through locally and turns its prompts and click detectors off;
-- returns a function that restores both
local function ghostify(model: Model): () -> ()
	local saved: { [BasePart]: number } = {}
	local prompts: { [ProximityPrompt]: boolean } = {}
	local detectors: { [ClickDetector]: number } = {}
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("BasePart") then
			saved[descendant] = descendant.Transparency
			descendant.Transparency = math.max(descendant.Transparency, GHOST_TRANSPARENCY)
		elseif descendant:IsA("ProximityPrompt") then
			prompts[descendant] = descendant.Enabled
			descendant.Enabled = false
		elseif descendant:IsA("ClickDetector") then
			detectors[descendant] = descendant.MaxActivationDistance
			descendant.MaxActivationDistance = 0
		end
	end

	return function()
		for part, transparency in saved do
			part.Transparency = transparency
		end
		for prompt, enabled in prompts do
			prompt.Enabled = enabled
		end
		for detector, distance in detectors do
			detector.MaxActivationDistance = distance
		end
	end
end

-- Invisible flat ground box of `size` with a SelectionBox outline
local function makeOutlineBox(name: string, size: Vector2, parent: Instance): Part
	local box = Instance.new("Part")
	box.Name = name
	box.Anchored = true
	box.CanCollide = false
	box.CanQuery = false
	box.CanTouch = false
	box.CastShadow = false
	box.Transparency = 1
	box.Size = Vector3.new(size.X, REACH_HEIGHT, size.Y)
	box.Parent = parent

	local outline = Instance.new("SelectionBox")
	outline.Adornee = box
	outline.LineThickness = 0.15
	outline.SurfaceTransparency = 0.85
	outline.Parent = box
	return box
end

-- Plot-space half extents of an obstacle's box
local function halfExtents(obstacle: Obstacle): Vector2
	local footprint = obstacle.Footprint
	if obstacle.Placement.Rotation % 2 == 1 then
		return Vector2.new(footprint.Y, footprint.X) / 2
	end
	return footprint / 2
end

-- True when `inner`'s box lies wholly inside `outer`'s
local function contains(outer: Obstacle, inner: Obstacle): boolean
	local o, i = halfExtents(outer), halfExtents(inner)
	const EPS = 0.01
	return inner.Placement.X - i.X >= outer.Placement.X - o.X - EPS
		and inner.Placement.X + i.X <= outer.Placement.X + o.X + EPS
		and inner.Placement.Z - i.Y >= outer.Placement.Z - o.Y - EPS
		and inner.Placement.Z + i.Y <= outer.Placement.Z + o.Y + EPS
end

-- Preview that follows the mouse on the player's plot: click to place, R to rotate 90 degrees.
-- On touch screens the ghost moves to where the ground is tapped, and on-screen buttons
-- rotate, place and cancel.
local function BuildingPlacementGhost(props: Props)
	local plot = workspace:WaitForChild("MyColony"):WaitForChild("Plot") :: BasePart
	local plotSize = props.PlotSize
	-- The ground the building can ever grow into: placing keeps all of it free
	local reachSize, reachCentre = BuildingPlacement.GetReach(props.Id, props.Level)
	local original = props.Original

	local ghost = BuildingModels.Create(props.Id, props.Level)
	for _, descendant in ghost:GetDescendants() do
		if descendant:IsA("BasePart") then
			descendant.Anchored = true
			descendant.CanCollide = false
			descendant.CanQuery = false
		end
	end

	local restoreOriginal: (() -> ())? = nil
	local startX, startZ, rotation = 0, 0, 0
	if original then
		restoreOriginal = ghostify(original)

		-- Start the preview where the original stands
		local start = BuildingPlacement.FromCFrame(original:GetPivot())
		startX, startZ, rotation = start.X, start.Z, start.Rotation
	else
		ghostify(ghost)
	end
	ghost.Parent = workspace

	-- Part under the building while it's being placed/moved (see PlacementBase)
	local base = PlacementBase.Create({
		Id = props.Id,
		Level = props.Level,
		ReachSize = reachSize,
		ReachCentre = reachCentre,
		Ghost = ghost,
		Moving = original ~= nil,
	})

	local placement = source(
		BuildingPlacement.Resolve(plotSize, reachSize, startX, startZ, rotation, reachCentre)
	)
	local busy = false

	-- Other buildings on the plot the preview can't overlap
	-- (including the ground their ordered upgrades will grow into)
	-- (and the ground they could grow into at their biggest level)
	local obstacles: { Obstacle } = BuildingPlacement.GetObstacles(
		ColonyStore.Buildings(),
		ColonyStore.WorkOrders(),
		props.Id,
		true
	)

	local blocked = function(): boolean
		local current = BuildingPlacement.GetReachPlacement(props.Id, props.Level, placement())
		for _, obstacle in obstacles do
			if
				BuildingPlacement.Overlaps(
					current,
					reachSize,
					obstacle.Placement,
					obstacle.Footprint
				)
			then
				return true
			end
		end
		return false
	end

	-- Flat box outlining the building's full reach on the ground
	local reach = makeOutlineBox("PlacementReach", reachSize, workspace)
	local outline = reach:FindFirstChildOfClass("SelectionBox") :: SelectionBox

	-- Outlines of the ground other buildings hold, so it's clear where the preview can't go.
	-- Boxes inside a bigger box of the same building (its footprint inside its reach) are skipped.
	local obstacleFolder = Instance.new("Folder")
	obstacleFolder.Name = "PlacementObstacles"
	obstacleFolder.Parent = workspace
	local obstacleOutlines: { SelectionBox } = {}
	local shownObstacles: { Obstacle } = {}
	for index, obstacle in obstacles do
		local inside = false
		for otherIndex, other in obstacles do
			if
				otherIndex ~= index
				and other.Id == obstacle.Id
				and contains(other, obstacle)
				and (not contains(obstacle, other) or otherIndex < index)
			then
				inside = true
				break
			end
		end
		if inside then
			continue
		end

		local box = makeOutlineBox("Obstacle", obstacle.Footprint, obstacleFolder)
		box.CFrame = BuildingPlacement.ToCFrame(obstacle.Placement)
			* CFrame.new(0, REACH_HEIGHT / 2 + REACH_LIFT, 0)
		local boxOutline = box:FindFirstChildOfClass("SelectionBox") :: SelectionBox
		boxOutline.Color3 = OBSTACLE_COLOR
		boxOutline.SurfaceColor3 = OBSTACLE_COLOR
		table.insert(obstacleOutlines, boxOutline)
		table.insert(shownObstacles, obstacle)
	end

	-- The outlines the preview currently overlaps turn red
	effect(function()
		local current = BuildingPlacement.GetReachPlacement(props.Id, props.Level, placement())
		for index, obstacle in shownObstacles do
			local hit = BuildingPlacement.Overlaps(
				current,
				reachSize,
				obstacle.Placement,
				obstacle.Footprint
			)
			local color = if hit then BLOCKED_COLOR else OBSTACLE_COLOR
			obstacleOutlines[index].Color3 = color
			obstacleOutlines[index].SurfaceColor3 = color
		end
	end)

	local highlight = Instance.new("Highlight")
	highlight.FillColor = BLOCKED_COLOR
	highlight.OutlineColor = BLOCKED_COLOR
	highlight.FillTransparency = 0.4
	highlight.Parent = ghost

	effect(function()
		local isBlocked = blocked()
		highlight.Enabled = isBlocked
		outline.Color3 = if isBlocked then BLOCKED_COLOR else REACH_COLOR
		outline.SurfaceColor3 = outline.Color3
	end)

	-- Position and yaw spring separately: springing a whole CFrame goes through Euler XYZ
	-- angles, which tumbles the ghost on X/Z when a Y turn passes 90 degrees
	local turns = source(rotation) -- quarter turns, never wrapped so 3 -> 4 keeps spinning forward
	local animatedPosition = spring(function()
		return BuildingPlacement.ToCFrame(placement()).Position
	end, SPRING_PERIOD)
	local animatedYaw = spring(function()
		return turns() * math.pi / 2
	end, SPRING_PERIOD)
	ghost:PivotTo(BuildingPlacement.ToCFrame(placement()))

	effect(function()
		ghost:PivotTo(
			CFrame.new(animatedPosition())
				* PlotData.SURFACE.Rotation
				* CFrame.Angles(0, animatedYaw(), 0)
		)
		reach.CFrame = ghost:GetPivot()
			* CFrame.new(reachCentre.X, REACH_HEIGHT / 2 + REACH_LIFT, reachCentre.Z)
		base.Update(ghost:GetPivot(), blocked())
	end)

	local raycastParams = RaycastParams.new()
	raycastParams.FilterType = Enum.RaycastFilterType.Include
	raycastParams.FilterDescendantsInstances = { plot }

	-- Moves the ghost under a screen point (viewport coordinates, GUI inset included)
	local function moveTo(screen: Vector2)
		local camera = workspace.CurrentCamera
		local ray = camera:ViewportPointToRay(screen.X, screen.Y)
		local result = workspace:Raycast(ray.Origin, ray.Direction * RAY_LENGTH, raycastParams)
		if not result then
			return
		end

		local localPosition = PlotData.SURFACE:PointToObjectSpace(result.Position)
		local resolved = BuildingPlacement.Resolve(
			plotSize,
			reachSize,
			localPosition.X,
			localPosition.Z,
			rotation,
			reachCentre
		)
		local current = placement()
		if
			resolved.X ~= current.X
			or resolved.Z ~= current.Z
			or resolved.Rotation ~= current.Rotation
		then
			placement(resolved)
		end
	end

	local function place()
		if busy or blocked() then
			return
		end
		busy = true

		local chosen = placement()
		task.spawn(function()
			local placed =
				Net:Invoke("PlaceBuilding", props.Id, chosen.X, chosen.Z, chosen.Rotation)
			busy = false
			if placed then
				props.OnPlaced()
			end
		end)
	end

	local function rotate()
		rotation = (rotation + 1) % 4
		turns(turns() + 1)
		local current = placement()
		placement(
			BuildingPlacement.Resolve(
				plotSize,
				reachSize,
				current.X,
				current.Z,
				rotation,
				reachCentre
			)
		)
	end

	-- Mouse players: the ghost follows the pointer. Touch players: GetMouseLocation is the
	-- last touch (camera drags, the thumbstick), so the ghost only moves on a world tap.
	local function update()
		if UserInputService:GetLastInputType() == Enum.UserInputType.Touch then
			return
		end
		moveTo(UserInputService:GetMouseLocation())
	end

	local connections = {
		RunService.RenderStepped:Connect(update),
		UserInputService.TouchTapInWorld:Connect(
			function(position: Vector2, processedByUI: boolean)
				if processedByUI then
					return
				end
				-- TouchTapInWorld positions already include the top bar, like ViewportPointToRay
				moveTo(position)
			end
		),
		UserInputService.InputBegan:Connect(function(input, gameProcessed)
			if gameProcessed then
				return
			end

			if input.KeyCode == Enum.KeyCode.R then
				rotate()
				update()
			elseif input.UserInputType == Enum.UserInputType.MouseButton1 then
				place()
			end
		end),
	}

	-- Rotate / Place / Cancel buttons for touch screens
	local controls: ScreenGui? = nil
	if UserInputService.TouchEnabled then
		local isBlocked = function()
			return blocked()
		end
		local gui = create("ScreenGui")({
			Name = "PlacementControls",
			ResetOnSpawn = false,
			DisplayOrder = 5,

			create("Frame")({
				Name = "Buttons",
				AnchorPoint = Vector2.new(0.5, 1),
				Position = UDim2.new(0.5, 0, 1, -24),
				Size = UDim2.fromOffset(0, 56),
				AutomaticSize = Enum.AutomaticSize.X,
				BackgroundTransparency = 1,

				create("UIListLayout")({
					FillDirection = Enum.FillDirection.Horizontal,
					HorizontalAlignment = Enum.HorizontalAlignment.Center,
					SortOrder = Enum.SortOrder.LayoutOrder,
					Padding = UDim.new(0, 12),
				}),

				touchButton({
					Name = "Rotate",
					Text = "Rotate",
					Order = 1,
					Color = BUTTON_COLOR,
					OnPress = rotate,
				}),

				touchButton({
					Name = "Place",
					Text = "Place",
					Order = 2,
					Color = function()
						return if isBlocked() then BLOCKED_COLOR else PLACE_COLOR
					end,
					OnPress = place,
				}),

				if props.OnCancel
					then touchButton({
						Name = "Cancel",
						Text = "Cancel",
						Order = 3,
						Color = CANCEL_COLOR,
						OnPress = props.OnCancel,
					})
					else nil,
			}),
		}) :: ScreenGui
		gui.Parent = Players.LocalPlayer:WaitForChild("PlayerGui")
		controls = gui
	end

	cleanup(function()
		if controls then
			controls:Destroy()
		end
		for _, connection in connections do
			connection:Disconnect()
		end
		ghost:Destroy()
		base.Destroy()
		reach:Destroy()
		obstacleFolder:Destroy()
		if restoreOriginal then
			restoreOriginal()
		end
	end)

	return ghost
end

return BuildingPlacementGhost
