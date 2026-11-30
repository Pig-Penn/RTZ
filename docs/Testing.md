# Testing RTZ

RTZ runs on a listen server with several opposing curators, no headless clients,
and sessions lasting hours. Static checks and the scripted tests below catch
structural and geometric mistakes only. Engine AI, physics, animation, locality
and network behaviour can only be verified in a live mission, using the checklist
at the end.

## 1. Static checks

| Command | Use |
|---|---|
| `hemtt check` | Lint configs, SQF and stringtables. Run before every commit. |
| `hemtt check --pedantic` | Stricter lint; run before a release or a large refactor. |
| `hemtt build` | Development build. Expect one PBO per component (29 at last count). |
| `hemtt launch` | Start Arma 3 with RTZ, CBA, ZEN, LAMBS and the `test.Altis` mission. |

`hemtt launch` reads the default preset in `.hemtt/launch.toml`: CBA, ZEN, the LAMBS
set, ZEC, 3DEN Enhanced, PiR/DHR, and the Reaction Forces / Western Sahara /
Expeditionary Forces DLC. RTZ requires CBA and ZEN, and LAMBS is always loaded with
it. Run `git diff --check` for whitespace errors; keep LF line endings.

## 2. Scripted tests

### Path geometry (SQF-VM, no game needed)

Covers `addons/path/functions/fnc_advanceFlightPath.sqf`: the swept-segment
waypoint test (overshoot, hairpins, vertical paths, duplicate points, empty path,
the per-tick work cap and resuming from a returned index). Pure geometry, 18 cases.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools/tests/test-path-geometry.ps1 -SqfVm C:/path/to/sqfvm.exe
```

- The script runs the production function body (only the framework `#include` is
  stripped) and reads `MAX_SKIP` from `addons/path/script_component.hpp`.
- Test cases live in `.hemtt/missions/test.Altis/rtz_path_geometry.sqf`.
- It writes a temp script, removes it afterwards, and fails unless the output
  contains `RTZ path geometry: N cases passed` with no `[ERR]`/`[FAT]`.
- Last validated with SQF-VM v2026.04.03-ed9f5f5.
- SQF-VM is a geometry runner only. It is not evidence for AI, physics,
  animation or network behaviour.

In-engine alternative, from the debug console of the test mission:

```sqf
rtz_path_fnc_advanceFlightPath call compile preprocessFileLineNumbers "rtz_path_geometry.sqf"
```

### Job lifecycle (in-engine integration)

`.hemtt/missions/test.Altis/rtz_job_lifecycle.sqf`. Run **on the server** in the
test mission with RTZ and CBA loaded:

```sqf
[] execVM "rtz_job_lifecycle.sqf"
```

It creates disposable objects and workers, drives the real `progressJob` runner
and the repair functions, deletes its fixtures, and reports failures to the RPT
and system chat. It covers:

- Deleted job owner cancels and cleans up exactly once.
- A superseded job does not clean up its replacement; the replacement completes once.
- Normal completion.
- Stale versus current release tokens.
- Later worker arrivals joining an existing job.
- Rejected registration when the target is gone.

It uses real PFHs and objects but is not a multiplayer simulation, so locality and
ownership transfer still need the checklist below.

## 3. Profiling

Performance claims are not trusted without measurement. From the debug console on
the machine under test:

```sqf
RTZ_perf = true;
```

- Local is enough on a listen server. `publicVariable "RTZ_perf"` reaches a
  dedicated server's producers.
- `fnc_perfReport` runs on every machine and flushes to the RPT every 10 s
  (`PERF_REPORT_INTERVAL`), then clears, so each line is one window.
- Each producer reads the flag itself; with it off the cost is one `getVariable`
  per producer per tick. `fnc_perfSample` is never the gate and must not be
  called per frame or per entity.
- Line format: `[RTZ perf] <id>  avg Xms max Yms n=N  <counters>`. avg is the
  steady-state cost, max is a spike, n is samples in the window.
- Ids named in the headers: `spotCheck` (scales with curator sides x hostiles;
  counters `sides hostile grps chev`), `collectSides` (scales with unit count;
  `units sides reps`), and one id per registered renderer, named as the display
  registered it (e.g. `rtz_spotting_spots`, scales with how much is spotted).
  See the headers of `addons/core/functions/fnc_perfSample.sqf` and
  `fnc_perfReport.sqf` for the full list.
