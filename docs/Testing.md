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

### Path smoothing (SQF-VM, no game needed)

Covers `addons/path/functions/fnc_smoothTail.sqf`: curves, corners, hairpins and
climbs keep every point over open ground; dragging back takes the line up; a hook is
cut with the facing span inside it, unless a wall crosses the shortcut. 12 cases.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools/tests/test-path-smoothing.ps1 -SqfVm C:/path/to/sqfvm.exe
```

Test cases live in `.hemtt/missions/test.Altis/rtz_path_smoothing.sqf`. The runner
reads the array layouts from `addons/path/script_component.hpp` and replaces the one
raycast with a flag the tests set. SQF-VM has no `break` or `continue`. Last validated
with SQF-VM built from source at `e116c84`. In engine (the wall case is skipped):

```sqf
rtz_path_fnc_smoothTail call compile preprocessFileLineNumbers "rtz_path_smoothing.sqf"
```

### Cover slot pairing (SQF-VM, no game needed)

Covers `addons/cover/functions/fnc_assignSlots.sqf`: left-to-right pairing, an
offset line, a line facing east, more men than slots, more slots than men, empty
inputs and tied positions. Pure geometry, 8 cases.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tools/tests/test-cover-slots.ps1 -SqfVm C:/path/to/sqfvm.exe
```

Test cases live in `.hemtt/missions/test.Altis/rtz_cover_slots.sqf`; the runner reads
`SLOT_POS` and `SLOT_DIR` from `addons/cover/script_component.hpp` and otherwise works
like the path geometry runner above. SQF-VM v2026.04.03 leaves an array of arrays
unsorted (Arma orders it element by element), so the runner routes each `sort true`
in the function through an insertion sort with Arma's order; nothing else is
replaced. Last validated with SQF-VM v2026.04.03-ed9f5f5. In engine:

```sqf
rtz_cover_fnc_assignSlots call compile preprocessFileLineNumbers "rtz_cover_slots.sqf"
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

### Multiplayer (in-engine, scripted)

`tools/tests/run-ingame.ps1` runs a real multiplayer session on this PC: a dedicated
server (`arma3server_x64.exe`) plus one or two game clients, all loading the fresh
build plus CBA, ZEN and LAMBS from the Workshop folder. The mission
`tools/tests/ingame/rtz_mptest.VR` is self-checking: it skips the lobby, makes each
player a curator, has the clients spawn AI **local to themselves** (the locality of
curator-spawned AI), feeds the stream engine directly (no Zeus UI), and logs
`RTZTEST PASS|FAIL <check>` to each machine's RPT. The harness waits for
`RTZTEST DONE` from every machine, prints the results, and stops what it started.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/tests/run-ingame.ps1 -Clients 1
```

| Mode | Processes | Covers |
|---|---|---|
| `-Clients 1` (smoke) | server + 1 client | Client-owned AI through `streamOwner` (unit, vehicle, destination, target, aim streams), `weaponDirection` read on the client for a local and a server-owned man (Draw Aim), a server-owned control unit through the server path, spotting knowledge from the client's AI, the `CBA_missionTime` clock, Take Cover on the cover course (slot search, sprint, arrival and hold, release on a new waypoint) |
| `-Clients 2` (full) | server + 1 client + 1 headless client | All of the above, plus a third machine: the headless client owns the enemy AI (spotting and fire-blink against a different remote owner) and a unit the player watches (a stream entry gathered on a machine that is not the observer) |

Needs Steam running and the three Workshop items subscribed; uses a lot of RAM.

**Status (2026-11-30):** both modes pass every check with no script errors. The full mode uses a **headless client** rather than a
second player because Arma refuses a second session on the same Steam account; a
headless client runs from `arma3server_x64.exe -client` and needs no login. What that
leaves uncovered is a second *curator's* own view (e.g. East's spotting picture),
which needs a second Steam account on another machine.
Options: `-NoBuild` reuses the last build, `-KeepRunning` leaves the processes up
(for the visual checks below), `-TimeoutSec`. RPTs and profiles land in
`.hemttout/ingame/<timestamp>/`. It does **not** cover the Zeus selection UI, the
listen-server host's own view, or anything visual.

### Load test (performance baseline)

