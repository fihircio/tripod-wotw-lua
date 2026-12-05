# Playtest checklist

Five things decide whether the walk reads as a machine or as a bug. Run them in
order; each one names what "wrong" looks like.

1. **Never three legs in the air.** Watch a full 360° turn and a 50-stud straight
   walk. At no point should more than one foot leave the ground. If two go up, the
   gait budget is being exceeded — check `StepDuration` against `Pod.MaxSpeed`.
2. **Feet plant on what is there, walls stay walls.** Walk across a crater rim: the
   foot should sit on the surface, not hover above it and not sink into it. Walk into
   a building: the machine should stop, not pass through and not climb the wall (a
   12-stud building is above the 9-stud climb limit; a low ruin is meant to be
   climbable). A hovering foot means the ground raycast is missing the part.
3. **No hyperextension.** On the steepest crater rim, the uphill knee must stay bent.
   A straight, locked leg (or one that flips outward) means the foot target exceeded
   `Femur + Tibia`; the `IK.solve` reach flag should have caught it — check that the
   rig is dimming unreachable feet.
4. **Civilians flee and get caught.** Approach a group: they should run away from the
   pod, not through buildings, and stop at the chunk edge. Hold LMB aimed at two or
   three of them: they lift into the hood and disappear, and the counter goes up by
   the number you took.
5. **The counter is honest.** Fire at empty ground: the counter must not move. Fire
   from across the map at a visible civilian: nothing should be captured (the server
   re-checks range and cone; a client that lies gets nothing).

## Feel notes (not bugs yet)

- Dust without a thud reads light; audio is the next cheap win.
- The hood leans with the terrain normal, not with the footfall. It should also dip
  on each step — that is the next animation pass.
- Walking backward looks wrong because the feet lead backward too; reverse should
  step behind, not ahead.
