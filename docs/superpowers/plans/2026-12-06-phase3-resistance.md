# Phase 3 — The Resistance

**Goal:** the machine can be hurt. Phase 1 was a walker, Phase 2 made the hunt a
search; Phase 3 makes the map fight back, so harvesting costs something.

**Builds on:** `docs/superpowers/plans/2026-12-05-tripod-slice.md` (slice) and
`.../2026-12-05-phase2-hunt.md` (hunt).

## Tasks

### 3.1 Vitals (done, inline)
Hull, shield, down state. `Config.Health`, `Config.Shield`. `Tripod.applyDamage`
routes `Absorb` of a hit into the shield until it collapses (then it reboots on
`RebootDelay`), the rest into the hull. At zero hull the machine is **down**, not
dead: input is zeroed, the legs keep it standing, and it comes back after
`DownTime` at half hull. Attributes `Health`, `Shield`, `Downed` drive the HUD.

### 3.2 Survivors (agent: `survivors`)
`src/server/Survivors.luau` + pure `src/shared/AimRules.luau`. Humans with
launchers: they keep distance, need line of sight, telegraph 0.6 s before firing,
and their rocket calls `Tripod.applyDamage`. `AimRules.lead` is intercept maths,
tested headlessly.

### 3.3 HUD vitals (done, inline)
Shield and hull bars, "MACHINE DOWN", and the count of people still alive in the
current block.

### 3.4 Waves (agent: `waves`)
`src/server/Waves.luau` + pure `src/shared/WaveRules.luau`: a cleared block is
followed by another crowd further out and larger, up to `Config.Waves.MaxWaves`.

### 3.5 Heat ray (agent: `destruction`)
`src/server/Destruction.luau` + pure `src/shared/DestructionRules.luau`: dwell on a
building unanchors it with a physics budget, terrain is scarred to basalt.

### 3.6 Audio assets (agent: `audio`)
Three synthesised WAVs and upload instructions. Wiring is already in the client,
behind `Config.Audio.Enabled`, because Roblox cannot play an un-uploaded file.

### 3.7 Wire it together (inline)
`Main.server.luau` starts Waves and Survivors, publishes `Remaining` for the HUD,
and keeps every subsystem behind its own `pcall` so one failure cannot take the
world down silently again.

## Balance pass (after the parts land)

- A survivor volley should cost about a third of the shield, so three hits force a
  retreat but do not end the run.
- `Shield.Regen` 8/s against `Survivors.Cooldown` 4.5 s: sustained fire beats regen,
  which is the intent (you must break line of sight, not out-heal).
- `Health.Regen` 1.5/s is deliberately poor: hull damage is the thing you feel.
## Run over (what changed)

- **Down no longer heals in place.** Hull at zero sets `Downed`; the machine kneels,
  input is cut, and after `Config.Run.OverDelay` (6 s) the run ends.
- **What carries over:** `Total` (lifetime harvest) and `Run` (run number).
  `Captures` resets each run, because it is the run's score, not the account's.
- **What is rebuilt:** the chunk is reseeded (`Terrain.generate(random seed)`), the
  town and terrain are replaced, the crowd and the launchers are reset onto the new
  ground, and `Tripod.reset` puts the machine down undamaged at the new spawn.
- **Resets are per module:** `Civilians.reset`, `Waves.reset`, `Survivors.reset`.
  Each rebinds through its own `start()` first, so the new `heightAt` is in force
  before anything is placed.
- **The client follows:** a hood jump over 60 studs re-seeds the gait solver, so the
  legs do not stretch from the old chunk into the new one.
- **Failure is contained:** if the reseed throws, the tape names it and the pilot is
  put back on their feet at half hull rather than left down forever.
