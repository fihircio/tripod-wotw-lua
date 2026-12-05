--!strict
-- The pure half of the harvest gate: cooldown and range. The cone half is
-- Cone.contains, tested separately; the server composes the two.
local HarvestRules = {}

export type BeamCfg = { HalfAngleDeg: number, Range: number, LiftTime: number, MaxPerShot: number, Cooldown: number, FireHz: number }

function HarvestRules.canFire(apex: Vector3, aimPoint: Vector3, lastFireAt: number, now: number, beam: BeamCfg): boolean
	-- Epsilon, because now/lastFireAt come from os.clock and the exact edge is
	-- not exactly representable: a request at the edge is ready, not early.
	if now - lastFireAt < beam.Cooldown - 1e-6 then
		return false
	end
	local delta = aimPoint - apex
	return delta.Magnitude <= beam.Range
end

return HarvestRules
