--!strict
-- HarvestRules: the gate the server uses before it believes a harvest request.
local V = require("./support/Vector3")
Vector3 = V :: any
local Config = require("../src/shared/Config")
local HarvestRules = require("../src/shared/HarvestRules")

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

local beam = Config.Beam
local apex = V.new(0, 40, 0)

check("fresh request inside range and cooldown is allowed", function()
	assert(HarvestRules.canFire(apex, V.new(0, 0, 30), 0, 10, beam) == true)
end)

check("request inside the cooldown is refused", function()
	assert(HarvestRules.canFire(apex, V.new(0, 0, 30), 10, 10 + beam.Cooldown * 0.5, beam) == false)
end)

check("request exactly at the cooldown edge is allowed", function()
	assert(HarvestRules.canFire(apex, V.new(0, 0, 30), 10, 10 + beam.Cooldown, beam) == true)
end)

check("request beyond range is refused", function()
	local far = V.new(0, 0, beam.Range + 10)
	assert(HarvestRules.canFire(apex, far, 0, 10, beam) == false)
end)

if failures > 0 then
	error(string.format("%d harvest rule check(s) failed", failures))
end
print("HarvestRules: all checks passed")
