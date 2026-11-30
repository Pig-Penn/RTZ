# Path planning design

`addons/path` descends from Zeus Wargame's Planning Mode. This records the durable
design: why the executors work as they do, where RTZ deliberately departs from
Wargame, and the defects already fixed. Open live-test items are in
`docs/Testing.md`.

## Principle

The test is not "does the unit arrive" but **does the drawn line get followed**. A
curator who traces a hedgerow, valley floor or one side of a street has said
something about the route. An executor that hands each leg to the AI loses that: it
rounds corners, re-forms with its group, prefers roads and picks its own altitude.
Wargame moves the unit itself for that reason, and RTZ keeps that decision. What RTZ
rewrote is the implementation: cadence, unbounded waits, missing clocks and
per-point payload.

## Executors

### Infantry: puppeted end to end

`GVAR(infantryExecutor)`: `EXEC_AI` (own navigation everywhere), `EXEC_SPANS`
(puppet only inside Alt-marked stretches), `EXEC_SCRIPTED` (puppet throughout;
default).

- `fnc_setPuppet` is the whole state machine: `disableAI "MOVE"`/`"ANIM"`, a
  directional movement animation, an `AnimDone` re-loop, a `Hit` handler.
  `fnc_followTick` steers the hull toward the leg.
- Walking forward is just the facing span asking for sector 0, so all three
  executors share one code path.
- `fnc_moveAnimation` builds the animation name from stance, weapon, speed mode
  and leg damage and memoises on that key (Wargame walks the animation graph per
  unit per change). Pace follows the group's speed mode.
- Steering offset is `45 * sector + table`. The table values are eyeballed
  constants (sectors 1 and 7 are 45 degrees off the geometric ideal because
  diagonal animations do not displace at 45). Carry them; do not "correct" them.
- `fnc_combatPause` leaves the puppet (`fnc_setPuppet` with `""`) to engage, then
  lets the normal tick re-enter. `ENGAGE_MAX_TIME` bounds it; `ENGAGE_COOLDOWN`
  stops flicker. The stuck clock is held off during an engagement.
- `fnc_openDoors` caches door positions per building class, not per unit per 0.5 s.
- Given up: a puppet cannot take cover or path around an obstacle. `STUCK_TIME` is
  the backstop.

### Aircraft and boats: scripted flight

`GVAR(scriptedFlight)`, default on. `setDriveOnPath` has no effect on Air or Ship,
so the alternative `doMove` chain gives a destination and no line (a traced valley
run becomes a straight leg over the ridge). `fnc_flightTick` sets attitude and
velocity directly from the traced line, on the shared tick.

- Wargame's model and constants: forward vector to the leg, pitch leaned into
  travel, cruise reduced by upcoming bend, speed chased not jumped, helicopter
  flare over the last legs of a one-way path.
- Runs at `TICK_INTERVAL` on the shared handler; correct because `setVelocity`
  persists. Wargame uses a 0.0005 handler per aircraft.
- Liftoff is bounded by `FLIGHT_LIFTOFF_TIME` (no leaked thread when an aircraft
  cannot lift).
- Passed-waypoint test is a swept-segment check in 3D, keeping order through
  return bends and carrying unconsumed movement across the per-tick cap
  (`fnc_advanceFlightPath`, covered by the SQF-VM tests).
- Pitch scales with speed so a hovering helicopter stays level.
- `fnc_endFollow` hands landing back to the AI: hold height, `land "LAND"` for
  ground-drawn paths, then drop scripted velocity. Arrival actions run only on
  successful completion by the same living AI pilot on a local hull. Cancellation
  and replacement release resources without them.
- Cruise is `(config maxSpeed x coefficient) min SPEED_CAP` as m/s (Wargame's
  convention); the `limitSpeed` fallback reads the same figure as km/h.

### Ground vehicles

`setDriveOnPath`, obeyed through the effective commander. `fnc_startFollow` sets
`setEffectiveCommander` only when nobody aboard currently holds it, and only to the
addressed driver. The call is re-asserted (see pitfalls).

## Point storage and commit

- Points are bare **ASL** positions; facing is a **span list** (`PATH_FACING`) with
  an O(1) cursor (`FOLLOW_SPAN`). Wargame stores four values per point in AGL.
  ASL avoids an `AGLToASL` per append; only drawing wants AGL, and it is decimated.
