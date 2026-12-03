--!strict

const ReplicatedStorage = game:GetService("ReplicatedStorage")
const FarmData = require(ReplicatedStorage.Shared.Farm.FarmData)

const ARC_SEGMENTS = 12
const GRASS = Color3.fromRGB(91, 127, 61)
const SOIL = Color3.fromRGB(94, 61, 43)
const RIDGE = Color3.fromRGB(121, 82, 55)

-- Split a triangle at the altitude to its longest side; the two wedges have a flat top in world Y.
local function triangle(
	parent: Model,
	pivot: CFrame,
	a: Vector3,
	b: Vector3,
	c: Vector3,
	color: Color3,
	material: Enum.Material
)
	local ab, ac, bc = b - a, c - a, c - b
	if ab.Magnitude > bc.Magnitude and ab.Magnitude >= ac.Magnitude then
		c, a = a, c
	elseif ac.Magnitude > bc.Magnitude then
		a, b = b, a
	end
	ab, ac, bc = b - a, c - a, c - b
	local right = ac:Cross(ab).Unit
	local back = bc.Unit
	local up = back:Cross(right).Unit
	local height = math.abs(ab:Dot(up))
	local thickness = 0.05
	local function emit(edge: Vector3, normal: Vector3, direction: Vector3, depth: number)
		if depth < 0.001 then
			return
		end
		local part = Instance.new("WedgePart")
		part.Size = Vector3.new(thickness, height, depth)
		part.CFrame = pivot
			* CFrame.fromMatrix(
				(a + edge) / 2 - Vector3.yAxis * (thickness / 2),
				normal,
				up,
				direction
			)
		part.Color = color
		part.Material = material
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Parent = parent
	end
	emit(b, right, back, math.abs(ab:Dot(back)))
	emit(c, -right, -back, math.abs(ac:Dot(back)))
end

local function band(
	parent: Model,
	pivot: CFrame,
	angle: number,
	inner: number,
	outer: number,
	y: number,
	clearance: number,
	color: Color3,
	material: Enum.Material
)
	local halfAngle = math.pi / FarmData.WEDGE_COUNT
	local function point(radius: number, index: number): Vector3
		local halfSpan = halfAngle - math.asin(clearance / radius)
		return FarmData.GetDirection(angle + halfSpan * (2 * index / ARC_SEGMENTS - 1)) * radius
			+ Vector3.yAxis * y
	end
	local a, b = point(inner, 0), point(outer, 0)
	for segment = 1, ARC_SEGMENTS do
		local c, d = point(inner, segment), point(outer, segment)
		triangle(parent, pivot, a, b, c, color, material)
		triangle(parent, pivot, b, d, c, color, material)
		a, b = c, d
	end
end

local function ridge(parent: Model, pivot: CFrame, angle: number, radius: number)
	-- Touching short chords keep the rows curved without using four wedges per segment.
	local halfSpan = math.pi / FarmData.WEDGE_COUNT
		- math.asin((FarmData.PATH_WIDTH / 2 + 0.45) / radius)
	local thickness = FarmData.ROW_HEIGHT - FarmData.SOIL_HEIGHT + 0.01
	local elevation = Vector3.yAxis * (FarmData.ROW_HEIGHT - thickness / 2)
	local start = FarmData.GetDirection(angle - halfSpan) * radius
	for segment = 1, ARC_SEGMENTS do
		local finish = FarmData.GetDirection(angle + halfSpan * (2 * segment / ARC_SEGMENTS - 1))
			* radius
		local centre = (start + finish) / 2 + elevation
		local part = Instance.new("Part")
		part.Size = Vector3.new(1.18, thickness, (finish - start).Magnitude)
		part.CFrame = pivot * CFrame.lookAlong(centre, finish - start)
		part.Color = RIDGE
		part.Material = Enum.Material.Ground
		part.Anchored = true
		part.CanCollide = false
		part.CanQuery = false
		part.CanTouch = false
		part.CastShadow = false
		part.Parent = parent
		start = finish
	end
end

return function(parent: Model, pivot: CFrame, level: number)
	for wedge = 1, FarmData.WEDGE_COUNT do
		local angle = FarmData.GetWedgeAngle(wedge)
		local unlocked = FarmData.IsUnlocked(wedge, level)
		local material = if unlocked then Enum.Material.Ground else Enum.Material.Grass
		local section = Instance.new("Model")
		section.Name = `Section{wedge}`
		section:SetAttribute("Tilled", unlocked)
		band(
			section,
			pivot,
			angle,
			FarmData.SOIL_INNER,
			FarmData.SOIL_OUTER,
			FarmData.SOIL_HEIGHT,
			FarmData.PATH_WIDTH / 2,
			if unlocked then SOIL else GRASS,
			material
		)
		if unlocked then
			for row = 1, FarmData.ROWS_PER_WEDGE do
				local strip = Instance.new("Model")
				strip.Name = `Row{row}`
				ridge(strip, pivot, angle, FarmData.GetRowRadius(row))
				strip.Parent = section
			end
		end
		section.Parent = parent
	end
end
