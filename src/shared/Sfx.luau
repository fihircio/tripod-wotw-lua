--!strict
-- Sfx: which sound to play for an event, and where it comes from.
--
-- Two sources, in priority order:
--   1. an uploaded asset id in Config.Audio (the synthesised WAVs in assets/audio)
--   2. a sound bundled with the Roblox client, via rbxasset://
-- The second exists so the machine is audible before anyone has uploaded anything:
-- a game that is silent on first run teaches the player nothing about its weight.
local Sfx = {}

export type Source = {
	id: string,
	volume: number,
	speed: number,
	looped: boolean,
}

-- Bundled with every Roblox client, so these need no upload and no moderation.
-- Chosen for fit, not for novelty: a rise for awakening, an explosion for the
-- crash, a landing thud for the impact.
local BUILT_IN: { [string]: Source } = {
	awaken = { id = "rbxasset://sounds/action_get_up.mp3", volume = 0.75, speed = 0.55, looped = false },
	crash = { id = "rbxasset://sounds/impact_explosion_03.mp3", volume = 0.9, speed = 0.6, looped = false },
	impact = { id = "rbxasset://sounds/action_jump_land.mp3", volume = 0.8, speed = 0.6, looped = false },
	footfall = { id = "rbxasset://sounds/action_footsteps_plastic.mp3", volume = 0.45, speed = 0.7, looped = false },
	-- A wave arriving is a distant boom, not a note: the bundled explosion pitched
	-- right down is honest about that, and better than silence for a gameplay cue.
	horn = { id = "rbxasset://sounds/impact_explosion_03.mp3", volume = 0.55, speed = 0.35, looped = false },
}

export type AudioCfg = {
	Enabled: boolean,
	UseBuiltInFallback: boolean,
	Footfall: number,
	Beam: number,
	Horn: number,
	Awaken: number,
	Crash: number,
	FootfallVolume: number,
	BeamVolume: number,
	HornVolume: number,
	AwakenVolume: number,
	CrashVolume: number,
}

local UPLOADED: { [string]: string } = {
	footfall = "Footfall",
	beam = "Beam",
	horn = "Horn",
	awaken = "Awaken",
	crash = "Crash",
}

local function volumeFor(kind: string, cfg: AudioCfg): number
	if kind == "beam" then
		return cfg.BeamVolume
	elseif kind == "horn" then
		return cfg.HornVolume
	elseif kind == "footfall" then
		return cfg.FootfallVolume
	elseif kind == "awaken" then
		return cfg.AwakenVolume
	elseif kind == "crash" then
		return cfg.CrashVolume
	end
	return 0.8
end

-- nil means "play nothing": the feature is off, or there is no asset for it.
function Sfx.resolve(kind: string, cfg: AudioCfg): Source?
	if not cfg.Enabled then
		return nil
	end

	local field = UPLOADED[kind]
	if field ~= nil then
		local id = (cfg :: any)[field]
		if type(id) == "number" and id > 0 then
			return {
				id = "rbxassetid://" .. tostring(id),
				volume = volumeFor(kind, cfg),
				speed = 1,
				looped = kind == "beam",
			}
		end
	end

	if cfg.UseBuiltInFallback then
		local builtIn = BUILT_IN[kind]
		if builtIn ~= nil then
			return {
				id = builtIn.id,
				volume = builtIn.volume * volumeFor(kind, cfg) * 1.4,
				speed = builtIn.speed,
				looped = false,
			}
		end
	end

	return nil
end

function Sfx.kinds(): { string }
	local out: { string } = {}
	for kind in pairs(UPLOADED) do
		table.insert(out, kind)
	end
	table.sort(out)
	return out
end

return Sfx
