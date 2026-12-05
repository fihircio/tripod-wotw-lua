--!strict
-- Nerve: the pure decision behind "does this body run, creep, or stroll".
--
-- The whole point of the searchlight is that it changes what people do. Caught in
-- the beam a civilian bolts at full speed; in the dark it does not know where you
-- are, so it creeps, which is why sweeping a block finds more than charging it.
local Nerve = {}

local SNEAK_FACTOR = 0.45
local WANDER_FACTOR = 0.3

export type Mode = "flee" | "sneak" | "wander"

function Nerve.mode(lit: boolean, distance: number, fleeRadius: number): Mode
	if distance > fleeRadius then
		return "wander"
	end
	return if lit then "flee" else "sneak"
end

function Nerve.speed(mode: Mode, baseSpeed: number): number
	if mode == "flee" then
		return baseSpeed
	elseif mode == "sneak" then
		return baseSpeed * SNEAK_FACTOR
	end
	return baseSpeed * WANDER_FACTOR
end

return Nerve
