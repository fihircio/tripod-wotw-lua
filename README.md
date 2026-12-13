# TRIPOD

A War of the Worlds tripod, walking a procedural suburb, harvesting the people who
live in it — while they learn to shoot back. Roblox / Luau, built with Rojo.

## First, on a fresh clone

```bash
./tools/bootstrap.sh    # creates build/, fetches the Luau CLI (gitignored binary)
./tools/check.sh        # parse + enum gate
./tests/run.sh          # 11 pure-module specs
rojo build -o build/TRIPOD.rbxlx
```

(Without `build/` existing, `rojo build` fails with "No such file or directory" —
that is the one thing a fresh clone gets wrong.)

Then build the place and open it.

## Run it

```bash
rojo build -o build/TRIPOD.rbxlx     # one-shot place file
# or, live:
rojo serve                          # then connect the Rojo Studio plugin
```

Open the place, press **Play** (F5, not F8 — Run has no player, so no LocalScripts).
There is no avatar: you *are* the walker.

## Controls

| Input | Does |
|---|---|
| W / S | walk forward / back |
| A / D | turn left / right |
| Mouse | orbit the camera; the searchlight follows it |
| Hold LMB | harvester beam — lifts civilians in the cone, and tears the world apart |

## The loop

Walk a dusk-lit chunk of suburb. Your searchlight is the only real light: people
caught in it bolt at full speed, people outside it creep, so sweeping a block is how
you find them. The beam lifts up to three at a time into the hood. Clear the block
and a larger crowd arrives further out — up to six waves. Somewhere in the dark,
humans with launchers are watching your silhouette.

## Systems

```
src/shared/   Config, IK, Gait, Cone, Nerve, Damage, HarvestRules,
              WaveRules, DestructionRules, AimRules, Remotes
              (the first nine are pure: no game, no workspace, all unit-tested)
src/server/   Main (bootstrap), Terrain, Civilians, Waves, Survivors,
              Tripod, Harvest, Destruction
src/client/   TripodController (input, camera, beam), LegRig (walks), Hud
tests/        ten Luau CLI specs over the pure modules
```

**The split that matters:** the server owns the tripod's position (one invisible
anchored part), the world's state, and every judgement — harvest range and cone,
damage, who is caught. The pilot's client draws the chassis, legs, beam and light,
solving gait and two-bone IK at frame rate. A doctored client can make the walk look
right but cannot move the walker, take a civilian it did not reach, or survive a
rocket it did not dodge.

## Tuning

Every number is in `src/shared/Config.luau`. The stride is the one to understand:
`3 × Legs.StepTrigger / (3 × Legs.StepDuration)` is the top speed the gait can keep
up with, so raising `Pod.MaxSpeed` without touching those two makes the feet skate.

## Sound

`assets/audio/` has five synthesised WAVs (footfall, beam hum, arrival horn,
awakening, crash); `docs/audio.md` has the upload steps and the SHA-256 of each file.
Paste the ids into `Config.Audio` and the game switches from the bundled fallbacks to
your assets, one event at a time.

**Sound works before you upload anything.** Roblox ships eleven sounds inside every
client, and `src/shared/Sfx.luau` resolves each event in two steps: an uploaded id if
there is one, otherwise a `rbxasset://` built-in pitched to fit. Awakening, the
landing impact, crashing, footfalls and the wave horn are audible today (the horn
``as a pitched-down boom); only the beam hum has no honest substitute, so firing
stays silent until you upload `beam.wav`.

## Tests

```bash
./tests/run.sh        # pure-module specs under the stock Luau CLI
./tools/check.sh      # every .luau file must compile + enum names must exist
```

The CLI has no Vector3; `tests/support/Vector3.luau` supplies the subset the pure
modules use. Anything touching `game`/`workspace` is verified in Studio — see
`docs/playtest.md`.

## Toolchain

`tools/bin/` holds the Luau CLI and is gitignored — binaries do not belong in a
source tree. `./tools/bootstrap.sh` fetches the right build for your platform
(macOS arm64 or Linux x86_64) and runs the gate to prove it works. Rojo is expected
on `PATH` (7.x); `rojo build` is the only other thing needed to get a place file.

## Known limits

- Single player. Legs are drawn on the pilot's client, so a second player would see
  a floating hood; multiplayer needs replicated foot targets.
- Down is recoverable in place (6 s). There is no run-over state yet.
- Buildings are single parts: one beam dwell unanchors the whole thing.
- Civilians flee, they do not hide inside buildings.
- Movement is server-integrated from 20 Hz input, so the walker answers the keyboard
  with a frame of latency on a bad connection.
