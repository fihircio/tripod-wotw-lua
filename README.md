# TRIPOD

A War of the Worlds tripod, walking a procedural suburb, harvesting the people who
live in it. Roblox / Luau, built with Rojo.

## Run it

```bash
rojo build -o build/TRIPOD.rbxlx     # one-shot place file
# or, live:
rojo serve                          # then connect the Rojo Studio plugin
```

Open the place, press Play. There is no avatar: you *are* the walker.

## Controls

| Input | Does |
|---|---|
| W / S | walk forward / back |
| A / D | turn the machine |
| Mouse | orbit the camera |
| Hold LMB | harvester beam: lifts civilians in the cone into the hood |

## Where things live

```
src/shared/   Config, IK, Gait, Cone, HarvestRules, Remotes
              IK / Gait / Cone / HarvestRules are pure: no game, no workspace.
src/server/   Main (bootstrap), Terrain, Civilians, Tripod, Harvest
src/client/   TripodController (input, camera, beam), LegRig (walks), Hud
tests/        Luau CLI specs for the pure modules
```

The server owns the tripod's position (one invisible anchored part) and validates
every harvest. The pilot's client draws the chassis, the three legs and the beam,
solving the gait and two-bone IK at frame rate. That split is deliberate: a client
can make the walk look right but cannot move the walker or take a civilian it did
not reach.

## Tuning

Every number is in `src/shared/Config.luau`. If walking looks like skating, the
stride is the suspect: `StepTrigger x 3 / (StepDuration x 3)` is the top speed the
gait can actually keep up with, so raising `Pod.MaxSpeed` without raising
`StepTrigger` or lowering `StepDuration` makes the feet drag.

## Tests

```bash
./tests/run.sh        # pure-module specs under the stock Luau CLI
./tools/check.sh      # every .luau file must compile
```

The CLI has no Vector3; `tests/support/Vector3.luau` supplies the subset the pure
modules use. Anything that touches `game`/`workspace` is not covered by these
specs — that part is verified in Studio, see `docs/playtest.md`.

## Toolchain

Luau CLI is expected at `tools/bin/` (gitignored). To refetch:

```bash
curl -sSL -o /tmp/luau.zip https://github.com/luau-lang/luau/releases/latest/download/luau-macos.zip
unzip -oq /tmp/luau.zip -d tools/bin && chmod +x tools/bin/*
```

## Known limits (this slice)

- Single player. The legs are drawn on the pilot's client only, so a second player
  would see a floating hood; multiplayer needs replicated foot targets.
- Movement is server-integrated at 20 Hz input, so the walker answers the keyboard
  with a frame of latency on a bad connection.
- No sound yet: footfalls are dust puffs without the thud.
- Civilians do not hide in basements; they run.
