--!strict

const Lighting = game:GetService("Lighting")
const ReplicatedStorage = game:GetService("ReplicatedStorage")
const RunService = game:GetService("RunService")

const Shared = ReplicatedStorage.Shared

const DayCycle = require(Shared.Time.DayCycle)

-- Hours the sky takes to fade between day and night around NIGHT_START / NIGHT_END
const FADE_HOURS = 1.5
const DAY_BRIGHTNESS = 2
const NIGHT_BRIGHTNESS = 0.4
const DAY_AMBIENT = Color3.fromRGB(128, 128, 128)
const NIGHT_AMBIENT = Color3.fromRGB(45, 55, 95)
const NIGHT_TINT = Color3.fromRGB(170, 185, 255)
-- Lightning flashes push the outdoor ambient towards this colour and lift the colour grade
const FLASH_AMBIENT = Color3.fromRGB(215, 225, 255)
const FLASH_AMBIENT_MIX = 0.4
-- ColorCorrection brightness and tint-to-white per unit of flash
const FLASH_EXPOSURE = 0.07
const FLASH_TINT_MIX = 0.25
-- Share of the flash removed in full daylight, so strikes never blow out the day
const FLASH_DAY_DAMP = 0.75
-- The weather's ambient floor also floors the colour grade (x this), so the night tint can't crush it
const FLOOR_TINT_SCALE = 2.2

-- Weather grade layered on top of the day/night look (set every frame by WeatherView)
export type WeatherLook = {
	-- Multiplies the night/day tint
	Tint: Color3,
	-- Added to the night desaturation
	Saturation: number,
	-- Multiplies Lighting.Brightness
	Brightness: number,
	-- Multiplies Lighting.OutdoorAmbient
	Ambient: number,
	-- Extra brightness from a lightning flash (0 = none)
	Flash: number,
	-- Per-channel minimum of Lighting.OutdoorAmbient, so stormy nights keep readable silhouettes
	Floor: Color3,
}

-- Drives Lighting from the shared day cycle, so every client sees the same time of day
const DayNight = {}

local started = false
local weatherLook: WeatherLook = {
	Tint = Color3.new(1, 1, 1),
	Saturation = 0,
	Brightness = 1,
	Ambient = 1,
	Flash = 0,
	Floor = Color3.new(0, 0, 0),
}

local function multiply(a: Color3, b: Color3, scale: number): Color3
	return Color3.new(
		math.min(a.R * b.R * scale, 1),
		math.min(a.G * b.G * scale, 1),
		math.min(a.B * b.B * scale, 1)
	)
end

-- 1 in full day, 0 in full night, smooth around dusk and dawn
function DayNight.GetDaylight(hour: number): number
	local dawn = math.clamp((hour - (DayCycle.NIGHT_END - FADE_HOURS / 2)) / FADE_HOURS, 0, 1)
	local dusk = math.clamp(((DayCycle.NIGHT_START + FADE_HOURS / 2) - hour) / FADE_HOURS, 0, 1)
	return math.min(dawn, dusk)
end

-- Weather grade applied on top of the day/night cycle (one owner of the ColorCorrection, so they never fight)
function DayNight.SetWeatherLook(look: WeatherLook)
	weatherLook = look
end

function DayNight.Start()
	if started then
		return
	end
	started = true

	local tint = Instance.new("ColorCorrectionEffect")
	tint.Name = "NightTint"
	tint.Parent = Lighting

	RunService.RenderStepped:Connect(function()
		local hour = DayCycle.GetClockTime(workspace:GetServerTimeNow())
		local daylight = DayNight.GetDaylight(hour)
		Lighting.ClockTime = hour
		local look = weatherLook
		local flash = look.Flash * (1 - FLASH_DAY_DAMP * daylight)
		Lighting.Brightness = (NIGHT_BRIGHTNESS + (DAY_BRIGHTNESS - NIGHT_BRIGHTNESS) * daylight)
				* look.Brightness
			+ flash
		local ambient =
			multiply(NIGHT_AMBIENT:Lerp(DAY_AMBIENT, daylight), Color3.new(1, 1, 1), look.Ambient)
		local floor = look.Floor
		ambient = Color3.new(
			math.max(ambient.R, floor.R),
			math.max(ambient.G, floor.G),
			math.max(ambient.B, floor.B)
		)
		local white = Color3.new(1, 1, 1)
		local grade = multiply(NIGHT_TINT:Lerp(white, daylight), look.Tint, 1)
		grade = Color3.new(
			math.max(grade.R, math.min(floor.R * FLOOR_TINT_SCALE, 1)),
			math.max(grade.G, math.min(floor.G * FLOOR_TINT_SCALE, 1)),
			math.max(grade.B, math.min(floor.B * FLOOR_TINT_SCALE, 1))
		)
		if flash > 0 then
			ambient = ambient:Lerp(FLASH_AMBIENT, math.min(flash * FLASH_AMBIENT_MIX, 1))
			grade = grade:Lerp(white, math.min(flash * FLASH_TINT_MIX, 1))
		end
		Lighting.OutdoorAmbient = ambient
		tint.TintColor = grade
		tint.Brightness = flash * FLASH_EXPOSURE
		tint.Saturation = -0.3 * (1 - daylight) + look.Saturation
	end)
end

return DayNight
