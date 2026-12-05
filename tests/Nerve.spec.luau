--!strict
-- Nerve: what a body does about the light.
local Nerve = require("../src/shared/Nerve")
local Config = require("../src/shared/Config")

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

local base = Config.Civilians.Speed

check("standing in the light, close: flees", function()
	assert(Nerve.mode(true, 40, 90) == "flee")
end)

check("same distance, in the dark: sneaks", function()
	assert(Nerve.mode(false, 40, 90) == "sneak")
end)

check("far away, even lit: wanders", function()
	assert(Nerve.mode(true, 200, 90) == "wander")
end)

check("fleeing is full speed", function()
	assert(Nerve.speed("flee", base) == base)
end)

check("sneaking is slower than fleeing", function()
	assert(Nerve.speed("sneak", base) < base * 0.6, "sneak must be a real difference")
	assert(Nerve.speed("sneak", base) > base * 0.2, "sneak must still be movement")
end)

check("wandering is slowest", function()
	assert(Nerve.speed("wander", base) < Nerve.speed("sneak", base))
end)

if failures > 0 then
	error(string.format("%d nerve check(s) failed", failures))
end
print("Nerve: all checks passed")
