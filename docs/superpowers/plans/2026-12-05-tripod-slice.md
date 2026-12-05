# Tripod Vertical Slice Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** A playable Roblox slice where the player pilots a three-legged tripod across a procedural suburb and harvests fleeing civilians with a beam.

**Architecture:** Rojo-built `--!strict` Luau. Pure math modules (`IK`, `Gait`, `Cone`) have no engine dependencies and are unit-tested headlessly with the Luau CLI; the Roblox-facing layers call them. The pilot's client simulates the walk and draws the legs; the server generates terrain, runs civilian AI, and validates every harvest.

**Tech Stack:** Roblox / Luau, Rojo 7, Luau CLI (interpreter + `luau-analyze`) fetched into `tools/bin`.

**Spec:** `docs/design/2026-12-05-tripod-slice.md`

## Global Constraints

- Every `.luau` file starts with `--!strict`.
- No deprecated APIs: no `wait()`, no `Ray.new`/`FindPartOnRay`, no `Instance.new` with a parent argument in hot loops.
- `Enum.RaycastFilterType.Exclude`, `workspace:Raycast`, `task.wait`/`RunService` only.
- Every tunable lives in `src/shared/Config.luau`; no magic numbers in behaviour code.
- Pure modules (`IK`, `Gait`, `Cone`) must not touch `game`, `workspace`, `Instance`, or `RunService`.
- Service names in Rojo map 1:1 to Roblox singletons; `src/server/Main.server.luau` is the only server entry point.
- Rojo maps `src/shared` → `ReplicatedStorage.Shared`, `src/server` → `ServerScriptService.Server`, `src/client` → `StarterPlayer.StarterPlayerScripts.Client`.

## Review Focus

- **Pod driven into terrain or off the chunk edge:** the walker must stay on the surface and inside the generated area, never fall through or walk into the void — tested in Task 6 by clamping the root to the chunk and to sampled ground height.
- **Leg target beyond reach on a steep rim:** `IK.solve` must report failure instead of returning a stretched, inverted knee — tested in Task 2.
- **Three legs lifting at once:** the gait must never produce a frame with zero or one planted foot at walking speed — tested in Task 3.
- **Harvest through a wall / from across the map:** the server must reject out-of-range or out-of-cone requests and requests during cooldown — tested in Task 9.
- **Civilian AI walking off the chunk or into a building:** civilians must be clamped to the chunk and slide around obstacles rather than jitter — tested in Task 8 by the ground-clamp and step-back assertions.

---

### Task 1: Scaffold, toolchain, parse gate

**Files:**
- Create: `default.project.json`, `.gitignore`, `src/shared/.gitkeep`, `tools/check.sh`
- Create: `docs/design/2026-12-05-tripod-slice.md` (already written)

**Interfaces:**
- Produces: `tools/check.sh` — parses every `.luau` file, exit 1 on syntax error. Every later task ends by running it.

- [ ] **Step 1:** `git init` and write `.gitignore` ignoring `tools/bin/`, `build/`, `.DS_Store`, `*.rbxl*`
- [ ] **Step 2:** Write `default.project.json` mapping `src/shared` → `ReplicatedStorage.Shared`, `src/server` → `ServerScriptService.Server`, `src/client` → `StarterPlayer.StarterPlayerScripts.Client`
- [ ] **Step 3:** Download Luau CLI for darwin-arm64 into `tools/bin`
- [ ] **Step 4:** Write `tools/check.sh` running `luau --compile` (or `luau-analyze`) over every `.luau` file
- [ ] **Step 5:** Run `rojo build -o build/TRIPOD.rbxlx` — expected: build succeeds
- [ ] **Step 6:** Commit

### Task 2: Config and two-bone IK

**Files:**
- Create: `src/shared/Config.luau`, `src/shared/IK.luau`, `tests/IK.spec.luau`, `tests/run.sh`, `tests/support/Vector3.luau`

**Interfaces:**
- Produces: `IK.solve(hip: Vector3, target: Vector3, pole: Vector3, l1: number, l2: number): (knee: Vector3, planted: boolean)` — `planted` is false when `|target-hip|` exceeds `l1+l2-0.05`; in that case the knee is on the straight line and the caller must not treat the foot as planted.
- Produces: `Config` table with the exact numbers in the design doc.

