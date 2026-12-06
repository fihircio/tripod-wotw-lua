--!strict
-- DestructionRules: the dwell meter and the per-second physics budget that stops
-- a building shattering in one frame. Pure numbers, no engine globals.
local Config = require("../src/shared/Config")
local DestructionRules = require("../src/shared/DestructionRules")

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

local DWELL: number = Config.Destruction.Dwell
local CAP: number = Config.Destruction.MaxPartsPerSecond
local EPS = 1e-9

check("below the threshold: no fire, time banked", function()
	local t, fired = DestructionRules.dwell(0, DWELL * 0.5, DWELL)
	assert(fired == false, "fired before the threshold")
	assert(math.abs(t - DWELL * 0.5) < EPS, "dwell was not banked")
end)

check("partial dwell accumulates across steps", function()
	local t = 0
	for _ = 1, 4 do
		t = DestructionRules.dwell(t, DWELL / 5, DWELL)
	end
	local total, fired = DestructionRules.dwell(t, 0, DWELL)
	assert(fired == false, "fired at 4/5 of the threshold")
	assert(math.abs(total - DWELL * 4 / 5) < EPS, "dwell drifted: " .. tostring(total))
end)

check("crossing exactly at the threshold fires", function()
	local t, fired = DestructionRules.dwell(DWELL * 0.5, DWELL * 0.5, DWELL)
	assert(fired == true, "the threshold did not fire")
	assert(t == 0, "the meter did not reset")
end)

check("a single oversized step also fires", function()
	local t, fired = DestructionRules.dwell(0, DWELL * 10, DWELL)
	assert(fired == true, "a large dt did not fire")
	assert(t == 0, "the meter did not reset")
end)

check("after firing the next dwell starts from zero", function()
	local _, fired = DestructionRules.dwell(DWELL, DWELL, DWELL)
	assert(fired == true)
	local t, again = DestructionRules.dwell(0, DWELL * 0.1, DWELL)
	assert(again == false, "a fresh dwell fired immediately")
	assert(math.abs(t - DWELL * 0.1) < EPS, "a fresh dwell inherited the old meter")
end)

check("a spend inside the cap is allowed", function()
	local spent, ok = DestructionRules.budget(0, 1, CAP, 0)
	assert(ok == true, "the first part was refused")
	assert(spent == 1, "the spend was not charged")
end)

check("the cap blocks the part that would exceed it", function()
	local spent = 0
	for i = 1, CAP do
		local after, ok = DestructionRules.budget(spent, 1, CAP, 0)
		assert(ok, "part " .. i .. " inside the cap was refused")
		spent = after
	end
	assert(spent == CAP, "the meter did not reach the cap")
	local after, ok = DestructionRules.budget(spent, 1, CAP, 0)
	assert(ok == false, "the cap did not block")
	assert(after == CAP, "a refused spend was still charged")
end)

check("a request larger than the whole cap is refused", function()
	local spent, ok = DestructionRules.budget(0, CAP * 200, CAP, 0)
	assert(ok == false, "a building shattering in one frame must be refused")
	assert(spent == 0, "a refused request charged the meter")
end)

check("time refills the budget", function()
	local spent, ok = DestructionRules.budget(CAP, 1, CAP, 0.5)
	assert(ok == true, "half a second did not free half the cap")
	assert(math.abs(spent - (CAP * 0.5 + 1)) < EPS, "refill was wrong: " .. tostring(spent))
end)

check("refill never banks more than one cap", function()
	local spent, ok = DestructionRules.budget(CAP, CAP, CAP, 60)
	assert(ok == true, "a long idle did not refill")
	assert(spent == CAP, "an idle second banked a burst")
end)

if failures > 0 then
	error(string.format("%d destruction rule check(s) failed", failures))
end
print("DestructionRules: all checks passed")
