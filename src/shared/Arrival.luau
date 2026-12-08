--!strict
-- Arrival and collapse: the pure timelines behind the two cinematics.
--
-- Both are curves, not engine code: given seconds since the event they say where
-- the body is, how far the legs have reached, how hard the ground is shaking, and
-- whether the sequence is over. The server drives the hood with these numbers and
-- the client poses the legs with the same ones, so the two can never disagree.
local Arrival = {}

local CROUCH = 6 -- studs the body sits below full height while the legs unfold

local function smoothstep(t: number): number
	t = math.clamp(t, 0, 1)
	return t * t * (3 - 2 * t)
end

export type ArrivalCfg = {
	DropHeight: number,
	FallDuration: number,
	ImpactHold: number,
	EmergeDuration: number,
}

export type Frame = {
	phase: "fall" | "impact" | "emerge" | "ready",
	dropY: number, -- studs above standing height
	reach: number, -- 0 legs tucked .. 1 legs planted
	bodyLift: number, -- negative = crouched
	shake: number, -- 0..1, for the pilot's camera
	done: boolean,
}

export type DeathCfg = { Duration: number }

export type CollapseFrame = {
	reach: number, -- legs pull in as it goes down
	sink: number, -- negative, studs the body drops
	tilt: number, -- radians of forward pitch
	light: number, -- 1 lit .. 0 dead
	done: boolean,
}

function Arrival.total(cfg: ArrivalCfg): number
	return cfg.FallDuration + cfg.ImpactHold + cfg.EmergeDuration
end

-- Fall fast, hit, then unfold: three beats, no overlap, so the impact lands as a
-- moment rather than a blend.
function Arrival.frame(elapsed: number, cfg: ArrivalCfg): Frame
	local fall = cfg.FallDuration
	local impactEnd = fall + cfg.ImpactHold
	local total = impactEnd + cfg.EmergeDuration

	if elapsed < fall then
		local p = math.clamp(elapsed / fall, 0, 1)
		return {
			phase = "fall",
			dropY = cfg.DropHeight * (1 - p * p), -- accelerating, like gravity
			reach = 0,
			bodyLift = 0,
			shake = 0,
			done = false,
		}
	elseif elapsed < impactEnd then
		local p = (elapsed - fall) / cfg.ImpactHold
		return {
			phase = "impact",
			dropY = 0,
			reach = 0,
			bodyLift = -CROUCH,
			shake = 1 - p,
			done = false,
		}
	elseif elapsed < total then
		local p = (elapsed - impactEnd) / cfg.EmergeDuration
		local s = smoothstep(p)
		return {
			phase = "emerge",
			dropY = 0,
			reach = s,
			bodyLift = -CROUCH * (1 - s),
			shake = 0.12 * (1 - p),
			done = false,
		}
	end

	return { phase = "ready", dropY = 0, reach = 1, bodyLift = 0, shake = 0, done = true }
end

-- Collapse: the legs give way inward, the body settles, the eye dies last.
function Arrival.collapse(elapsed: number, cfg: DeathCfg): CollapseFrame
	local p = math.clamp(elapsed / cfg.Duration, 0, 1)
	local s = smoothstep(p)
	return {
		reach = 1 - 0.7 * s,
		sink = -9 * s,
		tilt = math.rad(20) * s,
		light = 1 - smoothstep(math.clamp((p - 0.45) / 0.55, 0, 1)),
		done = p >= 1,
	}
end

return Arrival
