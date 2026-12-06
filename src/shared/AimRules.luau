--!strict
-- AimRules: the pure half of "can this survivor shoot, and where should the rocket
-- go". No engine calls: the server supplies distance, the clock and a line-of-sight
-- answer, and tests/AimRules.spec.luau runs this under the stock Luau CLI.
--
-- Two decisions live here so they can be tested without a world:
--   * whether a shot is legal right now (range, cooldown, sight);
--   * where to aim so the rocket meets a moving hood instead of trailing it.
local AimRules = {}

-- Ready exactly on the edge: sinceLast/cooldown come from os.clock, so a shot
-- scheduled for Cooldown is ready, not one frame early.
local EPSILON = 1e-6

function AimRules.shouldFire(
	distance: number,
	sinceLast: number,
	cooldown: number,
	lineOfSight: boolean,
	range: number
): boolean
	if not lineOfSight then
		return false
	end
	if distance > range then
		return false
	end
	return sinceLast >= cooldown - EPSILON
end

-- Intercept point for a rocket of speed projectileSpeed fired from shooter at a
-- target moving with targetVelocity. Solves |p + v t| = s t for the earliest
-- non-negative t and returns target + v t.
--
-- Falls back to the target itself when there is no intercept (the target outruns
-- the rocket, the rocket has no speed, or it is already on top of us): firing at
-- where the body is now is still better than dividing by zero.
function AimRules.lead(shooter: Vector3, target: Vector3, targetVelocity: Vector3, projectileSpeed: number): Vector3
	if projectileSpeed <= 0 then
		return target
	end

	local px = target.X - shooter.X
	local py = target.Y - shooter.Y
	local pz = target.Z - shooter.Z
	local vx = targetVelocity.X
	local vy = targetVelocity.Y
	local vz = targetVelocity.Z

	local speed2 = projectileSpeed * projectileSpeed
	-- a t^2 + b t + c = 0, with a = |v|^2 - s^2.
	local a = vx * vx + vy * vy + vz * vz - speed2
	local b = 2 * (px * vx + py * vy + pz * vz)
	local c = px * px + py * py + pz * pz

	local t = 0
	if math.abs(a) < EPSILON then
		-- Same speed as the rocket: the equation is linear.
		if math.abs(b) > EPSILON then
			t = -c / b
		end
	else
		local disc = b * b - 4 * a * c
		if disc >= 0 then
			local root = math.sqrt(disc)
			local t1 = (-b - root) / (2 * a)
			local t2 = (-b + root) / (2 * a)
			if t1 >= 0 and t2 >= 0 then
				t = math.min(t1, t2)
			elseif t1 >= 0 then
				t = t1
			elseif t2 >= 0 then
				t = t2
			end
		end
	end

	if t <= EPSILON then
		return target
	end
	-- Arithmetic, not Vector3.new: the CLI gives each required module its own
	-- global environment, so a polyfill published by the spec is not visible here.
	-- target + velocity * t is the same value in Roblox and headless.
	return target + targetVelocity * t
end

return AimRules
