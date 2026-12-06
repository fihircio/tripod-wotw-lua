--!strict
-- Damage: the pure arithmetic of a hit and of recovery. Tripod.luau owns the state
-- and the timers; this owns the rule, so it can be proved headlessly.
local Damage = {}

export type Pools = { health: number, shield: number }

export type Cfg = {
	Health: { Max: number, Regen: number, RegenDelay: number },
	Shield: { Max: number, Regen: number, RebootDelay: number, Absorb: number },
}

-- The shield eats Absorb of the incoming damage, up to what it has left; whatever
-- is not absorbed reaches the hull.
function Damage.apply(pools: Pools, amount: number, cfg: Cfg): (Pools, number)
	if amount <= 0 then
		return pools, 0
	end
	local absorbed = math.min(pools.shield, amount * cfg.Shield.Absorb)
	local hull = amount - absorbed
	return {
		health = math.max(0, pools.health - hull),
		shield = pools.shield - absorbed,
	}, hull
end

function Damage.collapsed(pools: Pools): boolean
	return pools.shield <= 1e-3
end

-- Recovery: nothing inside RegenDelay, hull always after it, shield only once the
-- reboot has finished (rebootReady).
function Damage.regen(pools: Pools, cfg: Cfg, dt: number, sinceHit: number, rebootReady: boolean): Pools
	if sinceHit <= cfg.Health.RegenDelay then
		return pools
	end
	local health = math.min(cfg.Health.Max, pools.health + cfg.Health.Regen * dt)
	local shield = pools.shield
	if rebootReady then
		shield = math.min(cfg.Shield.Max, shield + cfg.Shield.Regen * dt)
	end
	return { health = health, shield = shield }
end

return Damage