`-Load` swaps the checks for `rtz_loadtest.VR`: a deployment-profile scenario (about
360 AI on three sides, most out of contact, the AI split between server, player client
and headless client), with `RTZ_perf` on everywhere and the client in Zeus with a
24-man + 4-vehicle selection. `collect-perf.ps1` then writes `perf.csv`, `stats.csv`,
`summary.csv`, `telemetry.csv` and `bench.csv` (the client's end-of-run renderer
micro-benchmark) next to the RPTs, and can be re-run on any run folder. Results and the scenario's limits: [Performance.md](Performance.md).

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/tests/run-ingame.ps1 -Load -Minutes 12
```

### Visual checks (driving the game window)

For what only a picture shows (do tags and overlays actually draw, in the right
place), run the harness with `-Clients 1 -KeepRunning`, then in the `client1` window:

1. Wait for the RTZTEST lines to finish (about 45 s after joining).
2. Press `Y` to open Zeus. The test units are near grid 2000/2000 on VR; the West
   group walks north towards the East group.
3. Select the West group and the MRAP; switch on Draw Destinations / Draw Targets /
   Draw Aim from the RTZ context menu; check unit tags, vehicle tags, the three
   overlays, and the spot chevrons over the East group.
4. Take Cover: the server builds a cover course at (1900, 2100), about 100 m west
   of the test groups (sandbags, HESCO, a tall wall, a wreck, a concrete barrier;
   all face north). Spawn a squad just south of it, select it, and use Take Cover
   from the context menu (checklist under "Take Cover" in section 4).
5. Close the processes when done (or let the next harness run refuse to start while
   they are up).

Claude can do this with desktop control (screenshots and clicks on the Arma window);
it is slow and best kept to a few spot checks. For a picture only, a `PrintWindow`
capture (flags 3) of the client's window includes the Zeus UI and the drawn overlays;
the SQF `screenshot` command leaves the UI layer out.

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
- Ids named in the headers: `spotCheck` (the whole detection tick summed over its
  frames; scales with curator sides x hostiles; counters `sides hostile grps chev`),
  `spotStart` / `spotClassify` / `spotSide` / `spotScore` / `spotFinish` (one frame each of that tick: their max is
  the per-frame spike), `collectSides` (scales with unit count;
  `units sides reps`), and one id per registered renderer, named as the display
  registered it (e.g. `rtz_spotting_spots`, scales with how much is spotted).
  See the headers of `addons/core/functions/fnc_perfSample.sqf` and
  `fnc_perfReport.sqf` for the full list.
- Other ids: `streamServer` (whole tick) and `gather_<stream>` (build and gather per
  stream) on the server; `owner_<stream>` and `spotOwner` on machines gathering for
  their own AI; `selPoll` (curator selection) and `rcScan`.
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
- [ ] Curves drawn over open ground stay curves, on foot, by vehicle, by boat and by
      air (they used to snap to a straight line); a long one still draws smoothly
- [ ] Dragging back along the line just drawn takes it up again. Formation followers
      shorten with it, and none keeps a piece of the line that was taken up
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

### Take Cover

- [ ] Slots appear along walls, sandbags, rocks, wrecks and a dug trench, one per
      soldier up to the cap, and face the cover; none appear on bushes, on other
      soldiers, in water, or on a different storey from the cursor
- [ ] Re-using Take Cover on a squad that already holds a wall offers it the same
      wall: men standing in front of or at the cover do not hide it or change the stances
- [ ] A second squad sent to a wall the first holds fills the gaps and is not put
      on top of anyone; an unspotted ENEMY at a slot does not make it disappear
- [ ] Every selected soldier killed while the session is open closes it
- [ ] A bare hillside (10-30°) offers no slots, while a ditch, crest or dug trench
      on that same hill still does (`TERRAIN_LIP`)
- [ ] Holding Alt cycles spacing once, not continuously
- [ ] Stance icons match the cover: low wall crouched, chest-high wall standing,
      taller-than-head wall offered only at its corners
- [ ] Alt cycles spacing 1.5 / 2.5 / 4 m and re-plans at once
- [ ] Clicking in open ground does nothing and leaves the session open; right
      click, Escape and leaving Zeus all close it, and ZEN's context menu works after
- [ ] Soldiers reach their slots without crossing paths, are set onto the slot,
      face the cover, take the stance and stay put
- [ ] Under fire, the sprint (scripted, MOVE/ANIM off) does not stop to shoot back,
      and the soldiers fight normally once in cover. Watch how it looks: the sprint
      animation, the turn, the stop
- [ ] A soldier with a wall between him and his slot, or more than 75 m away, walks
      (doMove) instead of sprinting into it
- [ ] A sprint blocked by something the line test missed (fence, parked vehicle)
      falls back to the ordinary walk within about 1.5 s and still reaches the slot
      (2.5 m arrival radius, fresh timeout)
- [ ] A prone soldier ordered into cover gets up and sprints, rather than dropping to
      a walk at the first stuck check
- [ ] A normal Zeus move on the squad (and a Shift-appended waypoint) releases
      everyone back to formation and AUTO stance within about a second
- [ ] A squad that completes an existing waypoint while in cover is NOT released
- [ ] A Zeus move given while the squad is still running to cover: nobody holds
      on arrival
- [ ] LAMBS contact while holding: note whether LAMBS pulls men off their slots;
      anyone moved more than 3 m gets stance and watch handed back
- [ ] An RTZ errand (loot, mine, Reset) given to a held man takes him cleanly
- [ ] Units owned by another machine (client-spawned seen by a second curator,
      headless client): the order runs where they are local
- [ ] Unit tags: each held man shows the green In Cover icon after the Disciplined
      icon and before the threat icon, hovering reads "In Cover"; it goes within a
      stream tick of a Zeus move, an RTZ errand, death or being pushed 3 m off the
      slot, and the Show In Cover Icon setting hides it
- [ ] `RTZ_perf`: no measurable cost with the session closed and nothing held; the
      session's plan stays reasonable in dense town terrain

### Head tags

- [ ] Share Squad Status: members matching their leader's word show none; the word
      returns on them when the leader is deselected, mounts, goes down or flees,
      and when the setting is switched off
- [ ] A unit tag next to a vehicle tag stacks below it instead of printing over it;
      switching vehicle tags off in settings leaves no phantom gap in the stacking
- [ ] Warning Icons: a damaged hull shows a red wrench and a low-fuel one an amber
      jerrycan left of its tag (both side by side when both apply, centred on a
      tag with no text), and the words come back when the setting is off; a unit
      tag beside it stacks clear of the icons, not just of the text

### Distributed observation (owner-side gathering)

Needs the listen-server host plus at least one other curator client, each with
AI they spawned themselves. Statically checked only; none of this has run in-game.

- [ ] Client curator's own infantry: unit tags and selection dialog show live AI
      fields (morale, suppression, task/tactic), not the "no live data" note
- [ ] Client curator's vehicles: vehicle tags show crew state (FLEEING, LAMBS task)
- [ ] Destination and Target overlays draw for the client curator's own units
- [ ] Target overlay's stale-dim ages correctly for client-owned units (the
      sighting time is converted to `CBA_missionTime` on the owner)
- [ ] Supply lines still draw and progress correctly (clock moved to `CBA_missionTime`)
- [ ] Spotting: a side whose AI belongs only to a client curator gets group icons,
      chevrons and radio callouts for enemies that AI can see
- [ ] Fire-blink flashes when a spotted, client-owned enemy fires
- [ ] Ownership transfer while selected (e.g. Zeus "transfer to server", or
      `rtz_control`'s ownership transfer): overlays recover within a tick or two
- [ ] Deselect / reselect quickly: no stale entries reappear
- [ ] Client disconnects with units selected by another curator: their spotting
      knowledge expires within `SPOT_REPORT_TTL` (3 x interval, min 10 s)
- [ ] JIP curator spawns units, then selects them: overlays populate
- [ ] `RTZ_perf` on host and client, before and after, under comparable loads
- [ ] Performance cases the scripted baseline cannot reach ([Performance.md](Performance.md)):
      a real listen-server host; two opposing curators (`spotCheck` at `sides=2`); a
      real Zeus selection (`selPoll` has only been measured on an empty one)
- [ ] Detection spread over frames, with two opposing curators: both sides get their
      icons and callouts, each side runs in its own `spotSide` + `spotScore` frames, and neither
      side's icons flicker between ticks (the scripted tests have one curator side)
- [ ] A spotted squad leader deleted by Zeus mid-tick: no script error; the group
      re-anchors on the next tick

### Discipline (`discipline`)

Checked statically only (`hemtt check` passes); engine behaviour is unverified.

- [ ] **First check:** a Disciplined squad with an enemy in view fires from
      where it stands and does not leave formation to chase (`disableAI "TARGET"`
      with `AUTOTARGET` left on). If it stops firing, drop `TARGET` from
      `DISCIPLINE_FEATURES` in `discipline/script_component.hpp`
- [ ] A Disciplined vehicle crew still engages (commander-to-gunner
      target assignment may run through `TARGET`), and an RTZ Attack order on a
      Disciplined squad still closes and engages. If either fails, skip `TARGET`
      for mounted men or drop it
- [ ] Under fire: no going prone, no cover hunting, no switch to COMBAT pace, no
      LAMBS flanking/assault; a Zeus waypoint is obeyed at once
- [ ] A squad already in COMBAT drops to AWARE when toggled on
- [ ] Toggle off restores the prior AI (a man with `COVER` disabled by the mission
      maker keeps it disabled)
- [ ] Shift+G and the context entry agree; the label reads Enable/Release by any-off-wins
      on a mixed selection; a vehicle selection toggles its crew's whole squad
- [ ] Ownership transfer (curator disconnects, Take Ownership, remote-control
      rebuild): the units stay Disciplined on the new owner
- [ ] Reset on a Disciplined squad: normal AI comes back, the menu offers "Enable" again
- [ ] A man joined (ZEN/editor join) to a Disciplined squad is Disciplined
      within ~5 s; a man moved out of one gets his AI back within ~5 s
- [ ] After releasing every Disciplined squad, `rtz_discipline_sweepPFH` reads -1 on
      each machine that owned some (the sweep stopped itself)
- [ ] Dismount lock + Discipline, released in either order: LAMBS stays off
      until both are released, then comes back
- [ ] Surrender then stand down a Disciplined man: he is Disciplined again
- [ ] Unit tags: a Disciplined man's tag shows the blue shield icon first on the
      right, hovering reads "Disciplined", it appears/disappears within a stream
      tick of toggling, and it also shows on a remote curator's units
- [ ] Vehicle tags: a vehicle with a Disciplined crew shows the same shield left of
      its text, nearest the text and ahead of any repair/refuel glyph
- [ ] Reset on a Disciplined squad, then wait 10 s: it does NOT come back under
      Discipline (Reset now clears the squad markers the sweep reads)
- [ ] **Hold Ground** (context menu under the toggle): the squad, leader
      included, stops on the spot and stays there while it fires; the tag glyph
      becomes the Hold icon, hover "Disciplined: Hold Ground". On an undisciplined
      squad it turns Discipline on as well
- [ ] Hold Ground, then drag one man 30 m with Zeus (or move him with Place):
      he stays where he was dropped and holds there (re-posted, not walked back)
- [ ] Hold Ground with a man nudged a few metres off his post by something other
      than a teleport (e.g. a doFollow from another component): he walks back within
      a second or two and stops; no endless re-ordering when he stops a little short
- [ ] Hold Ground, then a path (rtz_path) on one man: he follows it and is not
      pulled back
- [ ] Hold Ground, then a Zeus move: the stance ends within ~1–2 s, the whole squad
      moves off together, tags go back to the shield, Discipline stays on
- [ ] Clicking "End Hold Ground": the squad resumes its old waypoints, still
      Disciplined
- [ ] **Defensive**: the men take cover, go prone, switch to COMBAT and engage on
      their own, but nobody gets more than ~40 m from his post; after the fight
      (group back out of COMBAT) everyone walks back within ~5 m of his post. Note
      whether a doStopped man with TARGET on moves to engage at all
- [ ] Hold Ground -> Defensive -> Hold Ground: each switch re-posts the squad where
      it stands, and the AI features follow the stance (no prone in Hold)
- [ ] A held squad: an RTZ errand (loot, mine, repair) takes one man cleanly and he
      is not dragged back to his post; the rest keep holding
- [ ] A held vehicle crew: the vehicle stays put; a Zeus move ends the hold
- [ ] Hold Ground on a squad owned by another machine (remote curator's units):
      the hold applies there, and the stance survives an ownership transfer
- [ ] Release Discipline on a held squad: everyone rejoins formation; turning it
      back on starts with no stance
- [ ] Context menu order under RTZ Control: Enable/Release Discipline, then Hold
      Ground, then Defensive Stance, then the dismount lock (priorities 5 / 4.8 /
      4.6 / 4; check ZEN sorts fractional priorities)
- [ ] Hold Ground, then loot (or repair, lay a mine) with one man: when the errand
      ends he walks back to his post and holds it; a Zeus move during the errand
      ends the stance and he does not walk back
- [ ] Hold Ground, then a path on one man: when it ends he holds where it left him
- [ ] Hold Ground, then Assemble a static: the gunner stays on the static and is
      held there; the assistant walks back to his post
- [ ] Hold Ground, then Take Cover on the squad: the men stay in cover (no walk back)
- [ ] Hold Ground, then dig (or loot) with one man and drag him 50 m with Zeus
      mid-errand: the errand stops and he holds where he was dropped, not back
      at his old post
- [ ] Hold Ground, then Take Cover on the squad, then drag one man out of his
      slot: within ~2 s he is held (stopped) where he was dropped
- [ ] Hold Ground on a remote owner's squad: the hold starts and is NOT ended on
      the first sweep (the published waypoint mark matches the owner's own reading;
      if it ends at once, the positions differ between machines by more than
      `MARK_TOLERANCE`)
- [ ] Hold Ground on a remote owner's squad and a Zeus move in the same second
      (before the order lands, e.g. under lag): the hold ends within ~1-2 s
- [ ] Take Cover first, then Hold Ground, then End Hold Ground (and, separately,
      Release Discipline): the men stay on their cover slots, and a Zeus move
      afterwards releases them from cover as usual
- [ ] A surrendered man in a squad switched to Defensive keeps his hands up (no
      TARGET back); stood down, he takes the squad's stance

### Repo review fixes (2026-12-25)

Checked statically only, apart from the officer area hand-over and the assembly token
test, whose logic was also run in SQF-VM.

- [ ] Remote control a man given custom skill, no damage and the Medic trait, then
      release him: all three are still set on the rebuilt man. An untouched man can
      still be hurt after a release, on the host and on a client curator
- [ ] A mission-made custom trait (`setUnitTrait [name, true, true]`) survives the same
      release, with no script error
- [ ] Remote control an officer who holds an editing area, on foot, and release him:
      the area is still there 15 s later, Remove Area works on him, and killing him
      removes it. Repeat with a client curator
- [ ] Restrict Servicing on, one editing zone: ZEN's Heal module on a man outside it is
      refused with "Outside an editing zone", inside it heals. With no zones it heals
- [ ] Slide a vehicle whose driver has `disableAI "PATH"`: PATH is still off after the
      slide. An ordinary driver drives normally afterwards
- [ ] Assemble a static, then Reset or re-task the gunner while the crew kneels: both
      keep their bags and no static appears. Re-task him during the animation: he is
      not pulled into the gun
- [ ] Pick a squad by its group icon only: the stance keys, Inventory, Slide (crewed
      vehicle), fly height (its pilot's aircraft), Hold Fire, Shift+T and Path all act
      on it. Fly height with only a passenger squad's icon picked does nothing
- [ ] A cruise missile that flies longer than 30 s keeps its marker until impact, and
      the marker goes at impact
- [ ] Tick and untick Selection Info mid-mission: the Behaviour entry appears and goes
      on the next menu open
- [ ] `RTZ_perf`: the unit and vehicle feeds now run at the 0.3 s they are set to, not
      0.5 s. Compare `gather_unit` / `streamServer` with 24 infantry selected, and
      raise Data Refresh Interval if it costs too much

### Airstrike and path fixes (2026-12-25)

`hemtt check` passes. The run-in was also modelled in Python and the land arrival test run
in SQF-VM; nothing here has been run in game.

- [ ] Airstrike: order runs from several headings and distances, a slow plane and a fast
      jet. Each reaches the attack run, lined-up ones on the first pass, the rest after
      one loop behind the start. The dive into the run does not hit rising ground
- [ ] Order a walked path for a man sprinting to a Take Cover slot: he walks it, and
      afterwards obeys ordinary moves (he used to stay frozen)
- [ ] While a man walks a path, give him each of: an errand (mine, loot, repair), Take
      Cover, Reset, a Discipline stance, a surrender, a Zeus move for his squad. The path
      ends at once and the new order is carried out. Repeat with a client curator
- [ ] A squad with a waypoint attached to a moving vehicle, or that completes a waypoint,
      keeps following its path
- [ ] A patrol (on foot, by vehicle, by helicopter) is still running after Path Timeout
- [ ] A vehicle on a looped path drives whole laps; one on a hairpin that passes its own
      end drives to the end; each stops or laps once, not over and over
- [ ] Slide a vehicle that is on a path: it slides and stays. Slide a supply truck on its
      way to a resupply: it carries on afterwards
- [ ] Order a man into a vehicle while he walks a path: he sits normally in his seat
- [ ] Hold While Planning on: units start their path when planning closes, and units with
      nothing drawn go back to their squad
- [ ] A friendly round hitting a man on a path does not make him shoot back

### Reload and Squad Hide fixes (2026-12-25)

Built and checked statically only.

- [ ] Reload: a tank that popped smoke once, with no fuller spare on that turret, no
      longer offers Reload. An HMG vehicle with a half-used belt and a full spare
      does; after the reload the offer goes. Check a vehicle another curator owns
      too: `weaponState` is read there from a machine where it is not local
- [ ] Squad Hide on a squad with a player in it: the AI hide, the player does not, and
      the squad comes back complete. A squad of players only, or a vehicle a player
      is in, is not offered the action
- [ ] Squad Hide a squad, then have a player take over one of the hidden men: he can
      be brought back with the same action

### Review fixes (2026-12-14)

Built and checked statically only (`hemtt check` passes).

- [ ] Spotting: shoot the leader of a spotted enemy squad. The squad's icon stays
      up (it moves onto the new leader), its chevrons do not flicker, and no
      second "Contact!" callout comes inside the 120 s cooldown
- [ ] Spotting from a client curator's own AI, with one man of that squad
      surrendered (rtz_captive) and listed first: the squad still spots enemies.
      `RTZ_perf`: the `spotOwner` payload stops changing once old contacts decay
      below 1.0
- [ ] Remote control a man in a Defensive squad and release him (Rc Reset on).
      Within a second he is back on Discipline with a post where he stands; move
      the squad: he follows the others and drops Defensive's AI with them. A man
      remote-controlled while in Take Cover comes back with no In Cover icon and
      his stance free
- [ ] Reset (Shift+`) a squad mid-errand: an assemble walk does NOT build the
      weapon in place afterwards and no timeout toast comes; a man sprinting to
      cover stops sprinting and does not re-send his walk
