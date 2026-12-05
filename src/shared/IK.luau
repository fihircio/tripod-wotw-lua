--!strict
-- Two-bone analytic IK. Pure: no engine calls, no globals beyond Vector3, so it
-- runs under the stock Luau CLI and is unit-tested in tests/IK.spec.luau.
local IK = {}

local EPSILON = 1e-4
-- Never ask the solver for the last 5% of reach: a perfectly straight leg has no
-- bend direction, and the renderer would flicker as the pole flips.
local REACH_MARGIN = 0.05

-- Solves hip->target with bones l1, l2. Returns the knee position and whether the
-- target was inside reach; when it was not, the knee lies on the straight line and
-- the caller keeps the foot airborne rather than stretching the leg.
function IK.solve(hip: Vector3, target: Vector3, pole: Vector3, l1: number, l2: number): (Vector3, boolean)
	local offset = target - hip
	local dist = offset.Magnitude
	local maxReach = l1 + l2 - REACH_MARGIN
	local planted = dist <= maxReach

	local dir: Vector3
	if dist < EPSILON then
		-- Foot on the hip: no direction to solve. Report unplanted, no NaN.
		dir = if pole.Magnitude > EPSILON then pole.Unit else offset
		return hip + dir * l1, false
	end
	dir = offset / dist

	local reach = math.min(dist, maxReach)
	local along = (l1 * l1 - l2 * l2 + reach * reach) / (2 * reach)
	local out = math.sqrt(math.max(0, l1 * l1 - along * along))

	local side = pole - dir * pole:Dot(dir)
	if side.Magnitude < 1e-3 then
		-- Pole parallel to the bone: no bend preference to read. Keep the leg
		-- straight instead of inventing a basis (this module owns no constructor).
		return hip + dir * along, planted
	end

	local knee = hip + dir * along + side.Unit * out
	return knee, planted
end

return IK