- Animation names cannot be stored at draw time (stance, weapon and speed are known
  only on the owning machine); they resolve there and are memoised.
- A scripted executor walks the polyline literally, so each profile has two commit
  spacings, chosen by `fnc_commitPaths` (`PROF_COMMIT_SPACING` for `doMove`,
  `PROF_SCRIPTED_SPACING` for scripted: 20 m vs 4 m on foot, 80 m vs 30 m air).
  `fnc_reducePath` drops straight-run points and keeps every corner. Arrival radii
  are tube widths on a scripted executor.
- `fnc_startFollow` issues no order. `fnc_launchFollow` issues the first order from
  the tick at `FOLLOW_START_AT`: next tick for a fresh path, one `RETASK_SETTLE`
  later for a re-task (Wargame warns that ordering straight after teardown
  misbehaves). The launch pass re-checks alive, local and still in seat.

## Deliberate differences from Wargame

Do not "fix" these toward Wargame without a specific reason.

| Area | Wargame | RTZ | Reason |
|---|---|---|---|
| Handler cadence | 3-4 PFHs per unit | One shared handler, `TICK_INTERVAL` 0.1; conditions staggered 0.5 s | Several curators, large unit counts, multi-hour ops |
| Point storage | AGL, four values/point | ASL, span list with cursor | See above |
| Draw decimation | Strides at 225/3000/6000 points, duplicated per renderer | One distance-scaled budget shared by both renderers | Simpler, one place to tune |
| Commit | `remoteExec` to all, each discards | One `CBA_fnc_targetEvent` per unit | A 30-unit plan cost every client 30 wasted payloads |
| Blocked samples | Hand-rolled door search | `calculatePath` + splice | Engine pathfinder knows which doors open |
| Path colours | Random picker, up to 600 spins | 12 hand-picked colours, least-used pick, kept on the entity (`fnc_colorFor`) | Distinguishable at 400 m; stable per unit across sessions |
| Planning freeze | Always on, `disableAI "PATH"` | Opt-in, `doStop` | `disableAI "PATH"` would make `fnc_pathKind` reject frozen units |
| PP layer | 1501 | 663201 | Both mods load together; a shared layer lets one destroy the other's tint |
| Executor choice | Always scripted | Settings, default scripted | A mission may refuse to lose a unit's own navigation |

## Pitfalls (defects fixed)

- Strafe spans aimed 45-180 degrees wrong in 7 of 8 sectors: the steering offset
  omitted the sector's own `45 * i` term.
- Fine altitude drag never integrated: the per-frame delta was measured against a
  head that only moves on accepted points (6 m gate). Fixed with a clamped `altDrag`
  accumulator bounded to `+-MAX_SEGMENT`, zeroed on spend, modifier release,
  grab/release and session open/close.
- Land vehicles stalled for good when the engine dropped the driving path.
  Re-assert `setDriveOnPath` after `DRIVE_RETRY_TIME`, and only within
  `DRIVE_RETRY_DIST` of the start (it restarts from the array head). The retry must
  use its own `FOLLOW_RETRY_AT` and never reset `FOLLOW_MOVED_AT`, which is the
  stuck clock.
- A crew swap mid-drag left `grabbed`/`hovered`/`hoveredPoint` on the old unit and
  killed the trace; all three are re-pointed with the record.
- Formation rank was taken after the eligibility `continue`, so a hand-controlled
  follower renumbered everyone behind it; rank is now fixed by selection position.
- Road snapping returned the segment object's origin, giving dots one segment
  apart; it now projects the probe onto the segment from `getRoadInfo` endpoints
  (ground plane, clamped).
- Flight waypoint overshoot test counted any waypoint behind the velocity vector as
  visited; replaced by a bounded swept-segment test.
- Follow teardown ran arrival actions on timeout, destruction, takeover, driver
  replacement and locality loss; now only on completion.
- Replacement paths leaked the old executor's speed cap and combat-pause targeting.
- Puppet entry did not save MOVE/ANIM; cleanup now restores them, removes handlers
  even after ownership loss, and stops writing after locality loss or takeover.
- `startFollow` could start on a stale driver after the network hop; it re-checks
  driver and path kind.
- Wargame calls `landAt` with an argument shape the command does not take; RTZ uses
  `land "LAND"`.
- Wargame waits without timeout for liftoff and engagement; both are bounded here.
