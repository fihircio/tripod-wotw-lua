--!strict
-- Weather: the look of the sky, as named presets.
--
-- The first version of this game set dusk once and never let go, which made the
-- whole map read as "too dark". A preset is a handful of Lighting numbers plus an
-- Atmosphere, applied in one call, so a run can start clear and moonlit, at dawn,
-- or under cloud.
local Lighting = game:GetService("Lighting")
local ReplicatedStorage = game:GetService("ReplicatedStorage")

local Config = require(ReplicatedStorage.Shared.Config)

local Weather = {}

type Preset = {
	clock: number,
	brightness: number,
	ambient: Color3,
	outdoor: Color3,
	fogColor: Color3,
	fogStart: number,
	fogEnd: number,
	diffuse: number,
	specular: number,
	density: number,
	haze: number,
	glare: number,
	hazeColor: Color3,
}

-- "clear" is the default because a moonlit night you can read beats a fog bank you
-- cannot. Fog goes a long way out: the horror is distance, not blindness.
local PRESETS: { [string]: Preset } = {
	clear = {
		clock = 22.2,
		brightness = 1.55,
		ambient = Color3.fromRGB(58, 64, 86),
		outdoor = Color3.fromRGB(96, 104, 132),
		fogColor = Color3.fromRGB(24, 30, 48),
		fogStart = 700,
		fogEnd = 3400,
		diffuse = 0.6,
		specular = 0.4,
		density = 0.22,
		haze = 1.1,
		glare = 0.35,
		hazeColor = Color3.fromRGB(120, 140, 190),
	},
	dawn = {
		clock = 6.2,
		brightness = 1.6,
		ambient = Color3.fromRGB(96, 78, 74),
		outdoor = Color3.fromRGB(150, 120, 110),
		fogColor = Color3.fromRGB(150, 118, 104),
		fogStart = 260,
		fogEnd = 1800,
		diffuse = 0.7,
		specular = 0.5,
		density = 0.35,
		haze = 2.2,
		glare = 0.6,
		hazeColor = Color3.fromRGB(220, 170, 140),
	},
	overcast = {
		clock = 16.8,
		brightness = 0.95,
		ambient = Color3.fromRGB(44, 48, 54),
		outdoor = Color3.fromRGB(86, 92, 100),
		fogColor = Color3.fromRGB(58, 62, 68),
		fogStart = 160,
		fogEnd = 1100,
		diffuse = 0.35,
		specular = 0.2,
		density = 0.48,
		haze = 2.8,
		glare = 0.15,
		hazeColor = Color3.fromRGB(140, 145, 152),
	},
	dusk = {
		clock = 19.4,
		brightness = 0.75,
		ambient = Color3.fromRGB(30, 26, 30),
		outdoor = Color3.fromRGB(60, 52, 56),
		fogColor = Color3.fromRGB(34, 26, 34),
		fogStart = 120,
		fogEnd = 900,
		diffuse = 0.3,
		specular = 0.2,
		density = 0.4,
		haze = 2.4,
		glare = 0.3,
		hazeColor = Color3.fromRGB(170, 120, 120),
	},
}

local currentName = "clear"

local function atmosphere(): Atmosphere
	local existing = Lighting:FindFirstChildOfClass("Atmosphere")
	if existing then
		return existing
	end
	local created = Instance.new("Atmosphere")
	created.Parent = Lighting
	return created
end

function Weather.apply(name: string)
	local preset = PRESETS[name]
	if preset == nil then
		preset = PRESETS[Config.Weather.Preset] or PRESETS.clear
	end
	currentName = name
	if PRESETS[name] == nil then
		currentName = Config.Weather.Preset
	end

	Lighting.ClockTime = preset.clock
	Lighting.Brightness = preset.brightness
	Lighting.Ambient = preset.ambient
	Lighting.OutdoorAmbient = preset.outdoor
	Lighting.FogColor = preset.fogColor
	Lighting.FogStart = preset.fogStart
	Lighting.FogEnd = preset.fogEnd
	Lighting.EnvironmentDiffuseScale = preset.diffuse
	Lighting.EnvironmentSpecularScale = preset.specular
	Lighting.GlobalShadows = true

	local air = atmosphere()
	air.Density = preset.density
	air.Haze = preset.haze
	air.Glare = preset.glare
	air.Color = preset.hazeColor
end

function Weather.current(): string
	return currentName
end

-- The next preset in the round-robin, used when the run reseeds.
function Weather.next(): string
	local cycle = Config.Weather.Cycle
	local at = table.find(cycle, currentName)
	if at == nil then
		return cycle[1] or "clear"
	end
	return cycle[at % #cycle + 1] or "clear"
end

return Weather
