# TRIPOD — vertical slice design

**Pitch.** You are a War of the Worlds tripod. Below you, a procedural suburb of
humans scatters into basements and rubble. Walk it down, sweep the harvester beam,
and collect them.

**Player role.** Tripod pilot. Single player. The humans are AI.

**Core loop (this slice).** Steer the walker → humans spot you and flee → aim the
harvester beam at a cluster → bodies lift and vanish into the hood → counter goes up.
Nothing else. No win state yet; the loop is the deliverable.

## What "walking" has to feel like

Three legs, no static support polygon, so the machine can never just glide. It must
look like it is *deciding* where to put a foot and then paying for it.

- Feet plant on what is actually there: terrain, roofs, rubble. Raycast, never a
  flat plane assumption.
- At least two feet are down at all times, except a brief high-speed bound.
- The hood lags the body: pitch/roll follows the planted-foot plane, plus a delayed
  spring so the head catches up late.
- Every footfall is audible and visible: dust, thud, small camera shake.
- Height is set by the *lowest* planted foot, not the average — averaging is what
  makes leg IK hyperextend on a crater rim.

## Scope

**In:** three-legged gait + two-bone IK, one 512×512 procedural chunk (hills, a
river cut, basalt craters), ~18 town buildings the legs can stand on, ~14 fleeing
civilians, harvester beam, capture counter.

**Out (deliberately):** heat-ray damage, shields, destruction of buildings, hostile
humans, multiplayer-correct leg replication, sound assets, art pass, save/load.

## Technical approach

- **Rojo** project, `--!strict` Luau everywhere, no external packages (wally is not
  installed and this slice does not need it).
- **Movement is client-simulated, harvest is server-validated.** The root is one
  unanchored part; network ownership goes to the pilot's client, which integrates
  the walk. The legs are client-only visual parts — they are never replicated. The
  server keeps the authoritative pod position (it owns the root) and decides whether
  a harvest is legal: range, cone, cooldown.
- **Pure math modules, no engine calls.** `IK`, `Gait`, and `Cone` take numbers and
  `Vector3` and return values; every raycast is passed in as a function. That is what
  makes them runnable headlessly under the Luau CLI, which is where TDD happens.
- **One tuning file.** `src/shared/Config.luau` holds every number below; nothing
  hardcodes a stride length.

## Numbers (locked in Config.luau)

| Knob | Value |
|---|---|
| Pod hood size | 9 × 7 × 12 studs |
| Hip radius from pod centre | 5.5 |
| Femur / tibia | 9.5 / 11.5 |
| Hip height above planted feet (rest) | 16 |
| Walk speed / accel / turn rate | 26 / 20 / 55°/s |
| Step trigger distance | 6.5 studs |
| Step duration / lift height | 0.42 s / 3.4 studs |
| Leg rest angles | 0°, 120°, 240° |
| Beam cone half-angle / range | 28° / 75 studs |
| Beam lift time / simultaneous grabs | 0.55 s / 3 |
| Civilians / speed | 14 / 17 studs/s |
| Chunk | 512 studs, 16-stud noise cells, 12-stud amplitude |

## Risks I am accepting

1. **Client-owned root.** A pilot can fly the pod. Fine for a solo prototype;
   multiplayer needs server-authoritative movement and replicated foot targets.
2. **Legs are local visuals.** Second player sees a floating hood. Known, out of scope.
3. **Terrain height under a rotated pod** is sampled by raycast, so it costs; if the
   frame budget bites, cache per leg per step instead of every frame.
4. **IK hyperextension** on steep crater rims — guarded by clamping the foot target
   into leg reach and by the lowest-foot height rule.
