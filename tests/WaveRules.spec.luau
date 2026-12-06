--!strict
-- WaveRules: when the next crowd arrives, and how big it is. Pure; the server
-- supplies the clock and the live count, so every branch runs under the CLI.
local Config = require("../src/shared/Config")
local WaveRules = require("../src/shared/WaveRules")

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

local W = Config.Waves

check("a live crowd waits, whatever the clock says", function()
	assert(WaveRules.evaluate(1, 1, 0, W) == "wait")
	assert(WaveRules.evaluate(1, 14, W.Delay + 1000, W) == "wait")
	assert(WaveRules.evaluate(W.MaxWaves, 1, W.Delay + 1000, W) == "wait")
end)

check("an empty block inside the delay waits", function()
	assert(WaveRules.evaluate(1, 0, 0, W) == "wait")
	assert(WaveRules.evaluate(1, 0, W.Delay * 0.5, W) == "wait")
	assert(WaveRules.evaluate(1, 0, W.Delay - 1e-6, W) == "wait")
end)

check("the delay boundary spawns exactly on time", function()
	assert(WaveRules.evaluate(1, 0, W.Delay, W) == "spawn")
	assert(WaveRules.evaluate(1, 0, W.Delay + 10, W) == "spawn")
end)

check("the last wave, once cleared, is done rather than another spawn", function()
	assert(WaveRules.evaluate(W.MaxWaves, 0, W.Delay + 100, W) == "done")
end)

check("done beats a finished delay on an index past the cap", function()
	assert(WaveRules.evaluate(W.MaxWaves + 1, 0, 0, W) == "done")
	assert(WaveRules.evaluate(W.MaxWaves + 40, 0, W.Delay + 40, W) == "done")
end)

check("spawnCount starts at PerWave", function()
	assert(WaveRules.spawnCount(1, W) == W.PerWave)
end)

check("spawnCount grows across the run", function()
	local first = WaveRules.spawnCount(2, W) -- first arrival after the opening crowd
	local previous = first
	assert(first > WaveRules.spawnCount(1, W), "the first arrival must not shrink")
	for index = 3, W.MaxWaves do
		local current = WaveRules.spawnCount(index, W)
		assert(current >= previous, "wave " .. index .. " shrank to " .. current)
		previous = current
	end
	assert(previous > first, "the last wave (" .. previous .. ") must be bigger than the first arrival (" .. first .. ")")
end)

check("spawnCount is PerWave + floor(wave / 2) up to the last wave", function()
	for index = 1, W.MaxWaves do
		local expected = W.PerWave + math.floor(index / 2)
		assert(WaveRules.spawnCount(index, W) == expected,
			"wave " .. index .. ": " .. WaveRules.spawnCount(index, W) .. " vs " .. expected)
	end
end)

check("a wave index past the cap cannot inflate the crowd", function()
	assert(WaveRules.spawnCount(1000, W) == WaveRules.spawnCount(W.MaxWaves, W))
	assert(WaveRules.spawnCount(W.MaxWaves + 1, W) == WaveRules.spawnCount(W.MaxWaves, W))
end)

check("index 0 and negatives clamp to the first wave", function()
	assert(WaveRules.spawnCount(0, W) == WaveRules.spawnCount(1, W))
	assert(WaveRules.spawnCount(-5, W) == WaveRules.spawnCount(1, W))
end)

check("an empty run with an impossible MaxWaves still reports the floor", function()
	local cfg = { PerWave = 2, MaxWaves = 0, Delay = 0, Radius = 1 }
	assert(WaveRules.spawnCount(1, cfg) == 2)
	assert(WaveRules.spawnCount(9, cfg) == 2)
end)

check("a different cfg is obeyed, not Config's numbers", function()
	local cfg = { PerWave = 3, MaxWaves = 2, Delay = 1.5, Radius = 10 }
	assert(WaveRules.evaluate(1, 1, 0, cfg) == "wait")
	assert(WaveRules.evaluate(1, 0, 0, cfg) == "wait")
	assert(WaveRules.evaluate(1, 0, 1.5, cfg) == "spawn")
	assert(WaveRules.evaluate(1, 0, 99, cfg) == "spawn")
	assert(WaveRules.evaluate(2, 0, 99, cfg) == "done")
	assert(WaveRules.spawnCount(1, cfg) == 3)
	assert(WaveRules.spawnCount(2, cfg) == 4)
	assert(WaveRules.spawnCount(7, cfg) == 4)
end)

if failures > 0 then
	error(string.format("%d wave rule check(s) failed", failures))
end
print("WaveRules: all checks passed")
