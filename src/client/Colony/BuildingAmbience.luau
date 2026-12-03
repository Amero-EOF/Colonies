--!strict

const RunService = game:GetService("RunService")
const ReplicatedStorage = game:GetService("ReplicatedStorage")

const Shared = ReplicatedStorage.Shared

const DayCycle = require(Shared.Time.DayCycle)
const DayNight = require(script.Parent.DayNight)

-- Window panes are MeshParts named `*_glass`; chimney tops are `ChimneySmoke*` attachments in the models
const GLASS_SUFFIX = "_glass$"
const SMOKE_PREFIX = "^ChimneySmoke"
-- 4x4 flipbook (1024x1024) from assets/Textures/Particles/ChimneySmoke.lua
const SMOKE_TEXTURE = "rbxassetid://118818119919696"
const GLOW_DIM = Color3.fromRGB(70, 40, 20)
const GLOW_WARM = Color3.fromRGB(255, 160, 70)
-- Buildings light up at slightly different times around dusk
const MAX_LIGHT_DELAY_HOURS = 0.75
const UPDATE_INTERVAL = 0.2
-- Glow steps, so panes are only rewritten when the level visibly changes
const GLOW_STEPS = 20

type Pane = { Part: MeshPart, Material: Enum.Material, Color: Color3, TextureID: string }
type Entry = { Panes: { Pane }, Delay: number, Glow: number }

-- Night window glow and chimney smoke for drawn (finished) buildings
const BuildingAmbience = {}

const entries: { [Model]: Entry } = {}
local started = false

local function makeSmoke(attachment: Attachment)
	local emitter = Instance.new("ParticleEmitter")
	emitter.Name = "Smoke"
	emitter.Texture = SMOKE_TEXTURE
	emitter.FlipbookLayout = Enum.ParticleFlipbookLayout.Grid4x4
	-- One pass over the lifetime: puff, billow, dissolve
	emitter.FlipbookMode = Enum.ParticleFlipbookMode.OneShot
	emitter.Lifetime = NumberRange.new(3.5, 4.5)
	emitter.Rate = 2.5
	emitter.Speed = NumberRange.new(2.5, 3.5)
	emitter.SpreadAngle = Vector2.new(8, 8)
	emitter.Acceleration = Vector3.new(1.2, 0.4, 0.6)
	emitter.Drag = 0.4
	emitter.Size = NumberSequence.new(1.6, 5)
	emitter.Transparency = NumberSequence.new(0.1, 0.35)
	emitter.Rotation = NumberRange.new(0, 360)
	emitter.RotSpeed = NumberRange.new(-15, 15)
	emitter.Color = ColorSequence.new(Color3.fromRGB(235, 235, 240), Color3.fromRGB(190, 190, 200))
	emitter.LightInfluence = 1
	emitter.Parent = attachment
end

local function setGlow(entry: Entry, glow: number)
	entry.Glow = glow
	for _, pane in entry.Panes do
		local part = pane.Part
		if glow <= 0 then
			part.Material = pane.Material
			part.Color = pane.Color
			part.TextureID = pane.TextureID
		else
			-- The pane texture mutes Neon, so it's dropped while lit
			part.Material = Enum.Material.Neon
			part.Color = GLOW_DIM:Lerp(GLOW_WARM, glow)
			part.TextureID = ""
		end
	end
end

local function update()
	local hour = DayCycle.GetClockTime(workspace:GetServerTimeNow())
	for _, entry in entries do
		local daylight = DayNight.GetDaylight((hour - entry.Delay) % 24)
		local glow = math.round((1 - daylight) * GLOW_STEPS) / GLOW_STEPS
		if glow ~= entry.Glow then
			setGlow(entry, glow)
		end
	end
end

-- Call once a finished building's model is drawn; forgets it when the model is destroyed
function BuildingAmbience.Add(model: Model)
	local entry: Entry = { Panes = {}, Delay = math.random() * MAX_LIGHT_DELAY_HOURS, Glow = 0 }
	for _, descendant in model:GetDescendants() do
		if descendant:IsA("MeshPart") and descendant.Name:match(GLASS_SUFFIX) then
			table.insert(entry.Panes, {
				Part = descendant,
				Material = descendant.Material,
				Color = descendant.Color,
				TextureID = descendant.TextureID,
			})
		elseif descendant:IsA("Attachment") and descendant.Name:match(SMOKE_PREFIX) then
			makeSmoke(descendant)
		end
	end
	if #entry.Panes == 0 then
		return
	end
	entries[model] = entry
	model.Destroying:Once(function()
		entries[model] = nil
	end)
	update()
end

function BuildingAmbience.Start()
	if started then
		return
	end
	started = true

	local elapsed = 0
	RunService.Heartbeat:Connect(function(dt)
		elapsed += dt
		if elapsed < UPDATE_INTERVAL then
			return
		end
		elapsed = 0
		update()
	end)
end

return BuildingAmbience
