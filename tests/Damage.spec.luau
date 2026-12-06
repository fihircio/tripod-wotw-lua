--!strict
-- Damage: the pure maths of taking a hit and healing from it.
local V = require("./support/Vector3")
Vector3 = V :: any
local Damage = require("../src/shared/Damage")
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

local cfg = { Health = Config.Health, Shield = Config.Shield }

check("a hit with a full shield mostly hits the shield", function()
	local pools, hull = Damage.apply({ health = 100, shield = 120 }, 20, cfg)
	assert(math.abs(hull - 4) < 1e-6, "hull damage was " .. hull .. ", expected 20 * (1 - Absorb)")
	assert(math.abs(pools.shield - 104) < 1e-6, "shield was " .. pools.shield)
	-- Absorb is a fraction, not a wall: the 20% that gets through always bites.
	assert(math.abs(pools.health - 96) < 1e-6, "hull should take the unabsorbed 20%")
end)

check("a hit larger than the shield spills onto the hull", function()
	local pools, hull = Damage.apply({ health = 100, shield = 5 }, 20, cfg)
	assert(pools.shield == 0, "shield should be empty")
	assert(math.abs(hull - 15) < 1e-6, "hull damage was " .. hull .. ", expected 20 - 5")
	assert(math.abs(pools.health - 85) < 1e-6)
end)

check("hull cannot go below zero", function()
	local pools = Damage.apply({ health = 5, shield = 0 }, 999, cfg)
	assert(pools.health == 0)
end)

check("regen waits for the delay", function()
	local pools = Damage.regen({ health = 50, shield = 10 }, cfg, 1, 0.5, true)
	assert(pools.health == 50 and pools.shield == 10, "no regen inside the delay")
end)

check("hull regens but the shield does not while rebooting", function()
	local pools = Damage.regen({ health = 50, shield = 0 }, cfg, 1, 99, false)
	assert(pools.health > 50, "hull should recover")
	assert(pools.shield == 0, "shield must stay down until the reboot finishes")
end)

check("regen clamps at the maxima", function()
	local pools = Damage.regen({ health = 99.9, shield = 119 }, cfg, 30, 99, true)
	assert(pools.health == Config.Health.Max, "hull clamped, got " .. pools.health)
	assert(pools.shield == Config.Shield.Max, "shield clamped, got " .. pools.shield)
end)

if failures > 0 then
	error(string.format("%d damage check(s) failed", failures))
end
print("Damage: all checks passed")
