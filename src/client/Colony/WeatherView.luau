--!strict

const Players = game:GetService("Players")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Shared = ReplicatedStorage.Shared
const Colony = script.Parent

const DayCycle = require(Shared.Time.DayCycle)
const WeatherData = require(Shared.Weather.WeatherData)
const DayNight = require(Colony.DayNight)
const WeatherAssets = require(Colony.WeatherAssets)

type WeatherLook = DayNight.WeatherLook

-- Client weather visuals for the server-wide weather (workspace attribute WeatherData.ATTRIBUTE):
-- camera-following rain/snow emitters, settling snow tiles, storm lightning, the Solar Wind aurora
-- and a lighting grade handed to DayNight. Every effect crossfades over FADE_TIME.

-- Seconds to crossfade between two weathers
const FADE_TIME = 6

-- Lighting grade per weather (blended by crossfade weight, applied by DayNight)
const LOOKS: { [string]: WeatherLook } = {
	Clear = {
		Tint = Color3.new(1, 1, 1),
		Saturation = 0,
		Brightness = 1,
		Ambient = 1,
		Flash = 0,
		Floor = Color3.new(0, 0, 0),
	},
	Rain = {
		Tint = Color3.fromRGB(215, 225, 240),
		Saturation = -0.2,
		Brightness = 0.75,
		Ambient = 0.85,
		Flash = 0,
		Floor = Color3.fromRGB(70, 78, 100),
	},
	Drought = {
		Tint = Color3.fromRGB(255, 232, 196),
		Saturation = -0.3,
		Brightness = 1.08,
		Ambient = 1.05,
		Flash = 0,
		Floor = Color3.new(0, 0, 0),
	},
	Snow = {
		Tint = Color3.fromRGB(232, 241, 255),
		Saturation = -0.15,
		Brightness = 0.95,
		Ambient = 1.1,
		Flash = 0,
		Floor = Color3.new(0, 0, 0),
	},
	Storm = {
		Tint = Color3.fromRGB(195, 203, 225),
		Saturation = -0.3,
		Brightness = 0.5,
		Ambient = 0.6,
		Flash = 0,
		-- Cool blue-grey night floor: the ship and shore stay readable as silhouettes
		Floor = Color3.fromRGB(105, 115, 145),
	},
	SolarWind = {
		Tint = Color3.new(1, 1, 1),
		Saturation = 0.05,
		Brightness = 1,
		Ambient = 1,
		Flash = 0,
		Floor = Color3.new(0, 0, 0),
	},
}
-- Terrain Clouds cover per weather (only if the place has a Clouds object; missing = keep the place's own)
const CLOUD_COVER: { [string]: number } = { Rain = 0.8, Snow = 0.75, Storm = 0.95, Drought = 0.15 }
const STORM_CLOUD_COLOR = Color3.fromRGB(120, 125, 140)

-- Rain (Rain and Storm share one emitter; Storm is faster, denser and slightly slanted by wind)
const RAIN_RATE = 320
const STORM_RATE = 850
const RAIN_SPEED = 75
const STORM_SPEED = 115
-- Small next to the fall speed: a few degrees of slant, never sideways dashes
const STORM_WIND = Vector3.new(10, 0, 4)
const RAIN_SIZE = 2.6
-- VelocityParallel lays the image's x axis along the velocity; Rain.png draws its streak along y
const RAIN_ROTATION = 90
const RAIN_COLOR = Color3.fromRGB(205, 220, 240)
-- Emitter box: side length and height above the camera
const RAIN_AREA = 110
const RAIN_HEIGHT = 40
-- Emitter orientation: LookVector = world down (right = +X, up = -Z), so EmissionDirection Front falls
const RAIN_DOWN = CFrame.fromMatrix(Vector3.zero, Vector3.xAxis, -Vector3.zAxis)
-- How far the snow box leans towards where the camera looks
const RAIN_LEAD = 20

-- Falling snow
const SNOW_RATE = 220
const SNOW_SPEED = NumberRange.new(5, 9)
const SNOW_SIZE = 0.7
const SNOW_AREA = 140
const SNOW_HEIGHT = 35
const SNOW_DRIFT = 2.5

-- Settled snow: tiles raycast onto the ground in a grid around the player
const SNOW_CELL = 5
-- Grid radius in cells (grid is (2R+1)^2 tiles)
const SNOW_RADIUS = 10
-- Seconds of snowfall to reach full cover / to melt fully once the weather changes
const SNOW_BUILD_TIME = 120
const SNOW_MELT_TIME = 45
-- Cover a client starts with when it joins during snow
const SNOW_JOIN_COVER = 0.6
const SNOW_OPACITY = 0.9
const SNOW_COLOR = Color3.fromRGB(240, 245, 255)
const SNOW_RAYS_PER_FRAME = 40
-- Tiles re-raycast per frame even when the player stands still (buildings drawn/removed later)
const SNOW_REFRESH_PER_FRAME = 6

-- Lightning (Storm only)
const STRIKE_INTERVAL = NumberRange.new(3, 9)
const STRIKE_DISTANCE = NumberRange.new(40, 160)
const BOLT_HEIGHT = 170
const BOLT_SEGMENTS = 10
const BOLT_JITTER = 9
const BOLT_WIDTH = 3.2
const BOLT_LIFETIME = 0.5
const BOLT_COLOR = Color3.fromRGB(235, 242, 255)
const BOLT_BRIGHTNESS = 8
-- Wide blue glow beams around the white core: width multiplier, colour, brightness, opacity
const BOLT_GLOW_SCALE = 4
const BOLT_GLOW_COLOR = Color3.fromRGB(120, 160, 255)
const BOLT_GLOW_BRIGHTNESS = 4
const BOLT_GLOW_OPACITY = 0.6
-- Lighting flash handed to DayNight at full bolt alpha (damped there in daylight)
const FLASH_BRIGHTNESS = 4
-- Strike light (PointLight range caps at 60) hung this high above the strike point
const FLASH_LIGHT_BRIGHTNESS = 20
const FLASH_LIGHT_RANGE = 60
const FLASH_LIGHT_HEIGHT = 20
-- Faint sheet lightning inside the clouds between strikes: interval, strength, seconds
const SHEET_INTERVAL = NumberRange.new(2, 6)
const SHEET_STRENGTH = 0.3
const SHEET_TIME = 0.4
const SHEET_CLOUD_COLOR = Color3.fromRGB(200, 210, 240)

-- Aurora (Solar Wind, at night): one long chain of beams across the northern sky per layer. The
-- chain runs horizontally; each beam's width is vertical (attachment up = +Y, FaceCamera off), so
-- the texture's U axis spans the curtain bottom (green hem) to top (violet) and V tiles along it.
type AuroraLayer = {
	Distance: number,
	-- Height of the curtain's centre line; Width is its vertical extent
	Height: number,
	Span: number,
	Width: number,
	Bend: number,
	Phase: number,
	-- Opacity multiplier and texture scroll direction (rays shimmer sideways)
	Strength: number,
	Speed: number,
}
const AURORA_LAYERS: { AuroraLayer } = {
	{
		Distance = 430,
		Height = 230,
		Span = 950,
		Width = 180,
		Bend = 150,
		Phase = 0,
		Strength = 1,
		Speed = 1,
	},
	{
		Distance = 580,
		Height = 285,
		Span = 1150,
		Width = 230,
		Bend = 200,
		Phase = 2.1,
		Strength = 0.75,
		Speed = -1,
	},
}
const AURORA_SEGMENTS = 18
-- Folds: studs the curtain sways towards/away from the viewer, waves along it (travelling ripple)
const AURORA_SWAY = 90
const AURORA_WAVES = 2.2
-- Studs the whole curtain drifts sideways, and rises/sinks
const AURORA_DRIFT = 70
const AURORA_RISE = 15
-- Radians each joint twists about the vertical (deepens the folds)
const AURORA_TWIST = 0.45
const AURORA_BRIGHTNESS = 3
-- Studs per texture tile along the curtain, and its scroll speed
const AURORA_TEXTURE_LENGTH = 110
const AURORA_TEXTURE_SPEED = 0.08
-- Transparency keypoints per beam, and the share of the chain each end fades over
const AURORA_KEYS = 6
const AURORA_EDGE = 0.2
-- Flip the attachments' up axis if the texture renders upside down (violet at the bottom)
const AURORA_FLIP = false
const AURORA_FALLBACK =
	ColorSequence.new(Color3.fromRGB(90, 255, 160), Color3.fromRGB(150, 100, 240))

const TAU = math.pi * 2

type SnowTile = {
	Part: Part,
	X: number,
	Z: number,
	Dirty: boolean,
	Valid: boolean,
	Threshold: number,
	Shown: number,
}
type Bolt = { Holder: Part, Beams: { Beam }, Glow: { Beam }, Light: PointLight, Born: number }
type AuroraChain = { Layer: AuroraLayer, Attachments: { Attachment }, Beams: { Beam } }

const WeatherView = {}

local started = false
-- Crossfade weights per weather id (filled by Start)
local weights: { [string]: number } = {}
-- Bolt from the sky onto a point (set by Start)
local strikeAt: ((target: Vector3, parent: Instance?) -> ())? = nil

local function keypoint(time: number, value: number): NumberSequenceKeypoint
	return NumberSequenceKeypoint.new(time, value)
end

local function newAnchor(name: string, parent: Instance): Part
	local part = Instance.new("Part")
	part.Name = name
	part.Anchored = true
	part.CanCollide = false
	part.CanQuery = false
	part.CanTouch = false
	part.CastShadow = false
	part.Transparency = 1
	part.Size = Vector3.new(1, 1, 1)
	part.Parent = parent
	return part
end

-- Visible alpha of a bolt by age: strike, dip, restrike, fade
local function boltAlpha(age: number): number
	if age < 0.05 then
		return 1
	elseif age < 0.09 then
		return 0.25
	elseif age < 0.14 then
		return 1
	end
	return math.max(0, 1 - (age - 0.14) / (BOLT_LIFETIME - 0.14))
end

function WeatherView.Start()
	if started then
		return
	end
	started = true

	local rng = Random.new()
	local folder = Instance.new("Folder")
	folder.Name = "WeatherFx"
	folder.Parent = workspace

	-- Crossfade weights per weather id
	local current: string = WeatherData.GetCurrent().Id
	for _, id in WeatherData.ORDER do
		weights[id] = if id == current then 1 else 0
	end
	workspace:GetAttributeChangedSignal(WeatherData.ATTRIBUTE):Connect(function()
		current = WeatherData.GetCurrent().Id
	end)

	-- Clouds (optional)
	local clouds = workspace.Terrain:FindFirstChildOfClass("Clouds")
	local baseCover = if clouds then clouds.Cover else 0
	local baseCloudColor = if clouds then clouds.Color else Color3.new(1, 1, 1)

	-- Rain emitter
	local rainPart = newAnchor("Rain", folder)
	-- Local Z is world vertical (see RAIN_DOWN), so the box is flat in local XY
	rainPart.Size = Vector3.new(RAIN_AREA, RAIN_AREA, 1)
	local rain = Instance.new("ParticleEmitter")
	rain.Name = "Rain"
	if WeatherAssets.Rain ~= "" then
		rain.Texture = WeatherAssets.Rain
	end
	rain.Shape = Enum.ParticleEmitterShape.Box
	rain.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	rain.EmissionDirection = Enum.NormalId.Front
	rain.Orientation = Enum.ParticleOrientation.VelocityParallel
	rain.Rotation = NumberRange.new(RAIN_ROTATION)
	rain.Size = NumberSequence.new(if WeatherAssets.Rain ~= "" then RAIN_SIZE else 0.25)
	rain.Transparency = NumberSequence.new({
		keypoint(0, 1),
		keypoint(0.08, 0.35),
		keypoint(0.85, 0.35),
		keypoint(1, 1),
	})
	rain.Color = ColorSequence.new(RAIN_COLOR)
	rain.LightEmission = 0.15
	rain.LightInfluence = 0.8
	rain.SpreadAngle = Vector2.new(2, 2)
	-- Drops move with the camera-following box, so fast camera moves never outrun the rain
	rain.LockedToPart = true
	rain.Rate = 0
	rain.Parent = rainPart

	-- Snow emitter
	local snowPart = newAnchor("Snow", folder)
	snowPart.Size = Vector3.new(SNOW_AREA, 1, SNOW_AREA)
	local snow = Instance.new("ParticleEmitter")
	snow.Name = "Snow"
	if WeatherAssets.Snow ~= "" then
		snow.Texture = WeatherAssets.Snow
		snow.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid2x2
		snow.FlipbookMode = Enum.ParticleFlipbookMode.Loop
		snow.FlipbookFramerate = NumberRange.new(2, 4)
		snow.FlipbookStartRandom = true
	end
	snow.Shape = Enum.ParticleEmitterShape.Box
	snow.ShapeStyle = Enum.ParticleEmitterShapeStyle.Volume
	snow.EmissionDirection = Enum.NormalId.Bottom
	snow.Speed = SNOW_SPEED
	snow.SpreadAngle = Vector2.new(20, 20)
	snow.Size = NumberSequence.new({ keypoint(0, SNOW_SIZE), keypoint(1, SNOW_SIZE) })
	snow.Transparency =
		NumberSequence.new({ keypoint(0, 1), keypoint(0.08, 0), keypoint(0.9, 0), keypoint(1, 1) })
	snow.Rotation = NumberRange.new(0, 360)
	snow.RotSpeed = NumberRange.new(-40, 40)
	snow.LightEmission = 0.2
	snow.LightInfluence = 0.7
	snow.Rate = 0
	snow.Parent = snowPart

	-- Settled snow tiles (toroidal grid: slot (i, j) always holds the world cell congruent to it)
	local snowSize = 2 * SNOW_RADIUS + 1
	local snowFolder = Instance.new("Folder")
	snowFolder.Name = "SnowCover"
	snowFolder.Parent = folder
	local tiles: { SnowTile } = {}
	local snowCover = if current == "Snow" then SNOW_JOIN_COVER else 0
	local snowShown = false
	local centerX, centerZ = math.huge, math.huge
	local refreshIndex = 0
	local rayParams = RaycastParams.new()
	rayParams.FilterType = Enum.RaycastFilterType.Exclude

	local function ensureTiles()
		if #tiles > 0 then
			return
		end
		for _ = 1, snowSize * snowSize do
			local part = Instance.new("Part")
			part.Name = "SnowTile"
			part.Anchored = true
			part.CanCollide = false
			part.CanQuery = false
			part.CanTouch = false
			part.CastShadow = false
			part.Material = Enum.Material.SmoothPlastic
			part.Color = SNOW_COLOR
			part.Size = Vector3.new(SNOW_CELL * 1.12, 0.1, SNOW_CELL * 1.12)
			part.Transparency = 1
			part.Parent = snowFolder
			table.insert(tiles, {
				Part = part,
				X = math.huge,
				Z = math.huge,
				Dirty = false,
				Valid = false,
				Threshold = 0,
				Shown = -1,
			})
		end
	end

	local function castTile(tile: SnowTile, refY: number)
		tile.Dirty = false
		tile.Valid = false
		local x, z = (tile.X + 0.5) * SNOW_CELL, (tile.Z + 0.5) * SNOW_CELL
		local result =
			workspace:Raycast(Vector3.new(x, refY + 60, z), Vector3.new(0, -160, 0), rayParams)
		if not result or result.Normal.Y < 0.5 then
			return
		end
		local hit = result.Instance
		if hit:IsA("Terrain") then
			if result.Material == Enum.Material.Water then
				return
			end
		elseif hit:IsA("BasePart") then
			if not hit.Anchored or hit.Transparency > 0.9 then
				return
			end
			local model = hit:FindFirstAncestorOfClass("Model")
			if model and model:FindFirstChildOfClass("Humanoid") then
				return
			end
		end
		local normal = result.Normal
		local right = (Vector3.xAxis - normal * normal:Dot(Vector3.xAxis)).Unit
		local lift = 0.05 + ((tile.X * 7 + tile.Z * 13) % 5) * 0.004 -- staggered so overlaps don't z-fight
		tile.Part.CFrame = CFrame.fromMatrix(result.Position + normal * lift, right, normal)
		tile.Valid = true
	end

	local function updateSnowCover(focus: Vector3)
		if snowCover <= 0 then
			if snowShown then
				snowShown = false
				for _, tile in tiles do
					tile.Part.Transparency = 1
					tile.Shown = -1
					tile.X = math.huge -- recast everything next time it snows
				end
				centerX = math.huge
			end
			return
		end
		ensureTiles()
		snowShown = true

		local cx, cz = math.floor(focus.X / SNOW_CELL), math.floor(focus.Z / SNOW_CELL)
		if cx ~= centerX or cz ~= centerZ then
			centerX, centerZ = cx, cz
			for index, tile in tiles do
				local i, j = (index - 1) % snowSize, (index - 1) // snowSize
				local x = cx - SNOW_RADIUS + (i - (cx - SNOW_RADIUS)) % snowSize
				local z = cz - SNOW_RADIUS + (j - (cz - SNOW_RADIUS)) % snowSize
				if x ~= tile.X or z ~= tile.Z then
					tile.X, tile.Z = x, z
					tile.Dirty = true
					tile.Valid = false
					tile.Threshold = math.clamp(0.35 + math.noise(x / 6, z / 6, 1.7) * 0.9, 0, 0.7)
				end
			end
		end

		local character = Players.LocalPlayer.Character
		rayParams.FilterDescendantsInstances = if character
			then { folder, character }
			else { folder }
		local casts = 0
		for _, tile in tiles do
			if casts >= SNOW_RAYS_PER_FRAME then
				break
			end
			if tile.Dirty then
				castTile(tile, focus.Y)
				tile.Shown = -1
				casts += 1
			end
		end
		for _ = 1, SNOW_REFRESH_PER_FRAME do
			refreshIndex = refreshIndex % #tiles + 1
			local tile = tiles[refreshIndex]
			if not tile.Dirty then
				castTile(tile, focus.Y)
				tile.Shown = -1
			end
		end

		for _, tile in tiles do
			local alpha = 0
			if tile.Valid then
				local dist = math.max(math.abs(tile.X - cx), math.abs(tile.Z - cz))
				local edge = math.clamp((SNOW_RADIUS + 0.5 - dist) / (SNOW_RADIUS * 0.3), 0, 1)
				alpha = math.clamp((snowCover - tile.Threshold) / 0.3, 0, 1) * edge
			end
			local step = math.floor(alpha * 20 + 0.5)
			if step ~= tile.Shown then
				tile.Shown = step
				tile.Part.Transparency = 1 - step / 20 * SNOW_OPACITY
			end
		end
	end

	-- Lightning
	local bolts: { Bolt } = {}
	local nextStrike = rng:NextNumber(STRIKE_INTERVAL.Min, STRIKE_INTERVAL.Max)
	local nextSheet = rng:NextNumber(SHEET_INTERVAL.Min, SHEET_INTERVAL.Max)
	local sheetBorn = -math.huge
	local flash = 0

	local function chain(
		holder: BasePart,
		points: { Vector3 },
		width0: number,
		width1: number,
		color: Color3,
		brightness: number,
		beams: { Beam }
	)
		local attachments: { Attachment } = {}
		for _, point in points do
			local attachment = Instance.new("Attachment")
			attachment.Position = point
			attachment.Parent = holder
			table.insert(attachments, attachment)
		end
		for i = 1, #attachments - 1 do
			local beam = Instance.new("Beam")
			beam.Attachment0 = attachments[i]
			beam.Attachment1 = attachments[i + 1]
			if WeatherAssets.Lightning ~= "" then
				beam.Texture = WeatherAssets.Lightning
			end
			beam.TextureMode = Enum.TextureMode.Stretch
			beam.FaceCamera = true
			beam.LightEmission = 1
			beam.LightInfluence = 0
			beam.Brightness = brightness
			beam.Color = ColorSequence.new(color)
			local a = (i - 1) / (#attachments - 1)
			local b = i / (#attachments - 1)
			beam.Width0 = width0 + (width1 - width0) * a
			beam.Width1 = width0 + (width1 - width0) * b
			beam.Segments = 1
			beam.Parent = holder
			table.insert(beams, beam)
		end
	end

	-- Jittered bolt from the sky down to `ground`, with a forked branch and a flash light
	local function boltTo(ground: Vector3, parent: Instance?)
		local top = ground
			+ Vector3.new(rng:NextNumber(-30, 30), BOLT_HEIGHT, rng:NextNumber(-30, 30))

		local holder = newAnchor("Bolt", parent or folder)
		holder.CFrame = CFrame.new()
		local beams: { Beam } = {}
		local points: { Vector3 } = {}
		for i = 0, BOLT_SEGMENTS do
			local point = top:Lerp(ground, i / BOLT_SEGMENTS)
			if i > 0 and i < BOLT_SEGMENTS then
				point += Vector3.new(
					rng:NextNumber(-1, 1),
					rng:NextNumber(-0.3, 0.3),
					rng:NextNumber(-1, 1)
				) * BOLT_JITTER
			end
			table.insert(points, point)
		end
		local glows: { Beam } = {}
		chain(holder, points, BOLT_WIDTH * 0.6, BOLT_WIDTH, BOLT_COLOR, BOLT_BRIGHTNESS, beams)
		chain(
			holder,
			points,
			BOLT_WIDTH * 0.6 * BOLT_GLOW_SCALE,
			BOLT_WIDTH * BOLT_GLOW_SCALE,
			BOLT_GLOW_COLOR,
			BOLT_GLOW_BRIGHTNESS,
			glows
		)

		-- One thinner branch forking off the upper half
		local fork = rng:NextInteger(2, BOLT_SEGMENTS // 2)
		local branch: { Vector3 } = { points[fork + 1] }
		local sideAngle = rng:NextNumber(0, TAU)
		local side = Vector3.new(math.cos(sideAngle), 0, math.sin(sideAngle))
		for k = 1, 4 do
			local last = branch[#branch]
			table.insert(
				branch,
				last
					+ side * rng:NextNumber(6, 12)
					+ Vector3.new(0, -BOLT_HEIGHT / BOLT_SEGMENTS * rng:NextNumber(0.6, 1.1), 0)
					+ Vector3.new(rng:NextNumber(-3, 3), 0, rng:NextNumber(-3, 3)) * k * 0.3
			)
		end
		chain(
			holder,
			branch,
			BOLT_WIDTH * 0.5,
			BOLT_WIDTH * 0.15,
			BOLT_COLOR,
			BOLT_BRIGHTNESS,
			beams
		)
		chain(
			holder,
			branch,
			BOLT_WIDTH * 0.5 * BOLT_GLOW_SCALE,
			BOLT_WIDTH * 0.15 * BOLT_GLOW_SCALE,
			BOLT_GLOW_COLOR,
			BOLT_GLOW_BRIGHTNESS,
			glows
		)

		local glow = Instance.new("Attachment")
		glow.Position = ground + Vector3.new(0, FLASH_LIGHT_HEIGHT, 0)
		glow.Parent = holder
		local light = Instance.new("PointLight")
		light.Color = BOLT_COLOR
		light.Range = FLASH_LIGHT_RANGE
		light.Brightness = FLASH_LIGHT_BRIGHTNESS
		light.Shadows = false
		light.Parent = glow

		table.insert(
			bolts,
			{ Holder = holder, Beams = beams, Glow = glows, Light = light, Born = os.clock() }
		)
	end
	strikeAt = boltTo

	-- Generic strike on the ground somewhere around the focus
	local function strike(focus: Vector3)
		local angle = rng:NextNumber(0, TAU)
		local dist = rng:NextNumber(STRIKE_DISTANCE.Min, STRIKE_DISTANCE.Max)
		local x, z = focus.X + math.cos(angle) * dist, focus.Z + math.sin(angle) * dist
		local character = Players.LocalPlayer.Character
		rayParams.FilterDescendantsInstances = if character
			then { folder, character }
			else { folder }
		local result =
			workspace:Raycast(Vector3.new(x, focus.Y + 200, z), Vector3.new(0, -500, 0), rayParams)
		boltTo(if result then result.Position else Vector3.new(x, focus.Y - 5, z))
	end

	local function updateBolts(now: number)
		flash = 0
		for i = #bolts, 1, -1 do
			local bolt = bolts[i]
			local age = now - bolt.Born
			if age >= BOLT_LIFETIME then
				bolt.Holder:Destroy()
				table.remove(bolts, i)
				continue
			end
			local alpha = boltAlpha(age)
			local transparency = NumberSequence.new(1 - alpha)
			for _, beam in bolt.Beams do
				beam.Transparency = transparency
			end
			local glowTransparency = NumberSequence.new(1 - alpha * BOLT_GLOW_OPACITY)
			for _, beam in bolt.Glow do
				beam.Transparency = glowTransparency
			end
			bolt.Light.Brightness = FLASH_LIGHT_BRIGHTNESS * alpha
			flash = math.max(flash, alpha)
		end
		-- Sheet lightning: a quick double flicker lighting the clouds from inside
		local sheetAge = now - sheetBorn
		if sheetAge < SHEET_TIME then
			local fade = 1 - sheetAge / SHEET_TIME
			local flicker = if sheetAge < 0.06 or sheetAge > 0.11 then 1 else 0.3
			flash = math.max(flash, SHEET_STRENGTH * fade * flicker)
		end
	end

	-- Aurora
	local auroraChains: { AuroraChain } = {}
	local auroraShown = false
	for _, layer in AURORA_LAYERS do
		local holder = newAnchor("Aurora", folder)
		holder.CFrame = CFrame.new()
		local attachments: { Attachment } = {}
		local beams: { Beam } = {}
		for _ = 0, AURORA_SEGMENTS do
			local attachment = Instance.new("Attachment")
			attachment.Parent = holder
			table.insert(attachments, attachment)
		end
		for i = 1, AURORA_SEGMENTS do
			local beam = Instance.new("Beam")
			beam.Attachment0 = attachments[i]
			beam.Attachment1 = attachments[i + 1]
			if WeatherAssets.Aurora ~= "" then
				beam.Texture = WeatherAssets.Aurora
				beam.Color = ColorSequence.new(Color3.new(1, 1, 1))
			else
				beam.Color = AURORA_FALLBACK
			end
			beam.TextureMode = Enum.TextureMode.Wrap
			beam.TextureLength = AURORA_TEXTURE_LENGTH
			beam.TextureSpeed = AURORA_TEXTURE_SPEED * layer.Speed
			beam.FaceCamera = false
			beam.LightEmission = 1
			beam.LightInfluence = 0
			beam.Brightness = AURORA_BRIGHTNESS
			beam.Segments = 10
			beam.Enabled = false
			beam.Parent = holder
			table.insert(beams, beam)
		end
		table.insert(auroraChains, { Layer = layer, Attachments = attachments, Beams = beams })
	end

	local function updateAurora(t: number, alpha: number, focus: Vector3)
		if alpha <= 0.005 then
			if auroraShown then
				auroraShown = false
				for _, auroraChain in auroraChains do
					for _, beam in auroraChain.Beams do
						beam.Enabled = false
					end
				end
			end
			return
		end
		auroraShown = true
		local origin = Vector3.new(focus.X, 0, focus.Z)
		local up = if AURORA_FLIP then -Vector3.yAxis else Vector3.yAxis
		for _, auroraChain in auroraChains do
			local layer = auroraChain.Layer
			local phase = layer.Phase
			local count = AURORA_SEGMENTS + 1
			local drift = AURORA_DRIFT * math.sin(t * 0.05 + phase)
			local positions: { Vector3 } = table.create(count)
			for i = 1, count do
				local u = (i - 1) / AURORA_SEGMENTS
				local x = (u - 0.5) * layer.Span + drift
				-- Folds travel along the curtain (t - u), plus a slower counter-ripple
				local wave = TAU * AURORA_WAVES * u
				local z = -layer.Distance
					+ layer.Bend * (2 * u - 1) ^ 2
					+ AURORA_SWAY
						* (math.sin(t * 0.35 - wave + phase) + 0.45 * math.sin(
							t * 0.21 + wave * 1.9 + phase * 1.3
						))
				local y = layer.Height + AURORA_RISE * math.sin(t * 0.17 + wave * 0.6 + phase)
				positions[i] = origin + Vector3.new(x, y, z)
			end
			local widths: { number } = table.create(count)
			for i = 1, count do
				local u = (i - 1) / AURORA_SEGMENTS
				local ahead = positions[math.min(i + 1, count)] - positions[math.max(i - 1, 1)]
				local flat = Vector3.new(ahead.X, 0, ahead.Z)
				local tangent = if flat.Magnitude > 1e-3 then flat.Unit else Vector3.xAxis
				local twist = AURORA_TWIST * math.sin(t * 0.33 - TAU * 1.5 * u + phase)
				local dir = CFrame.Angles(0, twist, 0):VectorToWorldSpace(tangent)
				auroraChain.Attachments[i].WorldCFrame = CFrame.fromMatrix(positions[i], dir, up)
				widths[i] = layer.Width * (0.9 + 0.15 * math.sin(t * 0.23 + TAU * 1.4 * u + phase))
			end
			for i, beam in auroraChain.Beams do
				-- Catmull-Rom style handles along each joint's tangent: smooth joins
				local length = (positions[i + 1] - positions[i]).Magnitude / 3
				beam.Enabled = true
				beam.CurveSize0 = length
				beam.CurveSize1 = length
				beam.Width0 = widths[i]
				beam.Width1 = widths[i + 1]
				local keys: { NumberSequenceKeypoint } = table.create(AURORA_KEYS + 1)
				for k = 0, AURORA_KEYS do
					local u = ((i - 1) + k / AURORA_KEYS) / AURORA_SEGMENTS
					local shimmer = 0.82
						+ 0.12 * math.sin(t * 1.3 + u * 17 + phase)
						+ 0.06 * math.sin(t * 2.7 - u * 31)
					local edge = math.clamp(math.min(u, 1 - u) / AURORA_EDGE, 0, 1)
					edge = edge * edge * (3 - 2 * edge)
					local opacity = alpha * layer.Strength * shimmer * edge
					keys[k + 1] = keypoint(k / AURORA_KEYS, 1 - math.clamp(opacity, 0, 1))
				end
				beam.Transparency = NumberSequence.new(keys)
			end
		end
	end

	RunService.RenderStepped:Connect(function(dt: number)
		local now = os.clock()

		-- Crossfade weights
		for id, w in weights do
			local target = if id == current then 1 else 0
			if w < target then
				weights[id] = math.min(target, w + dt / FADE_TIME)
			elseif w > target then
				weights[id] = math.max(target, w - dt / FADE_TIME)
			end
		end

		-- Lighting grade
		local total, r, g, b, saturation, brightness, ambient = 0, 0, 0, 0, 0, 0, 0
		local fr, fg, fb = 0, 0, 0
		local cover, coverWeight = 0, 0
		for id, w in weights do
			if w <= 0 then
				continue
			end
			local look = LOOKS[id] or LOOKS.Clear
			total += w
			r += look.Tint.R * w
			g += look.Tint.G * w
			b += look.Tint.B * w
			saturation += look.Saturation * w
			brightness += look.Brightness * w
			ambient += look.Ambient * w
			fr += look.Floor.R * w
			fg += look.Floor.G * w
			fb += look.Floor.B * w
			cover += (CLOUD_COVER[id] or baseCover) * w
			coverWeight += w
		end
		if total <= 0 then
			total, r, g, b, brightness, ambient = 1, 1, 1, 1, 1, 1
		end
		local stormWeight = weights.Storm or 0
		DayNight.SetWeatherLook({
			Tint = Color3.new(r / total, g / total, b / total),
			Saturation = saturation / total,
			Brightness = brightness / total,
			Ambient = ambient / total,
			Flash = flash * FLASH_BRIGHTNESS,
			Floor = Color3.new(fr / total, fg / total, fb / total),
		})
		if clouds and coverWeight > 0 then
			clouds.Cover = cover / coverWeight
			clouds.Color = baseCloudColor
				:Lerp(STORM_CLOUD_COLOR, stormWeight)
				:Lerp(SHEET_CLOUD_COLOR, math.min(flash, 1) * stormWeight)
		end

		-- Emitters follow the camera, leaning towards where it looks
		local camera = workspace.CurrentCamera
		local camPos = camera.CFrame.Position
		local character = Players.LocalPlayer.Character
		local root = if character then character:FindFirstChild("HumanoidRootPart") else nil
		local focus = if root and root:IsA("BasePart") then root.Position else camera.Focus.Position
		local look = camera.CFrame.LookVector
		local flatLook = Vector3.new(look.X, 0, look.Z)
		local lead = if flatLook.Magnitude > 1e-3 then flatLook.Unit * RAIN_LEAD else Vector3.zero
		local top = math.max(camPos.Y, focus.Y)
		local groundY = focus.Y - 5

		local rainWeight = (weights.Rain or 0) + stormWeight
		local stormShare = if rainWeight > 0 then stormWeight / rainWeight else 0
		local rainSpeed = RAIN_SPEED + (STORM_SPEED - RAIN_SPEED) * stormShare
		-- Rain box sits straight above the camera, always facing world down regardless of camera tilt
		local rainY = camPos.Y + RAIN_HEIGHT
		rainPart.CFrame = RAIN_DOWN + Vector3.new(camPos.X, rainY, camPos.Z)
		rain.Rate = (weights.Rain or 0) * RAIN_RATE + stormWeight * STORM_RATE
		rain.Speed = NumberRange.new(rainSpeed * 0.9, rainSpeed * 1.1)
		rain.Acceleration = STORM_WIND * stormShare
		rain.Lifetime = NumberRange.new(math.max(rainY - groundY, RAIN_HEIGHT) / rainSpeed)

		local snowWeight = weights.Snow or 0
		snowPart.CFrame = CFrame.new(focus.X + lead.X, top + SNOW_HEIGHT, focus.Z + lead.Z)
		snow.Rate = snowWeight * SNOW_RATE
		snow.Acceleration = Vector3.new(math.sin(now * 0.3), 0, math.cos(now * 0.23)) * SNOW_DRIFT
		snow.Lifetime = NumberRange.new((top + SNOW_HEIGHT - groundY) / SNOW_SPEED.Min)

		-- Settled snow builds while it snows, melts otherwise
		if current == "Snow" then
			snowCover = math.min(1, snowCover + dt / SNOW_BUILD_TIME)
		else
			snowCover = math.max(0, snowCover - dt / SNOW_MELT_TIME)
		end
		updateSnowCover(focus)

		-- Lightning
		if stormWeight > 0.5 then
			nextStrike -= dt
			if nextStrike <= 0 then
				nextStrike = rng:NextNumber(STRIKE_INTERVAL.Min, STRIKE_INTERVAL.Max) / stormWeight
				strike(focus)
			end
			nextSheet -= dt
			if nextSheet <= 0 then
				nextSheet = rng:NextNumber(SHEET_INTERVAL.Min, SHEET_INTERVAL.Max) / stormWeight
				sheetBorn = now
			end
		end
		updateBolts(now)

		-- Aurora fades in at dusk and out at dawn
		local hour = DayCycle.GetClockTime(workspace:GetServerTimeNow())
		local night = 1 - DayNight.GetDaylight(hour)
		updateAurora(now, (weights.SolarWind or 0) * night, focus)
	end)
end

-- Strikes `target` with a bolt from the sky (e.g. the Stormboat's lightning rods). The holder goes
-- in `parent` (default WeatherFx). Does nothing before Start.
function WeatherView.StrikeAt(target: Vector3, parent: Instance?)
	if strikeAt then
		strikeAt(target, parent)
	end
end

-- Current crossfade weight (0..1) of a weather id
function WeatherView.GetWeight(id: string): number
	return weights[id] or 0
end

return WeatherView
