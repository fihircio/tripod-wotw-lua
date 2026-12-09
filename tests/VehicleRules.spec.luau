--!strict
local VehicleRules = require("../src/shared/VehicleRules")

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

check("far away closes in", function()
	assert(VehicleRules.approach(400, 120, 200) == "advance")
end)

check("inside the band holds", function()
	assert(VehicleRules.approach(160, 120, 200) == "hold")
end)

check("too close backs off", function()
	assert(VehicleRules.approach(60, 120, 200) == "retreat")
end)

check("orbit advances and wraps", function()
	local a = VehicleRules.orbit(0, 1, 1, 1)
	assert(math.abs(a - 1) < 1e-6)
	local wrapped = VehicleRules.orbit(math.pi * 2 - 0.1, 1, 1, 1)
	assert(wrapped >= 0 and wrapped < 0.95, "should wrap, got " .. wrapped)
end)

check("orbit reverses with direction", function()
	local left = VehicleRules.orbit(1, 1, 1, -1)
	assert(math.abs(left - 0) < 1e-6, "got " .. left)
end)

check("turn authority is full ahead and zero behind", function()
	assert(VehicleRules.turnAuthority(0) == 1)
	assert(math.abs(VehicleRules.turnAuthority(math.pi)) < 1e-6)
end)

check("range is inclusive", function()
	assert(VehicleRules.inRange(260, 260) == true)
	assert(VehicleRules.inRange(261, 260) == false)
end)

if failures > 0 then
	error(string.format("%d vehicle rule check(s) failed", failures))
end
print("VehicleRules: all checks passed")
