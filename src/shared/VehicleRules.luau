--!strict
-- VehicleRules: the pure decisions a ground or air vehicle makes. No engine calls.
local VehicleRules = {}

local EPSILON = 1e-3

-- A tank that charges you can never be shaken off; one that stops short can be
-- out-ranged. Deadband keeps it from stuttering on the boundary.
export type Approach = "advance" | "hold" | "retreat"

function VehicleRules.approach(distance: number, holdMin: number, holdMax: number): Approach
	if distance > holdMax then
		return "advance"
	end
	if distance < holdMin then
		return "retreat"
	end
	return "hold"
end

-- Orbiting aircraft: angle advances by speed*dt, direction is +1 or -1.
function VehicleRules.orbit(angle: number, speed: number, dt: number, direction: number): number
	local next = angle + speed * dt * (if direction >= 0 then 1 else -1)
	return next % (math.pi * 2)
end

-- How far to bank toward the machine: 1 = at it, 0 = straight ahead.
function VehicleRules.turnAuthority(angleToTarget: number): number
	local delta = math.abs(((angleToTarget + math.pi) % (math.pi * 2)) - math.pi)
	return math.clamp(1 - delta / math.pi, 0, 1)
end

function VehicleRules.inRange(distance: number, range: number): boolean
	return distance <= range + EPSILON
end

return VehicleRules