- [ ] A Hold-stance squad with one man walking to loot or repair: switch it to
      Defensive. The walker stops where he is and holds there, with no failure
      toast later. A man already in Take Cover keeps his slot
- [ ] Assemble a two-bag static, then give only the gunner another order
      mid-walk: the assistant rejoins formation (LAMBS active, stance free)
- [ ] Hold stance, then Take Cover, then drag a man 5–10 m off his slot: he holds
      where he was dropped instead of walking back to his old post
- [ ] Select a player's body and press I: the gear dialog opens and the player is
      not pulled into the gear animation. A vehicle with a player driver and an
      AI gunner: the gunner rummages
- [ ] Attack picker over an enemy squad parked with Squad Hide: no Attack tint, and
      confirming targets nothing there
- [ ] Disassemble a two-bag static in a squad with a player in it: the player is
      never picked to carry the tripod
- [ ] Vehicle tags: kill two of a tank's crew. The crew field shows the living
      count instead of hiding as full
- [ ] Shift+T a squad while safe, start a firefight, then press Enter: engaged
      units are refused with "Engaged". A unit that walked off while the session
      was open is range-checked from where it stands (the ghost goes red at the
      limit from there)
- [ ] Captive: a prisoner's captors (and, with no captor curator, his old owner)
      get no refund for deleting him after the capture payout