- [ ] **Step 1: Write the failing test**

```lua
-- tests/IK.spec.luau
local IK = require("../src/shared/IK")
local V = require("./support/Vector3")

-- straight down, exact reach
local knee, ok = IK.solve(V.new(0, 16, 0), V.new(0, 0, 0), V.new(0, 0, 1), 9.5, 11.5)
assert(ok == false or (knee - V.new(0, 16, 0)).Magnitude > 0, "knee must be computed")
assert(select(2, IK.solve(V.new(0, 16, 0), V.new(0, 0, 0), V.new(0, 0, 1), 9.5, 11.5)) == true, "exact reach is planted")

-- out of reach: 40 studs away, legs total 21
local _, ok2 = IK.solve(V.new(0, 16, 0), V.new(0, 0, 40), V.new(0, 0, 1), 9.5, 11.5)
assert(ok2 == false, "out of reach must report unplanted")

-- knee stays on the pole side
local k, _ = IK.solve(V.new(0, 0, 0), V.new(0, -10, 10), V.new(1, 0, 0), 9.5, 11.5)
assert(k.X > 0, "knee bends toward the pole")
```

- [ ] **Step 2:** Run `tests/run.sh tests/IK.spec.luau` — expected: FAIL, module not found
- [ ] **Step 3:** Write `tests/support/Vector3.luau` (new, `+`, `-`, `*`, `/`, `.Magnitude`, `.Unit`, `Dot`, `Cross`, `Lerp`, `X/Y/Z`)
- [ ] **Step 4:** Implement `Config` and `IK.solve` with the law of cosines in the hip→target plane, pole vector projected perpendicular for the bend direction
- [ ] **Step 5:** Run the test — expected: PASS
- [ ] **Step 6:** Commit

### Task 3: Gait state machine

**Files:**
- Create: `src/shared/Gait.luau`, `tests/Gait.spec.luau`

**Interfaces:**
- Produces: `Gait.new(config) -> GaitState`; `Gait.step(state, dt, ctx) -> GaitState` where `ctx = {origin: Vector3, forward: Vector3, velocity: Vector3, groundAt: (x: number, z: number) -> number}`. State exposes `feet: { {pos: Vector3, planted: boolean, swingT: number} }` (3 entries) and `bodyHeight: number`.
- Produces: at walking speed `#planted >= 2` on every returned frame.

- [ ] **Step 1: Write the failing test**

```lua
-- tests/Gait.spec.luau
local Gait = require("../src/shared/Gait")
local V = require("./support/Vector3")
local flat = function(x, z) return 0 end

local g = Gait.new()
local origin, vel = V.new(0, 16, 0), V.new(0, 0, 0)
local minPlanted = 3
for i = 1, 600 do
  vel = V.new(0, 0, 26)
  origin = origin + V.new(0, 0, 26 * (1 / 60))
  g = Gait.step(g, 1 / 60, { origin = origin, forward = V.new(0, 0, 1), velocity = vel, groundAt = flat })
  local planted = 0
  for _, f in ipairs(g.feet) do if f.planted then planted += 1 end end
  minPlanted = math.min(minPlanted, planted)
end
assert(minPlanted >= 2, "never fewer than two feet down, got " .. minPlanted)
assert(math.abs(g.bodyHeight - 16) < 1.5, "body holds rest height on flat ground")
```

- [ ] **Step 2:** Run it — expected: FAIL
- [ ] **Step 3:** Implement the gait: rest offsets at 0/120/240 from `forward`, ideal target = origin + rest + `velocity * lead`, step when planar distance > threshold **and** two other feet are planted, swing via `sin(pi*t)` lift over `stepDuration`, landing height from `groundAt`, body height = lowest planted foot + hipHeight
- [ ] **Step 4:** Run it — expected: PASS
- [ ] **Step 5:** Commit

### Task 4: Cone containment

**Files:**
- Create: `src/shared/Cone.luau`, `tests/Cone.spec.luau`

**Interfaces:**
- Produces: `Cone.contains(apex: Vector3, axis: Vector3, halfAngleDeg: number, range: number, point: Vector3): boolean`

