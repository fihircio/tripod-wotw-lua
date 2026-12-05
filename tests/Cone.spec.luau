--!strict
-- Cone.contains: the harvest range/angle gate.
local V = require("./support/Vector3")
Vector3 = V :: any
local Cone = require("../src/shared/Cone")

local failures = 0
local function check(name: string, fn: () -> ())
	local ok, err = pcall(fn)
	if not ok then
		failures += 1
		print("FAIL " .. name .. ": " .. tostring(err))
	else
		print("ok   " .. name)
	end
end

local apex = V.new(0, 20, 0)
local axis = V.new(0, -1, 0)

check("straight down, close, inside", function()
	assert(Cone.contains(apex, axis, 28, 75, V.new(0, 10, 0)) == true)
end)

check("straight down, beyond range, outside", function()
	assert(Cone.contains(apex, axis, 28, 75, V.new(0, -200, 0)) == false)
end)

check("above the apex, outside", function()
	assert(Cone.contains(apex, axis, 28, 75, V.new(0, 30, 0)) == false)
end)

check("45 degrees off a 28 degree cone, outside", function()
	local p = V.new(10, 10, 0) -- 45 degrees off straight down
	assert(Cone.contains(apex, axis, 28, 75, p) == false)
end)

check("15 degrees off a 28 degree cone, inside", function()
	local p = V.new(2.7, 10, 0) -- ~15 degrees off straight down
	assert(Cone.contains(apex, axis, 28, 75, p) == true)
end)

check("apex itself is inside", function()
	assert(Cone.contains(apex, axis, 28, 75, apex) == true)
end)

if failures > 0 then
	error(string.format("%d cone check(s) failed", failures))
end
print("Cone: all checks passed")