- [ ] Loot: eight men on two bodies, take weapons, vests and backpacks on. Count
      what they end up with against what the bodies held: nothing duplicated
- [ ] Surrender a client curator's squad and transfer it (rtz_control) in the same
      moment: the men end up surrendered and frozen on the new owner, not
      flagged surrendered and still fighting
- [ ] Airstrike: a gun run and a bomb run on flat ground with a fast jet. It pulls
      off when the firing ends, well short of the impacts, and survives. A guided
      missile still hits (the laser mark stays up through the pull-off)

### Bug-sweep fixes (2026-12-12)

Built and checked statically only.

- [ ] Supply: a car with its tyres shot out (and a tank with a track off) near a
      repair truck: Resupply → Repair is offered, the truck repairs it, and the
      order reports complete (the deficit now reads the worst hit point too).
      Note whether a cracked window alone now offers a repair, and whether that
      is wanted. If any hit point (glass, lights) survives the engine's Repair,
      the order stalls as "supply empty" and Resupply stays offered: then cap the
      hit-point term to the parts that matter
- [ ] Economy: place a tank platoon from the Groups tree, then delete one tank:
      its cost is refunded. Delete a crewman of another tank: no refund. An
      infantry group's men still refund one by one. A unit placed straight into
      a mission-placed empty vehicle: deleting that vehicle refunds nothing
