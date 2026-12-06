# Playtest checklist

Run these in order. Each names what "wrong" looks like.

## The walk

1. **Never three legs in the air.** Full 360° turn, then 50 studs straight. At most
   one foot leaves the ground. Two up means `StepDuration` is too slow for
   `Pod.MaxSpeed` — the stride formula is in the README.
2. **Feet plant on what is there; walls stay walls.** Cross a crater rim: the foot
   sits on the surface, not hovering and not sunk. Walk into a building: it stops
   the machine (9-stud climb limit), without passing through or climbing it.
3. **No hyperextension.** On the steepest rim the uphill knee stays bent. A locked
   straight leg means the foot target exceeded `Femur + Tibia`.

## The hunt

4. **Light changes behaviour.** Sweep the lamp over a cluster: they scatter at speed.
   Kill the beam and approach: they creep. If both behave the same, `Nerve` factors
   or `Config.Spot` are wrong.
5. **Capture is server-honest.** Fire at empty ground: counter does not move. Fire
   from far away at someone visible: nothing is captured.
6. **Waves arrive.** Clear the opening crowd; after `Waves.Delay` a bigger crowd
   appears at least `Waves.Radius` from you and 120 from the last block. HUD count
   tracks people alive, not people spawned.

## The world

7. **The beam bites.** Hold it on a building: after ~1.1 s of dwell it comes apart
   and tumbles. Grass under the beam turns to basalt. `MACHINE DOWN` should not
   appear from this alone.

## The resistance

8. **Survivors telegraph.** A launcher glows and a tracer appears for 0.6 s before a
   rocket. Breaking line of sight during that window cancels it — that is the escape.
9. **Shield before hull.** A rocket drains the cyan strip first; the hull takes the
   overflow and the screen flashes red. Several rockets get you to `MACHINE DOWN`.
10. **Buildings are cover.** Survivors inside a building's footprint must not be able
    to hit you, and their rockets must not pass through walls.

## After any failure

The tape in the bottom-left is the whole diagnosis: red for boot failure, amber for a
subsystem that threw (it names itself), and one grey status line with pod, civilian
count, town parts and whether there is ground under the middle of the chunk.
