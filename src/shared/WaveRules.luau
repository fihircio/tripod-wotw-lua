--!strict
-- WaveRules: the pure schedule behind the hunt.
--
-- The opening crowd is one block. When it is gone the next block arrives after a
-- beat, farther out, with more people; the run ends when the last block is
-- cleared. Nothing here reads the clock or the world: the server owns both, and
-- hands the elapsed time in, which is what makes every branch testable headless.

local WaveRules = {}

-- The four knobs Config.Waves carries. Radius is not used by the rules here (the
-- server uses it to keep arrivals clear of the pod) but keeping one shape means
-- Config.Waves can be passed straight through.
export type WaveCfg = {
	PerWave: number,
	MaxWaves: number,
	Delay: number,
	Radius: number,
}

export type Verdict = "spawn" | "wait" | "done"

-- waveIndex is 1-based and counts the crowd currently in the world: wave 1 is the
-- opening population, and the first arrival is wave 2.
--
-- readyAt is "seconds this block has been empty", accumulated by the caller from
-- Heartbeat dt -- not a wall-clock timestamp. The delay is measured from the
-- moment the last civilian of the block disappears.
function WaveRules.evaluate(waveIndex: number, remaining: number, readyAt: number, cfg: WaveCfg): Verdict
	-- Anybody still out there means the block is not finished, whatever the timer
	-- says (a respawn, or a body that wandered back, restarts the wait).
	if remaining > 0 then
		return "wait"
	end
	-- The final block: once it is empty the run is over, even when the delay has
	-- long expired.
	if waveIndex >= cfg.MaxWaves then
		return "done"
	end
	if readyAt < cfg.Delay then
		return "wait"
	end
	return "spawn"
end

-- How many civilians the block carries. PerWave is the floor and each wave adds
-- one for every two waves reached, so the pressure climbs without ever doubling:
-- with PerWave 6 that is 6, 7, 7, 8, 8, 9 over a six-wave run.
--
-- Capped at MaxWaves: there is no crowd size in Config for a later wave, and a
-- stray larger index (a retry, a save file) must not turn into a thousand bodies.
-- Index 0 and negatives are clamped to wave 1 for the same reason.
function WaveRules.spawnCount(waveIndex: number, cfg: WaveCfg): number
	local lastWave = math.max(1, math.floor(cfg.MaxWaves))
	local index = math.clamp(math.floor(waveIndex), 1, lastWave)
	return math.max(0, math.floor(cfg.PerWave)) + math.floor(index / 2)
end

return WaveRules