- [ ] A curator who disconnects (Zeus slot with AI enabled) while a resupply or an
      errand of his runs on a listen server: the host sees no "Resupply complete"
      or errand toast meant for him. A curator remote-controlling an AI still
      gets his toasts (`isPlayer` on his own body stays true)
- [ ] Airstrike on a client curator's own jet; disconnect that client mid-run: on
      the host the jet's group is back to its old behaviour and combat mode (it
      engages again), and the laser mark at the aim point is gone. An ordinary
      strike still restores as before, and a re-ordered strike is not torn down.
      This relies on the class "Local" handler firing on the server for a
      disconnect transfer, as rtz_captive's does
- [ ] Officer: two curators (one an admin Zeus) both plant an area on the same
      officer; the first removes his: the second's area still shows its zone ring
      to the enemy and still bars an aura on the officer; once both are removed
      the ring goes
- [ ] Place: a boat (and a swimmer) on the sea, Shift+T tapped twice with no
      drag: it is placed on the sea surface, not on the seabed; a squad tapped
      onto a pier lands on the deck
- [ ] Place: with the camera over high ground, ghosts near the view-distance edge
      draw and can be picked as far out as over low ground
- [ ] Squad Hide on an APC carrying its crew group and a squad in the back (both
      selected): the APC hides and freezes with them, and unhides with them. With
      only the squad selected, the APC stays visible