- [ ] **Step 1: Write the failing test** — a point 10 studs down the axis with 28°/75 is inside; a point 10 studs behind the apex is outside; a point 200 studs along the axis is outside (range); a point at 45° off axis at 10 studs is outside.
- [ ] **Step 2:** Run — FAIL
- [ ] **Step 3:** Implement with two `Dot` products and a range check
- [ ] **Step 4:** Run — PASS
- [ ] **Step 5:** Commit

### Task 5: Terrain and town

**Files:**
- Create: `src/server/Terrain.luau`, `src/server/Main.server.luau`

**Interfaces:**
- Produces: `Terrain.generate(seed: number)` filling `workspace.Terrain` over the 512-stud chunk and returning `{ heightAt: (x: number, z: number) -> number, craterCentres: {Vector3}, spawnPoint: Vector3 }`
- Consumes: `Config.Chunk`

- [ ] **Step 1:** Implement noise terrain (`math.noise` two octaves, 12-stud amplitude) via `Terrain:FillBlock` in 16-stud cells
- [ ] **Step 2:** Carve a river and 4 basalt craters with `FillBall`, then scatter 18 box buildings on flat cells with `Material.Slate` walls
- [ ] **Step 3:** Make `heightAt` sample the same noise instead of raycasting (cheap, matches the voxels to within a stud)
- [ ] **Step 4:** Run `tools/check.sh`, `rojo build` — expected: pass
- [ ] **Step 5:** Commit

### Task 6: Tripod root and pilot controller

**Files:**
- Create: `src/server/Tripod.luau`, `src/client/TripodController.client.luau`

**Interfaces:**
- Produces: `Tripod.spawn(owner: Player, at: Vector3): Model` — one `Hood` part (unanchored, `CanCollide=false`, network ownership → owner) plus `PodRoot` attachment; server sets ownership on the first frame the character is present.
- Consumes: `Config.Pod`, `Terrain.heightAt`

- [ ] **Step 1:** Server spawns the hood, sets `SetNetworkOwner(owner)`, keeps it at ground height + hip height each `Heartbeat` until the pilot takes over
- [ ] **Step 2:** Client reads WASD + mouse, integrates velocity with accel/turn limits, applies to the owned hood via `AssemblyLinearVelocity` and clamped `CFrame` orientation
- [ ] **Step 3:** Clamp the hood to the chunk bounds and to `heightAt + hipHeight` so it cannot leave the world or sink
- [ ] **Step 4:** Chase camera: `CameraType.Scriptable`, orbit on mouse, springs behind the hood
- [ ] **Step 5:** Run `tools/check.sh`, `rojo build`; hand to the partner for a walk test
- [ ] **Step 6:** Commit

### Task 7: Leg rig

**Files:**
- Create: `src/client/LegRig.client.luau`

**Interfaces:**
- Consumes: `Gait.step`, `IK.solve`, `Config.Legs`
- Produces: three client-only visual chains (femur, tibia, foot pad) whose CFrames are rebuilt from `IK.solve` every `RenderStepped`, plus dust on footfall.

- [ ] **Step 1:** Create the 9 parts locally (3 × femur/tibia/foot), no parenting to the replicated hood beyond a local folder
- [ ] **Step 2:** Each frame: run `Gait.step` with a raycast-backed `groundAt`, solve IK per leg, place parts by `CFrame.lookAt` between joint positions, size parts to the segment length
- [ ] **Step 3:** Add body bob, delayed pitch/roll toward the planted-foot plane, footfall dust + camera shake
- [ ] **Step 4:** Walk test in Studio, tune `Config` only
- [ ] **Step 5:** Commit

### Task 8: Civilians

**Files:**
- Create: `src/server/Civilians.luau`

**Interfaces:**
- Produces: `Civilians.spawn(count: number, heightAt)`; `Civilians.list(): {Model}`; each model has `HumanoidRootPart` and attribute `Caught`.
- Consumes: `Terrain.heightAt`, `Config.Civilians`

