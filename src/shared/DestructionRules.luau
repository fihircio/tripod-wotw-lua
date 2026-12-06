--!strict
-- The pure half of the heat ray: how long a target has been under the beam, and
-- how many parts the beam may throw into physics. No engine calls, so both run
-- headless in tests/DestructionRules.spec.luau.
local DestructionRules = {}

-- Accumulate time under the beam. Returns the new meter and whether it crossed
-- the threshold this step. A crossing resets the meter to zero, so the next
-- target starts a fresh dwell instead of inheriting the overshoot.
function DestructionRules.dwell(elapsed: number, dt: number, threshold: number): (number, boolean)
	local total = math.max(0, elapsed) + math.max(0, dt)
	if threshold <= 0 or total >= threshold then
		return 0, true
	end
	return total, false
end

-- A refilling per-second budget. `spent` is the meter (parts already committed
-- this second), `count` how many parts this request wants, `cap` parts per
-- second, `dt` seconds since the meter was last refilled. It refills first, then
-- spends only if the request fits, and returns the new meter and whether the
-- spend was allowed. A refused request is not charged, so the caller can retry
-- the same part on a later shot.
function DestructionRules.budget(spent: number, count: number, cap: number, dt: number): (number, boolean)
	local meter = math.max(0, spent) - math.max(0, cap) * math.max(0, dt)
	meter = math.max(0, meter)
	if count <= 0 then
		return meter, true
	end
	if cap <= 0 or meter + count > cap + 1e-9 then
		return meter, false
	end
	return meter + count, true
end

return DestructionRules