- [ ] Helicopter fly height over the sea: one PageUp from a hover at 50 m orders
      55 m (the HUD reads 55), not 50 m plus the depth
- [ ] Map teleport (F) from over the sea to land, and from land to deep water: the
      camera keeps its height above the surface, and never lands under the water
- [ ] Loot with Upgrade Gear on: a man takes a better vest off a body and keeps the
      magazines, grenades and dressings his old vest held (what does not fit is
      in his uniform or backpack, or on the ground at his feet)
- [ ] Loot: Take Ownership of a squad mid-pickup: the queue stops; no item is taken
      off the body without reaching the looter

### Bug-sweep fixes (2026-12-02)

Each fix below was checked statically only (`hemtt check` passes); engine behaviour is unverified.

- [ ] Take Cover: a held man given an RTZ repair, mine or assemble errand walks in
      his normal stance and stops staring at the old watch point afterwards
- [ ] Repair a helicopter, a plane and the Zubr: the engineer is not released on
      the first tick, and the damage goes
- [ ] Zeus-delete the gunner mid-walk to assemble: the assistant rejoins
      formation with the LAMBS danger FSM active again
- [ ] Curator disconnects from an AI-enabled Zeus slot on a listen server: the
      host's tags and overlays do not flicker or show that curator's units
- [ ] Remote control a unit, release it, then join a client mid-mission: XEH init
      and class event handlers still run on the rebuilt unit there
