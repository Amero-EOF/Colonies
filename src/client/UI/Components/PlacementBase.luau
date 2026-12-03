--!strict
-- Hook for the part shown under a building while it's being placed or moved.
-- BuildingPlacement calls Create once when the preview opens, Update every time the
-- preview moves, turns or changes blocked state, and Destroy when it closes.

const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared
const VFX = ReplicatedStorage.Assets.VFX.Building.PlacementVisualizer

const BuildingTypes = require(Shared.Buildings.BuildingTypes)
const PlotData = require(Shared.Plot.PlotData)

type BuildingId = BuildingTypes.BuildingId

export type Info = {
	Id: BuildingId,
	Level: number,
	-- Ground the building can ever grow into (studs, X by Z) and its offset from the pivot
	ReachSize: Vector2,
	ReachCentre: Vector3,
	-- The preview model following the mouse
	Ghost: Model,
	-- True when moving an already-placed building, false when placing a new one
	Moving: boolean,
}

export type Hook = {
	-- pivot: the ghost's current (sprung) pivot on the plot surface
	Update: (pivot: CFrame, blocked: boolean) -> (),
	Destroy: () -> (),
}

const BASE_HEIGHT = 0.5
const RADIUS_MULTIPLIER = 1.5
-- Size of one grid cell in studs (whole number). Lines sit on plot-local multiples of this.
const CELL_STUDS = 4
-- Matches the old grid texture (288px per 48 studs): 6px per stud, 2px grey lines
const PIXELS_PER_STUD = 6
const LINE_PIXELS = 2
const LINE_COLOR = 0xFF989898 -- ABGR as written by buffer.writeu32 (opaque, 152 grey)
const MAX_IMAGE_PIXELS = 1024 -- EditableImage size limit per side
const FALLBACK_TILE_STUDS = 48 -- the old texture's tile, used if no EditableImage is allowed
const BASE_COLOR = Color3.fromRGB(120, 200, 255)
const BLOCKED_COLOR = Color3.fromRGB(255, 60, 60)
const HIGHLIGHT_FILL_TRANSPARENCY = 0.6

const AssetService = game:GetService("AssetService")

-- Fills a buffer with grid lines for a square image of `pixels` per side
local function drawGrid(pixels: number, pixelsPerCell: number): buffer
	const lineHalf = math.min(LINE_PIXELS, pixelsPerCell - 1) / 2
	local function onLine(p: number): boolean
		const m = p % pixelsPerCell
		return m < lineHalf or m >= pixelsPerCell - lineHalf
	end

	const rowBytes = pixels * 4
	const grid = buffer.create(rowBytes * pixels)
	-- Two row patterns: a full line row, and a row with only the vertical lines
	const lineRow = buffer.create(rowBytes)
	const gapRow = buffer.create(rowBytes)
	for x = 0, pixels - 1 do
		buffer.writeu32(lineRow, x * 4, LINE_COLOR)
		if onLine(x) then
			buffer.writeu32(gapRow, x * 4, LINE_COLOR)
		end
	end
	for y = 0, pixels - 1 do
		buffer.copy(grid, y * rowBytes, if onLine(y) then lineRow else gapRow)
	end
	return grid
end

-- Nearest quarter turn of a pivot on the plot (0-3)
local function quarterTurns(pivot: CFrame): number
	const look = PlotData.SURFACE:VectorToObjectSpace(pivot.LookVector)
	return math.round(math.atan2(-look.X, -look.Z) / (math.pi / 2)) % 4
end