- A trailing `--- fps N (min M) ---` line reports frame rate for the window.
- Timing the three paths separately shows whether a drop tracks unit count,
  curator count or spotted count. Compare before and after under comparable
  loads; claim no speedup without both.

## 4. In-game regression checklist

None of this has been run in a live mission. Use disposable units in `test.Altis`,
with path planning enabled temporarily (it stays off by default). Use a host plus
a second curator wherever ownership matters.

### Path: flight and boats

- [ ] Wide hairpin with later points behind the aircraft and an altitude change on the return leg: every leg followed in order
- [ ] Straight high-speed route and a looping patrol follow correctly
- [ ] Helicopter route ending at ground level: run to completion lands
- [ ] Expire follow end time while airborne: releases at current height, does not land at the unvisited endpoint
- [ ] Pilot death and player takeover mid-route: no new landing or zero-velocity command from RTZ
- [ ] AI-executed aircraft/boat route, scripted flight on, then replacement route: old speed cap gone after the new route ends
- [ ] Re-task during the settle interval: same result
- [ ] Plane holds the traced line through a corner (else raise `FLIGHT_TURN_PLANE` / lower `FLIGHT_TURN_FULL`)
- [ ] Helicopter does not oscillate around cruise (else lower `FLIGHT_DECEL`)
- [ ] Cruise units sane: m/s on the scripted branch, km/h on the `limitSpeed` fallback
- [ ] Steep climb: helicopter ordered straight up keeps heading, only the nose moves; no `setVectorDirAndUp` degeneracy

### Path: infantry (puppet)

- [ ] Vary initial MOVE/ANIM flags, run and finish a puppet path, trigger a combat pause: both flags return to initial values
- [ ] End a path during an engagement: forced target/watch cleared
- [ ] Puppet does not stall on slopes, corpses or doorframes (else raise `ARRIVAL_PUPPET`; if it cuts corners, lower it and `PROF_SCRIPTED_SPACING`)
- [ ] Strafing spans aim correctly in all eight sectors
- [ ] Doors open on the terrain and building sets actually used (non-standard naming fails silently)

### Path: planning and drawing

- [ ] Alt fine altitude drag changes altitude; Shift coarse drag still works; a frame hitch does not wedge the drag
- [ ] Crew swap mid-drag keeps the trace, grab and hover alive
- [ ] Formation followers keep their rank when one is taken over by hand
- [ ] Road snapping follows a curve along the road, not a row of segment origins

### Path: ground vehicles and AI fallback

- [ ] Land vehicle whose path is dropped by the engine (group re-form, LAMBS reaction) restarts within ~10 s, and only if still near its start
- [ ] A vehicle that cannot start is abandoned at `STUCK_TIME`, not re-issued for the whole timeout
- [ ] Vehicle whose commander is in another group obeys `setDriveOnPath`
- [ ] AI fallback `doMove` does not re-issue every tick on any terrain (`REPLAN_TOLERANCE` 3 m vs navmesh snap)

### Path: locality and ownership

- [ ] Puppet entry/exit restores MOVE/ANIM; event handlers are removed after ownership loss
- [ ] Transfer pathed unit and hull host -> second client -> host: old owner stops movement/animation writes and removes handlers
- [ ] Inspect AI flags and speed limits on both owners after transfer (cross-owner restoration is not implemented; the test decides whether it is needed)
- [ ] Change drivers between sending and receiving an order: previous driver gets no executor
- [ ] Infantry, land vehicles, aircraft and boats all pass the common entry-point validation

### Repair and jobs

- [ ] Repair with engineers owned by each machine: both contribute, finish, clear working pose, rejoin groups
- [ ] Re-task a working engineer to a mine or loot errand, then destroy/delete the old repair target: old cleanup does not cancel the new errand
- [ ] Delete a target during the approach-to-registration hop: engineer leaves the repair pose
- [ ] Second engineer joins after one repair tick, target then deleted: both released
- [ ] Ownership transfer during an errand, then repeat orders: token replication and local animation state correct

### Distributed observation (when implemented)

- [ ] Host and second curator, each with units they created
- [ ] Ownership transfer while selected
- [ ] Unsubscribe/reselect with delayed replies shows no stale data
- [ ] Disconnect and reconnect
- [ ] `RTZ_perf` before and after under comparable loads