- [ ] Aura on an officer, remote control and release him: "Remove aura" clears
      it, and an aura or area can be given again
- [ ] Shift+T a server-owned unit from a client curator: the chosen facing applies
- [ ] Zeus-move a digger off his cell mid-dig: the ground stops sinking and he is
      not sent back for the next cell
- [ ] A digger who cannot reach one cell carries on with the rest of his run
- [ ] Draw a trench right next to the engineers: the preview is not red
- [ ] Stance Up / Down on a curator's own (local) units steps one rung, not prone
- [ ] Clean Module Tree on: the eight flare modules are hidden
- [ ] A non-host curator orders Loot on his own squad: they loot
- [ ] Non-host curator's first Zeus open: RTZ placement costs show
- [ ] A surrendered enemy keeps a white-flag chevron, and whether `targets [true]`
      still lists him once the 10 s latch expires
- [ ] Controller disconnects mid remote control from an AI-enabled slot: the RC
      icon clears and the unit's spot chevron returns
- [ ] Two aircraft of one class with different pylons: each lists its own
      weapons in the Airstrike menu
- [ ] Airstrike with a twin-pylon or gunner-turret weapon is not cancelled
      during ingress
- [ ] Gunner moved to another machine mid-walk to assemble: no static is left
      unmanned, and no bags are lost
