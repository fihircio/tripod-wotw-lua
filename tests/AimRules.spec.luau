--!strict
-- AimRules: range/cooldown/sight gate and the rocket intercept. Pure, headless.
local V = require("./support/Vector3")
Vector3 = V :: any
local Config = require("../src/shared/Config")
local AimRules = require("../src/shared/AimRules")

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

local RANGE = Config.Survivors.Range
local COOLDOWN = Config.Survivors.Cooldown

check("a shot past range is refused", function()
	assert(AimRules.shouldFire(RANGE + 1, COOLDOWN, COOLDOWN, true, RANGE) == false)
end)

check("a shot inside the cooldown is refused", function()
	assert(AimRules.shouldFire(RANGE * 0.5, COOLDOWN - 0.1, COOLDOWN, true, RANGE) == false)
end)

check("a shot without line of sight is refused", function()
	assert(AimRules.shouldFire(RANGE * 0.5, COOLDOWN, COOLDOWN, false, RANGE) == false)
end)

check("same distance, clear sight and a ready cooldown fires", function()
	assert(AimRules.shouldFire(RANGE * 0.5, COOLDOWN, COOLDOWN, true, RANGE) == true)
end)

check("range edge is a shot, not a miss", function()
	assert(AimRules.shouldFire(RANGE, COOLDOWN, COOLDOWN, true, RANGE) == true)
end)

check("cooldown edge is ready, not early", function()
	assert(AimRules.shouldFire(10, COOLDOWN, COOLDOWN, true, RANGE) == true)
end)

check("lead is ahead of a target running away", function()
	local shooter = V.new(0, 0, 0)
	local target = V.new(100, 0, 0)
	local velocity = V.new(30, 0, 0)
	local aim = AimRules.lead(shooter, target, velocity, Config.Survivors.ProjectileSpeed)
	assert(aim.X > target.X, "aim.X " .. aim.X .. " is not ahead of " .. target.X)
	-- Flight time from the X offset, and the shot must be reachable at that time.
	local flight = (aim.X - target.X) / velocity.X
	local travel = (aim - shooter).Magnitude
	assert(math.abs(travel - Config.Survivors.ProjectileSpeed * flight) < 1e-2,
		"travel " .. travel .. " does not match speed*time")
end)

check("lead follows a crossing target", function()
	local shooter = V.new(0, 0, 0)
	local target = V.new(100, 0, 0)
	local aim = AimRules.lead(shooter, target, V.new(0, 0, 20), Config.Survivors.ProjectileSpeed)
	assert(aim.Z > 0, "aim.Z " .. aim.Z .. " does not lead the crossing run")
	assert(math.abs(aim.X - target.X) < 1e-6, "aim drifted along X")
end)

check("lead equals the target when it is still", function()
	local target = V.new(50, 10, -20)
	local aim = AimRules.lead(V.new(0, 0, 0), target, V.new(0, 0, 0), Config.Survivors.ProjectileSpeed)
	assert(aim.X == target.X and aim.Y == target.Y and aim.Z == target.Z,
		"aim " .. tostring(aim) .. " is not the target " .. tostring(target))
end)

check("lead falls back to the target when the rocket cannot catch up", function()
	local target = V.new(100, 0, 0)
	local aim = AimRules.lead(V.new(0, 0, 0), target, V.new(200, 0, 0), Config.Survivors.ProjectileSpeed)
	assert(aim.X == target.X and aim.Y == target.Y and aim.Z == target.Z, "expected the target itself")
end)

check("lead falls back to the target for a stopped rocket", function()
	local target = V.new(25, 4, 6)
	local aim = AimRules.lead(V.new(0, 0, 0), target, V.new(10, 0, 0), 0)
	assert(aim.X == target.X and aim.Y == target.Y and aim.Z == target.Z, "expected the target itself")
end)

if failures > 0 then
	error(string.format("%d aim check(s) failed", failures))
end
print("AimRules: all checks passed")
