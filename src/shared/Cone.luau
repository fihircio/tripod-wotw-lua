--!strict
-- Harvest cone test. Pure math: no engine calls, unit-tested in tests/Cone.spec.luau.
local Cone = {}

local EPSILON = 1e-4

-- True when point sits inside the cone with the given half-angle (degrees) and
-- range, measured from apex along axis.
function Cone.contains(apex: Vector3, axis: Vector3, halfAngleDeg: number, range: number, point: Vector3): boolean
	local offset = point - apex
	local dist = offset.Magnitude
	if dist > range then
		return false
	end
	if dist < EPSILON then
		return true
	end
	local axisUnit = axis.Unit
	if axisUnit.Magnitude < EPSILON then
		return false
	end
	local cosLimit = math.cos(math.rad(halfAngleDeg))
	return offset.Unit:Dot(axisUnit) >= cosLimit
end

return Cone