local function Create(info: Info): Hook
	local newVFX = VFX:Clone()
	newVFX.Parent = workspace

	-- Tints the ghost building: blue while the spot is free, red while it overlaps another
	-- building. Lives on the visualizer (not the ghost) so Destroy() cleans it up.
	local highlight = Instance.new("Highlight")
	highlight.Adornee = info.Ghost
	highlight.DepthMode = Enum.HighlightDepthMode.Occluded
	highlight.FillColor = BASE_COLOR
	highlight.OutlineColor = BASE_COLOR
	highlight.FillTransparency = HIGHLIGHT_FILL_TRANSPARENCY
	highlight.Parent = newVFX

	-- The grid never moves relative to the part, so only the cut-out is ever redrawn
	local studs = math.ceil((info.ReachSize.X ^ 2 + info.ReachSize.Y ^ 2) ^ 0.5 * RADIUS_MULTIPLIER)
	-- A whole number of cells either side of the centre, so with the centre on a grid line
	-- (see Update) both edges are too
	studs = math.ceil(studs / (CELL_STUDS * 2)) * CELL_STUDS * 2
	newVFX.Size = Vector3.new(studs, BASE_HEIGHT, studs)

	const pixelsPerStud = math.min(PIXELS_PER_STUD, math.floor(MAX_IMAGE_PIXELS / studs))
	const pixels = studs * pixelsPerStud
	const image = newVFX.SurfaceGui.ImageButton
	image.AnchorPoint = Vector2.zero
	image.Position = UDim2.new()
	image.Size = UDim2.fromScale(1, 1)

	const ok, editable = pcall(AssetService.CreateEditableImage, AssetService, {
		Size = Vector2.new(pixels, pixels),
	})
	const canvas: EditableImage? = if ok then editable else nil
	const grid = drawGrid(pixels, pixelsPerStud * CELL_STUDS)
	if canvas then
		image.ScaleType = Enum.ScaleType.Stretch
		image.ImageContent = Content.fromObject(canvas)
	else
		-- No EditableImage (memory budget / API off): keep the tiled texture, no cut-out
		warn("PlacementBase: EditableImage unavailable, grid has no cut-out")
		const tile = FALLBACK_TILE_STUDS / studs
		image.TileSize = UDim2.fromScale(tile, tile)
	end

	-- Cut-out rect (pixels) last drawn, so it's only redrawn when it actually changes
	local lastHole = ""

	local function Update(pivot: CFrame, blocked: boolean)
		local color = if blocked then BLOCKED_COLOR else BASE_COLOR
		highlight.FillColor = color
		highlight.OutlineColor = color

		-- Square to the plot and snapped to whole studs, so the grid stays on the plot grid.
		-- Top face: gui X runs along -Z from the +Z edge, gui Y along +X from the -X edge.
		local centre = PlotData.SURFACE:PointToObjectSpace(pivot.Position)
		local partX = math.round(centre.X / CELL_STUDS) * CELL_STUDS
		local partZ = math.round(centre.Z / CELL_STUDS) * CELL_STUDS
		newVFX.CFrame = PlotData.SURFACE * CFrame.new(partX, 0.1, partZ)

		if not canvas then
			return
		end

		-- The building's reach, turned to the nearest quarter (the ghost springs through
		-- in-between angles; following those would redraw every frame)
		const turns = quarterTurns(pivot)
		const flat = CFrame.new(pivot.Position) * CFrame.Angles(0, turns * math.pi / 2, 0)
		const reach = PlotData.SURFACE:PointToObjectSpace((flat * CFrame.new(info.ReachCentre)).Position)
		const size = if turns % 2 == 1 then Vector2.new(info.ReachSize.Y, info.ReachSize.X) else info.ReachSize
		const half = studs / 2
		-- Rounded to whole studs so it lines up with the grid and changes rarely
		const minX = math.round(reach.X - size.X / 2 - (partX - half))
		const maxX = math.round(reach.X + size.X / 2 - (partX - half))
		const minZ = math.round((partZ + half) - (reach.Z + size.Y / 2))
		const maxZ = math.round((partZ + half) - (reach.Z - size.Y / 2))

		const key = `{minX},{maxX},{minZ},{maxZ}`
		if key == lastHole then
			return
		end
		lastHole = key

		canvas:WritePixelsBuffer(Vector2.zero, canvas.Size, grid)
		-- gui X follows Z (from the +Z edge), gui Y follows X (from the -X edge)
		const x0 = math.clamp(minZ * pixelsPerStud, 0, pixels)
		const x1 = math.clamp(maxZ * pixelsPerStud, 0, pixels)
		const y0 = math.clamp(minX * pixelsPerStud, 0, pixels)
		const y1 = math.clamp(maxX * pixelsPerStud, 0, pixels)
		if x1 > x0 and y1 > y0 then
			canvas:DrawRectangle(
				Vector2.new(x0, y0),
				Vector2.new(x1 - x0, y1 - y0),
				Color3.new(),
				1,
				Enum.ImageCombineType.Overwrite
			)
		end
	end

	local function Destroy()
		newVFX:Destroy()
		if canvas then
			canvas:Destroy()
		end
	end

	return {
		Update = Update,
		Destroy = Destroy,
	}
end

return {
	Create = Create,
}
