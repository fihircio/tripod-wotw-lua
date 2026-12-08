--!strict
-- Arrival.frame / Arrival.collapse: the two cinematics, as timelines.
local Arrival = require("../src/shared/Arrival")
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

local cfg = Config.Arrival

check("starts in the sky, legs tucked", function()
	local f = Arrival.frame(0, cfg)
	assert(f.phase == "fall")
	assert(f.dropY == cfg.DropHeight, "dropY " .. f.dropY)
	assert(f.reach == 0)
	assert(f.done == false)
end)

check("falls monotonically", function()
	local last = math.huge
	for i = 0, 20 do
		local t = (cfg.FallDuration / 20) * i
		local f = Arrival.frame(t, cfg)
		assert(f.dropY <= last + 1e-6, "height went up at " .. t)
		last = f.dropY
	end
end)

check("impact is on the ground and shakes", function()
	local f = Arrival.frame(cfg.FallDuration + cfg.ImpactHold * 0.5, cfg)
	assert(f.phase == "impact", "phase " .. f.phase)
	assert(f.dropY == 0)
	assert(f.shake > 0.3, "impact should shake, got " .. f.shake)
end)

check("legs open monotonically through the emergence", function()
	local last = -1
	for i = 0, 20 do
		local t = cfg.FallDuration + cfg.ImpactHold + (cfg.EmergeDuration / 20) * i
		local f = Arrival.frame(t, cfg)
		assert(f.reach >= last - 1e-6, "reach went backwards at " .. t)
		last = f.reach
	end
end)

check("ends ready, standing, no shake", function()
	local f = Arrival.frame(Arrival.total(cfg) + 1, cfg)
	assert(f.phase == "ready" and f.done)
	assert(f.reach == 1 and f.bodyLift == 0 and f.dropY == 0 and f.shake == 0)
end)

check("collapse sinks and lights die last", function()
	local death = Config.Death
	local start = Arrival.collapse(0, death)
	assert(start.sink == 0 and start.light == 1 and start.reach == 1)

	local middle = Arrival.collapse(death.Duration * 0.6, death)
	assert(middle.sink < 0, "should be sinking")
	assert(middle.light < 1 and middle.light > 0, "eye still burning mid-collapse")

	local endFrame = Arrival.collapse(death.Duration, death)
	assert(endFrame.done)
	assert(endFrame.light == 0, "eye must be out at the end")
	assert(endFrame.sink < -8, "body must be on the floor")
	assert(endFrame.reach < 0.4, "legs must have folded in")
end)

if failures > 0 then
	error(string.format("%d arrival check(s) failed", failures))
end
print("Arrival: all checks passed")