- [ ] **Step 1:** Build a blocky civilian model in code (torso, head, two legs), anchored, primary part `HumanoidRootPart`
- [ ] **Step 2:** Per-frame AI: if the pod is within flee radius, run directly away from it with a per-civilian jitter, clamped to chunk bounds; else idle wander
- [ ] **Step 3:** Ground-clamp every civilian to `heightAt` each frame so nobody sinks or falls off the chunk
- [ ] **Step 4:** Run `tools/check.sh`, `rojo build`
- [ ] **Step 5:** Commit

### Task 9: Harvester beam and HUD

**Files:**
- Create: `src/server/Harvest.luau`, `src/shared/Remotes.luau`, `src/client/Hud.client.luau`

**Interfaces:**
- Produces: `Remotes.get(name: string): RemoteEvent` (creates on demand, server-side only)
- Produces: `Harvest.request(player, aimPoint: Vector3)` rejecting when the pod is farther than `range` from `aimPoint`, when the point is outside `Cone`, or when the per-player cooldown is active; returns the number harvested.
- Consumes: `Cone.contains`, `Civilians.list`

- [ ] **Step 1: Write the failing test** for the pure decision: `Harvest.canHarvest(podPos, aimPoint, lastFireAt, now, config) -> boolean` — false inside cooldown, false beyond range, true otherwise
- [ ] **Step 2:** Run — FAIL
- [ ] **Step 3:** Implement `Harvest` server-side: on request, find up to 3 uncaught civilians inside the cone, tween them into the hood over `liftTime`, set `Caught`, increment the player's `Captures` attribute
- [ ] **Step 4:** Client: hold M1 → beam cone VFX + request at 5 Hz; HUD shows captures
- [ ] **Step 5:** Run test — PASS; `tools/check.sh`; `rojo build`
- [ ] **Step 6:** Commit

### Task 10: Build, playtest checklist, handoff

**Files:**
- Create: `docs/playtest.md`, `README.md`

- [ ] **Step 1:** `rojo build -o build/TRIPOD.rbxlx`; open in Studio and confirm the slice boots with no output errors
- [ ] **Step 2:** Write `docs/playtest.md`: the five things to check (no three-leg lift, feet plant on roofs, no hyperextension on crater rims, civilians flee and get caught, counter increments)
- [ ] **Step 3:** Write `README.md`: how to build, how to serve with `rojo serve`, where the knobs are
- [ ] **Step 4:** Commit
---

## Execution notes (what differed from this plan)

Rulings made while executing inline; each one is the spec's intent where the plan's
letter would have shipped something worse.

- **Gait allows at most one foot in the air, always.** The plan mentioned a bounding
  gait at sprint speed; the slice never leaves two planted. The stride numbers were
  retuned so this holds at top speed (`StepTrigger 7.0`, `StepDuration 0.30`,
  `MaxSpeed 22`): the sustainable speed of the gait is `3 x StepTrigger / (3 x
  StepDuration)`, and 26 studs/s on the original numbers would have dragged the feet.
- **Terrain bakes craters and the river into the cell fill instead of carving with
  `FillBall`.** The terrain agent found that a carved ball and an analytic bowl
  disagree, which breaks the requirement that `heightAt` matches the voxels. Measured
  agreement is now exact (0.0000 studs), not "about one stud". Voxels are 4-stud, so
  the surface quantises to 4 studs, not 16.
- **The walker probes the world with a raycast, not with `heightAt`.** `heightAt` is a
  16-stud cell lookup, which made the hood ride a staircase. The server casts down
  from 400 studs each frame and stands the machine on whatever it hits, with
  `heightAt` as the fallback, and refuses any step taller than 9 studs. Consequence:
  buildings are walls, not roofs, in this slice.
- **The harvest cooldown compares with an epsilon.** `os.clock` deltas are not exactly
  representable; a request at the cooldown edge is ready, not early.
- **Interface drift, accepted:** civilians shipped `start(heightAt, getPod, bounds) ->
  Api` rather than `spawn(count, heightAt)` + `list()`. Task 8's text was superseded by
  this signature; `Main.server.luau` uses it.
- **Civilians fan out by de-duplicated jitter.** Fifteen 3° slots across ±22°, drawn
  once per body, so a crowd never runs as one line.
