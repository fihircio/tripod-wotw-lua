--!strict
-- IK.solve: law-of-cosines two-bone solve. No engine calls, so it runs here.
local V = require("./support/Vector3")
-- The stock Luau CLI has no Vector3. Publish the polyfill as a global, which is
-- exactly the environment the module gets inside Roblox.
Vector3 = V :: any
local IK = require("../src/shared/IK")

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

local function near(a: number, b: number, eps: number): boolean
	return math.abs(a - b) <= eps
end

check("segment lengths preserved within reach", function()
	local hip = V.new(0, 16, 0)
	local target = V.new(0, 0, 0)
	local knee, planted = IK.solve(hip, target, V.new(0, 0, 1), 9.5, 11.5)
	assert(planted == true, "16 studs is inside 21 studs of reach")
	assert(near((knee - hip).Magnitude, 9.5, 0.01), "femur length, got " .. (knee - hip).Magnitude)
	assert(near((target - knee).Magnitude, 11.5, 0.01), "tibia length, got " .. (target - knee).Magnitude)
end)

check("out of reach reports unplanted and stays straight", function()
	local hip = V.new(0, 16, 0)
	local target = V.new(0, 0, 40)
	local knee, planted = IK.solve(hip, target, V.new(0, 0, 1), 9.5, 11.5)
	assert(planted == false, "40 studs is outside 21 studs of reach")
	local dir = (target - hip).Unit
	local rel = (knee - hip).Unit
	assert(near(rel:Dot(dir), 1, 0.01), "knee must sit on the hip->target line")
	assert((knee - hip).Magnitude <= 9.5 + 0.01, "femur cannot stretch")
end)

check("knee bends toward the pole", function()
	local hip = V.new(0, 0, 0)
	local target = V.new(0, -10, 10)
	local knee = IK.solve(hip, target, V.new(1, 0, 0), 9.5, 11.5)
	assert(knee.X > 0.1, "expected +X knee, got " .. tostring(knee))
end)

check("pole parallel to the bone does not produce NaN", function()
	local hip = V.new(0, 0, 0)
	local target = V.new(0, -18, 0)
	local knee = IK.solve(hip, target, V.new(0, -1, 0), 9.5, 11.5)
	assert(knee.X == knee.X and knee.Y == knee.Y and knee.Z == knee.Z, "no NaN components")
end)

check("degenerate zero-length target does not produce NaN", function()
	local hip = V.new(0, 10, 0)
	local knee = IK.solve(hip, hip, V.new(0, 0, 1), 9.5, 11.5)
	assert(knee.X == knee.X and knee.Z == knee.Z, "no NaN components")
end)

if failures > 0 then
	error(string.format("%d IK check(s) failed", failures))
end
print("IK: all checks passed")
