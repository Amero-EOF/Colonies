--!strict

const AssetService = game:GetService("AssetService")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared
const Colony = script.Parent

const DayCycle = require(Shared.Time.DayCycle)
const DayNight = require(Colony.DayNight)
const WeatherView = require(Colony.WeatherView)

-- Runtime effects on a Stormboat clone (driven by StormboatShip every frame):
-- sails billowing/flapping through EditableMesh (CFrame sway about the yard as the fallback),
-- the emissive glow (pulse, crackle, storm/night ramp, strike flare, fade out) and lightning
-- striking the rod/coil tips (LightningStrike* attachments) while the ship is landed in a Storm.

const SAIL_NAMES = { "SailFore", "SailMain", "SailMizzen" }
-- Root-space belly direction per sail (others: the mesh's thinnest axis)
const SAIL_BELLY: { [string]: Vector3 } = {
	SailFore = -Vector3.zAxis,
	SailMain = -Vector3.zAxis,
	SailMizzen = Vector3.xAxis,
}
-- Sail mesh updates per second, and the camera distance beyond which sails freeze
const SAIL_RATE = 25
const SAIL_RANGE = 250
-- Studs the belly breathes in/out with the gusts, and the flap amplitude calm/in a full Storm
const BILLOW = 0.35
const FLAP_CALM = 0.12
const FLAP_STORM = 0.8
-- Wave speed multiplier in a full Storm
const FLAP_SPEED_STORM = 2.6
-- Fallback sway (radians) about the yard edge, calm and extra in a Storm
const SWAY_ANGLE = math.rad(1.5)
const SWAY_STORM = math.rad(4)

-- Emission: pulse depth/speed, crackle flickers per second (calm, extra in Storm) and length,
-- strength multiplier added by a full Storm / full night, and the strike flare
const PULSE_DEPTH = 0.18
const PULSE_SPEED = 1.4
const CRACKLE_RATE = 0.8
const CRACKLE_STORM = 2.5
const CRACKLE_TIME = 0.14
const CRACKLE_BOOST = 0.9
const STORM_RAMP = 0.6
const NIGHT_RAMP = 0.5
const FLARE_STRENGTH = 4
const FLARE_TIME = 0.6
const FLARE_TINT = Color3.fromRGB(215, 235, 255)
const DEFAULT_TINT = Color3.fromRGB(110, 190, 255)
const DEFAULT_STRENGTH = 1.2

-- Lightning on the ship (landed, Storm weight >= STRIKE_WEIGHT)
const STRIKE_INTERVAL = NumberRange.new(4, 10)
const STRIKE_WEIGHT = 0.5
const TIP_LIGHT_BRIGHTNESS = 10
const TIP_LIGHT_RANGE = 40

type Sail = {
	Part: MeshPart,
	-- Rest CFrame relative to the ship's pivot
	Offset: CFrame,
	-- Yard edge in ship-root space (fallback sway axis)
	YardA: Vector3,
	YardDir: Vector3,
	Seed: number,
	Mesh: EditableMesh?,
	Ids: { number },
	Rest: { Vector3 },
	-- Per vertex: 0 at the yard .. 1 at the farthest edge, and position along the yard 0..1
	Reach: { number },
	Along: { number },
	Belly: Vector3,
}
type Glow = { Appearance: SurfaceAppearance, Tint: Color3, Strength: number, Phase: number }
type Tip = { Attachment: Attachment, Light: PointLight }

export type Fx = {
	Update: (now: number, dt: number, ship: CFrame, away: number, landed: boolean) -> (),
	Destroy: () -> (),
}

const StormboatFx = {}

-- Two "(x,y,z)" points in a YardEdge attribute, in ship-root space
local function parseYard(text: unknown): (Vector3?, Vector3?)
	if typeof(text) ~= "string" then
		return nil, nil
	end
	local points: { Vector3 } = {}
	for x, y, z in string.gmatch(text, "%(([%-%d%.]+),%s*([%-%d%.]+),%s*([%-%d%.]+)%)") do
		local px, py, pz = tonumber(x), tonumber(y), tonumber(z)
		if px and py and pz then
			table.insert(points, Vector3.new(px, py, pz))
		end
	end
	if #points >= 2 then
		return points[1], points[2]
	end
	return nil, nil
end

local function thinAxis(size: Vector3): Vector3
	if size.X <= size.Y and size.X <= size.Z then
		return Vector3.xAxis
	elseif size.Y <= size.Z then
		return Vector3.yAxis
	end
	return Vector3.zAxis
end

local function findSailPart(model: Model, name: string): MeshPart?
	local holder = model:FindFirstChild(name, true)
	if not holder then
		return nil
	end
	if holder:IsA("MeshPart") then
		return holder
	end
	local part = holder:FindFirstChildWhichIsA("MeshPart", true)
	return if part and part:IsA("MeshPart") then part else nil
end

-- Loads a sail's EditableMesh, links it to the part and measures each vertex against the yard.
-- Returns false (and leaves the part untouched) if anything fails.
local function loadSailMesh(sail: Sail, yardB: Vector3?): boolean
	local part = sail.Part
	local okMesh, mesh = pcall(function()
		return AssetService:CreateEditableMeshAsync(part.MeshContent)
	end)
	if not okMesh or not mesh then
		return false
	end
	local editable = mesh :: EditableMesh
	local okPart, linked = pcall(function()
		return AssetService:CreateMeshPartAsync(
			Content.fromObject(editable),
			{ CollisionFidelity = Enum.CollisionFidelity.Box }
		)
	end)
	if not okPart or not linked then
		editable:Destroy()
		return false
	end
	local scale = part.Size / part.MeshSize
	local ids = editable:GetVertices()
	if #ids == 0 then
		linked:Destroy()
		editable:Destroy()
		return false
	end
	local rest: { Vector3 } = table.create(#ids)
	for i, id in ids do
		rest[i] = editable:GetPosition(id)
	end

	-- Root space -> mesh space (rest offsets: the ship may have moved while this loaded)
	local function toMesh(p: Vector3): Vector3
		return sail.Offset:PointToObjectSpace(p) / scale
	end
	local bellyRoot = SAIL_BELLY[(part.Parent :: Instance).Name] or SAIL_BELLY[part.Name]
	local belly = if bellyRoot
		then (sail.Offset:VectorToObjectSpace(bellyRoot) / scale).Unit
		else thinAxis(part.MeshSize)

	-- Yard line in mesh space: the attribute's two points, else the top edge
	local a: Vector3, b: Vector3
	if yardB then
		a, b = toMesh(sail.YardA), toMesh(yardB)
	else
		local top = -math.huge
		for _, p in rest do
			top = math.max(top, p.Y)
		end
		local minX, maxX = math.huge, -math.huge
		local zSum, zCount = 0, 0
		for _, p in rest do
			if p.Y >= top - 0.05 then
				minX, maxX = math.min(minX, p.X), math.max(maxX, p.X)
				zSum += p.Z
				zCount += 1
			end
		end
		local z = zSum / math.max(zCount, 1)
		a, b = Vector3.new(minX, top, z), Vector3.new(maxX, top, z)
	end
	local yard = b - a
	local yardLength = math.max(yard.Magnitude, 1e-3)
	local dir = yard / yardLength

	local reach: { number } = table.create(#ids)
	local along: { number } = table.create(#ids)
	local farthest = 1e-3
	for i, p in rest do
		local v = p - a
		local t = v:Dot(dir)
		local perp = v - dir * t - belly * v:Dot(belly)
		reach[i] = perp.Magnitude
		along[i] = t / yardLength
		farthest = math.max(farthest, perp.Magnitude)
	end
	for i, r in reach do
		reach[i] = r / farthest
	end

	local okApply = pcall(function()
		linked.TextureContent = part.TextureContent
		part:ApplyMesh(linked)
	end)
	linked:Destroy()
	if not okApply then
		editable:Destroy()
		return false
	end
	sail.Mesh = editable
	sail.Ids = ids
	sail.Rest = rest
	sail.Reach = reach
	sail.Along = along
	sail.Belly = belly
	return true
end

function StormboatFx.new(model: Model): Fx
	local pivot = model:GetPivot()
	local rng = Random.new()
	local alive = true

	-- Sails
	local sails: { Sail } = {}
	local yardEnds: { [Sail]: Vector3? } = {}
	for index, name in SAIL_NAMES do
		local part = findSailPart(model, name)
		if not part then
			continue
		end
		local holder = model:FindFirstChild(name, true)
		local yardA, yardB = parseYard(if holder then holder:GetAttribute("YardEdge") else nil)
		local offset = pivot:ToObjectSpace(part.CFrame)
		local fromAttribute = yardA ~= nil and yardB ~= nil
		-- Without attribute points: the part's top edge along its X
		local a = yardA
			or offset:PointToWorldSpace(Vector3.new(-part.Size.X / 2, part.Size.Y / 2, 0))
		local b = yardB
			or offset:PointToWorldSpace(Vector3.new(part.Size.X / 2, part.Size.Y / 2, 0))
		local sail: Sail = {
			Part = part,
			Offset = offset,
			YardA = a,
			YardDir = if (b - a).Magnitude > 1e-3 then (b - a).Unit else Vector3.xAxis,
			Seed = index * 1.7,
			Mesh = nil,
			Ids = {},
			Rest = {},
			Reach = {},
			Along = {},
			Belly = Vector3.zAxis,
		}
		-- The top-edge default is measured from the mesh itself; only attribute points are passed
		yardEnds[sail] = if fromAttribute then b else nil
		table.insert(sails, sail)
	end
	local meshesReady = false
	task.spawn(function()
		for _, sail in sails do
			if not alive then
				break
			end
			local ok, loaded = pcall(loadSailMesh, sail, yardEnds[sail])
			if not (ok and loaded) then
				warn(`[StormboatFx] EditableMesh unavailable for {sail.Part.Name}; swaying instead`)
			end
		end
		if not alive then
			for _, sail in sails do
				if sail.Mesh then
					sail.Mesh:Destroy()
					sail.Mesh = nil
				end
			end
		end
		meshesReady = true
	end)

	-- Emissive glow
	local glows: { Glow } = {}
	for _, item in model:GetDescendants() do
		if item:IsA("SurfaceAppearance") and item:GetAttribute("BaseEmissiveStrength") ~= nil then
			local tint = item:GetAttribute("BaseEmissiveTint")
			local strength = item:GetAttribute("BaseEmissiveStrength")
			table.insert(glows, {
				Appearance = item,
				Tint = if typeof(tint) == "Color3" then tint else DEFAULT_TINT,
				Strength = if typeof(strength) == "number" then strength else DEFAULT_STRENGTH,
				Phase = rng:NextNumber(0, math.pi * 2),
			})
		end
	end

	-- Strike tips
	local tips: { Tip } = {}
	for _, item in model:GetDescendants() do
		if item:IsA("Attachment") and string.match(item.Name, "^LightningStrike") then
			local light = Instance.new("PointLight")
			light.Name = "StrikeLight"
			light.Color = FLARE_TINT
			light.Range = TIP_LIGHT_RANGE
			light.Brightness = 0
			light.Shadows = false
			light.Enabled = false
			light.Parent = item
			table.insert(tips, { Attachment = item, Light = light })
		end
	end

	local sailClock = 0
	local sailWait = 0
	local nextStrike = rng:NextNumber(STRIKE_INTERVAL.Min, STRIKE_INTERVAL.Max)
	local flareAt = -math.huge
	local flareTip: Tip? = nil
	local crackleAt = -math.huge
	local crackleAmp = 0

	local function updateSails(now: number, dt: number, ship: CFrame, storm: number)
		local gust = math.clamp(0.5 + math.noise(now * 0.35, 4.2) * 1.6, 0, 1)
		local flap = FLAP_CALM + (FLAP_STORM - FLAP_CALM) * storm * (0.35 + 0.65 * gust)
		sailClock += dt * (1 + (FLAP_SPEED_STORM - 1) * storm * (0.6 + 0.4 * gust))
		local t = sailClock
		local billow = BILLOW * (gust - 0.5) * 2

		-- Sway stand-in for sails without an EditableMesh (only once loading finished/failed)
		local cameraNear = (workspace.CurrentCamera.CFrame.Position - ship.Position).Magnitude
			<= SAIL_RANGE
		for _, sail in sails do
			if sail.Mesh or not meshesReady or not cameraNear then
				continue
			end
			local angle = (SWAY_ANGLE + SWAY_STORM * storm)
				* (0.7 * math.sin(t * 1.3 + sail.Seed) + 0.3 * math.sin(t * 2.9 + sail.Seed * 2))
			local a = sail.YardA
			local swing = CFrame.new(a) * CFrame.fromAxisAngle(sail.YardDir, angle) * CFrame.new(-a)
			sail.Part.CFrame = ship * swing * sail.Offset
		end

		sailWait -= dt
		if sailWait > 0 or not cameraNear then
			return
		end
		sailWait = 1 / SAIL_RATE
		for _, sail in sails do
			local mesh = sail.Mesh
			if not mesh then
				continue
			end
			local seed = sail.Seed
			local belly = sail.Belly
			local reach, along, rest = sail.Reach, sail.Along, sail.Rest
			for i, id in sail.Ids do
				local u, s = reach[i], along[i]
				local wave = 0.55 * math.sin(t * 2.1 + s * 4 - u * 3 + seed)
					+ 0.3 * math.sin(t * 3.7 - s * 7 + u * 5 + seed * 2)
					+ 0.15 * math.sin(t * 6.3 + (s + u) * 11)
				mesh:SetPosition(id, rest[i] + belly * (u ^ 1.2 * (billow + flap * wave)))
			end
		end
	end

	local function updateGlow(now: number, dt: number, away: number, storm: number)
		local night = 1 - DayNight.GetDaylight(DayCycle.GetClockTime(workspace:GetServerTimeNow()))
		if rng:NextNumber() < dt * (CRACKLE_RATE + CRACKLE_STORM * storm) then
			crackleAt = now
			crackleAmp = rng:NextNumber(0.4, 1)
		end
		local crackleAge = now - crackleAt
		local crackle = if crackleAge < CRACKLE_TIME
			then crackleAmp * (1 - crackleAge / CRACKLE_TIME) * (0.5 + 0.5 * math.sin(now * 90))
			else 0
		local flareAge = now - flareAt
		local flare = if flareAge < FLARE_TIME then (1 - flareAge / FLARE_TIME) ^ 2 else 0
		local fade = 1 - math.clamp(away, 0, 1)
		local ramp = 1 + STORM_RAMP * storm + NIGHT_RAMP * night

		for _, glow in glows do
			local pulse = 1 + PULSE_DEPTH * math.sin(now * PULSE_SPEED + glow.Phase)
			local normal = glow.Strength * pulse * ramp * (1 + CRACKLE_BOOST * crackle)
			local strength = normal + (glow.Strength * FLARE_STRENGTH - normal) * flare
			glow.Appearance.EmissiveStrength = strength * fade
			glow.Appearance.EmissiveTint =
				glow.Tint:Lerp(FLARE_TINT, math.clamp(flare + crackle * 0.3, 0, 1))
		end
		for _, tip in tips do
			local brightness = if tip == flareTip then TIP_LIGHT_BRIGHTNESS * flare else 0
			tip.Light.Enabled = brightness > 0.01
			tip.Light.Brightness = brightness
		end
	end

	local function update(now: number, dt: number, ship: CFrame, away: number, landed: boolean)
		if not alive then
			return
		end
		local storm = WeatherView.GetWeight("Storm")
		updateSails(now, dt, ship, storm)
		updateGlow(now, dt, away, storm)

		if landed and storm >= STRIKE_WEIGHT and #tips > 0 then
			nextStrike -= dt
			if nextStrike <= 0 then
				nextStrike = rng:NextNumber(STRIKE_INTERVAL.Min, STRIKE_INTERVAL.Max)
				local tip = tips[rng:NextInteger(1, #tips)]
				WeatherView.StrikeAt(tip.Attachment.WorldPosition)
				flareAt = now
				flareTip = tip
			end
		end
	end

	local function destroy()
		alive = false
		for _, sail in sails do
			if sail.Mesh then
				sail.Mesh:Destroy()
				sail.Mesh = nil
			end
		end
	end

	return { Update = update, Destroy = destroy }
end

return StormboatFx
