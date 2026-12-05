--!strict
-- Gait: the three-leg step solver. Pure math plus an injected ground sampler, so
-- the whole thing runs headless. No engine calls.
local V = require("./support/Vector3")
Vector3 = V :: any
local Config = require("../src/shared/Config")
local Gait = require("../src/shared/Gait")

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

local function plantedCount(g: any): number
	local n = 0
	for _, f in ipairs(g.feet) do
		if f.planted then
			n += 1
		end
	end
	return n
end

local function walk(frames: number, speed: number, ground: (number, number) -> number)
	local g = Gait.new(Config.Legs, V.new)
	local origin = V.new(0, ground(0, 0) + Config.Legs.HipHeight, 0)
	local dt = 1 / 60
	local minPlanted = 3
	for _ = 1, frames do
		origin = origin + V.new(0, 0, speed * dt)
		g = Gait.step(g, dt, {
			origin = origin,
			forward = V.new(0, 0, 1),
			velocity = V.new(0, 0, speed),
			groundAt = ground,
		})
		minPlanted = math.min(minPlanted, plantedCount(g))
	end
	return g, minPlanted
end

check("never fewer than two feet planted while walking", function()
	local _, minPlanted = walk(600, Config.Pod.MaxSpeed, function()
		return 0
	end)
	assert(minPlanted >= 2, "got " .. minPlanted .. " planted feet at some frame")
end)

check("body holds rest height on flat ground", function()
	local g = walk(600, Config.Pod.MaxSpeed, function()
		return 0
	end)
	local expected = Config.Legs.HipHeight
	assert(math.abs(g.bodyHeight - expected) < 1.5, "bodyHeight " .. g.bodyHeight .. " vs " .. expected)
end)

check("planted feet sit on the surface", function()
	local ground = function(x: number, z: number): number
		return math.sin(x / 40) * 4 - math.cos(z / 55) * 3
	end
	local g = walk(900, Config.Pod.MaxSpeed, ground)
	for i, f in ipairs(g.feet) do
		if f.planted then
			assert(math.abs(f.pos.Y - ground(f.pos.X, f.pos.Z)) < 0.05, "foot " .. i .. " floats off the surface")
		end
	end
end)

check("standing still does not shuffle", function()
	local g = Gait.new(Config.Legs, V.new)
	local origin = V.new(0, Config.Legs.HipHeight, 0)
	local dt = 1 / 60
	local steps = 0
	local before = 3
	for _ = 1, 300 do
		g = Gait.step(g, dt, {
			origin = origin,
			forward = V.new(0, 0, 1),
			velocity = V.new(0, 0, 0),
			groundAt = function()
				return 0
			end,
		})
		local planted = plantedCount(g)
		if planted > before then
			steps += 1
		end
		before = planted
	end
	assert(steps == 0, "standing still triggered " .. steps .. " steps")
end)

if failures > 0 then
	error(string.format("%d gait check(s) failed", failures))
end
print("Gait: all checks passed")