- [ ] Regressions from the two `isPlayer` changes: ordinary remote control still
      shows the RC icon to other curators, and a curator back from remote control
      still gets tags without changing the selection

### Roadmap clean-up fixes (2026-12-12)

Checked statically only (`hemtt check` passes); engine behaviour is unverified.

- [ ] Assemble and Disassemble still list the vanilla HMG, mortar and a UAV backpack
      after the bag maps moved to `preStart`, in a second mission of the same
      session too (the maps come from `uiNamespace`)
- [ ] A player (or a man a curator remote-controls) carrying a weapon bag in an AI
      squad is not ordered to assemble, nor used as the tripod carrier; a
      player-manned static is not offered Disassemble
- [ ] Transfer a squad to another machine while its assistant walks to pack: the
      weapon stays assembled and manned, one toast, and Disassemble is offered
      again from the new owner
- [ ] A curator respawns (or switches body) with the same selection: tags and
      overlays come back without reselecting
- [ ] Errand toasts (Aborted, Packed, a timeout, a dig refusal such as "on a road")
      still read correctly: they are now sent as stringtable keys and localized by
      ZEN on the curator's client
- [ ] Spotting callouts still read as before in side chat ("Enemy infantry and
      armor spotted northwest of Goisse" and the other seven phrasings), now worded
      on the curator's client from keys the server sends
- [ ] Loot's forced take (`loot/fnc_forceTake`) from a weapon holder holding a rifle
      with a scope and a magazine: the rifle leaves the holder (no duplicate)
- [ ] Unit Tags / Vehicle Tags off in the CBA settings at mission start, then on
      mid-mission: tags appear at once; "Draw Tags" is listed only while one of
      the two is on, and hides/shows them

### Draw Aim (`hud`, 2026-12-12)

Built and checked statically only. The direction is `weaponDirection`, read on the
curator's client every frame; the stream only names the weapon and its muzzle point.

- [ ] Infantry: the line leaves the eyes and follows the rifle as the man turns,
      raises and lowers it; a weapon swap (rifle to launcher) shows at once
- [ ] A tank, an IFV and an MRAP with a remote turret: the line leaves the main
      gun's muzzle and swings with the turret, not with the hull
- [ ] A vehicle whose gunner is dead or absent: the commander's or driver's
      weapon is followed, or no line when the hull has none
- [ ] A helicopter or jet with pilot guns (turret [-1]): a line along the nose
- [ ] An unarmed car or truck with only a driver: no line (its horn is not a gun)
- [ ] A line pointed at the ground stops at the ground with its dot there
- [ ] Units owned by another machine (a client curator's own, and the host's seen
      from a client): the line is as smooth as for local units; note whether
      `weaponDirection` lags or freezes off the owning machine
- [ ] A second turret (commander's MG) on a vehicle whose gunner is alive: the
      line follows the gunner's gun, not the commander's (`weaponDirection` takes
      a weapon name; check it does not answer the primary turret for every weapon)
- [ ] Toggle on and off from the RTZ Overlays menu: label and toast follow; the
      "Draw Aim" setting off hides the action and shuts a running overlay down
- [ ] `RTZ_perf` with 32 hulls selected and the overlay on: the frame cost stays
      in line with Draw Targets'
