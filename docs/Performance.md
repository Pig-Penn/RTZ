# Performance baseline

First measured baseline, 2026-11-30. Nothing was optimised; this is the "before".

## Headlines

- **The curator's per-frame renderers are where RTZ's time goes:** **2.8–3.5 ms per
  frame** with Zeus open and 24 men + 4 vehicles selected, which was 115–165 ms of
  every second at the 42–48 fps measured.
- **Everything periodic is small:** the whole server side is **3.5–5.1 ms per
  second** (0.5 % at most), the owner-side gathering on client or headless client
  **2 ms per second at most**.
- **No store grew without a bound, and no timing grew consistently,** over runs of up
  to 15 minutes with units being deleted and replaced.

## Setup

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File tools/tests/run-ingame.ps1 -Load -Minutes 15
```

| | |
|---|---|
| PC | Ryzen 5 5500 (6c/12t), 32 GB, GTX 1070, Arma 3 2.22, `hemtt build`, CBA + ZEN + LAMBS |
| Processes | dedicated server, 1 player client (1024×768 window), 1 headless client, all on the one PC |
| AI | 356 units on VR: server 193, client 53, headless 110. 64 infantry + 6 vehicles in contact at 300 m; the rest of 3 sides more than 2 km from any enemy, standing or patrolling; 40 with simulation disabled; 14 vehicles |
| Churn | one group per owning machine deleted and respawned every minute |
| Curator | one, BLUFOR, in Zeus, camera fixed over the contact area; 24 men (8 per machine) + 4 vehicles selected; unit and vehicle tags, supply lines (1 truck, 3 targets), about 28 spot chevrons and 6 group icons all drawing (checked in a window capture) |
| Settings | defaults (so tags are text only: ammo bar, flag and threat icons are off) |

Three runs: 1 and 2 are 15 minutes, 3 is 10. Steady state is from 90 s after spawn to
the end. Raw output per run is in `.hemttout/ingame/<timestamp>/` (`summary.csv`,
`perf.csv`, `telemetry.csv`, `bench.csv`); that folder is not in git.

**ms/s** is milliseconds of main-thread time per second of play, the figure to rank
by. Three caveats on reading the tables:

- **Run-to-run spread is large:** up to ±30 % on most ids, 2× on `streamServer`.
  Smaller before/after differences are noise; compare several runs.
- `diag_tickTime` only resolved about 1 ms on this PC. Means over many samples are
  sound; single values are ±1 ms.
- **Client maxima are not attributable.** In runs 1 and 3 almost every client id,
  idle ones included, shows a 9–19 ms max: a whole-process stall lands in whatever is
  being timed. Maxima are left out below except where a pass is long by itself.

## Numbers

Columns are runs 1 / 2 / 3.

### Player client (curator)

| Id | ms/s | ms per call | calls/s | What it covers |
|---|---|---|---|---|
| `rtz_hud_unitTags` | 73 / 79 / 108 | 1.78 / 1.77 / 2.26 | per frame | 24 unit tags |
| `rtz_spotting_spots` | 27 / 29 / 36 | 0.67 / 0.65 / 0.76 | per frame | chevrons + group icons |
| `rtz_hud_vehicleTags` | 10 / 10 / 16 | 0.25 / 0.22 / 0.34 | per frame | 4 vehicle tags |
| `sup` | 4.8 / 4.7 / 4.6 | 0.12 / 0.11 / 0.10 | per frame | supply lines |
| `rtz_spotting_rcIndicator`, `rtz_missile_missiles3D`, `rtz_mine_mines3D` | 0.8 / 0.9 / 1.5 together | ≤0.015 each | per frame | registered but idle |
| `owner_unit` | 1.3 / 1.3 / 1.1 | 0.64 / 0.65 / 0.55 | 2 | gathering 8 own units for the unit stream |
| `selPoll` | 0.4 / 0.4 / 0.3 | 0.09 | 4 | selection poll (see limits) |
| `owner_veh` | 0.3 / 0.3 / 0.3 | 0.16 / 0.15 / 0.16 | 2 | 1 own vehicle |
| `spotOwner` | 0.3 / 0.3 / 0.2 | 0.9 / 1.1 / 0.9 | 0.3 | own AI's knowledge, 58 groups walked |

All renderers together: 2.84 / 2.77 / 3.49 ms per frame, of which unit tags are about
64 %, spots 22 % and vehicle tags 9 %.

The unit stream was re-sent about twice a second (every gather) throughout, and on
most gathers 5–8 of a machine's 8 own units had changed: in contact the change check
rarely suppresses anything. Which packet fields move was not checked (suppression and
the danger countdown are candidates), and the resulting tag rebuilds on the client are
inside the unit-tag figure, not separated.

### Server

| Id | ms/s | ms per call | calls/s | Notes |
|---|---|---|---|---|
| `streamServer` | 2.7 / 3.1 / 1.6 | 1.21 / 1.36 / 0.70 | 2.3 | whole stream tick, includes the three gathers below |
| ┗ `gather_unit` | 1.5 / 1.7 / 0.8 | 0.75 / 0.84 / 0.37 | 2.1 | 24 entries |
| ┗ `gather_veh` | 0.5 / 0.5 / 0.4 | 0.24 / 0.25 / 0.17 | 2.1 | 4 entries |
| ┗ `gather_sup` | 0.2 / 0.2 / 0.1 | 0.37 / 0.42 / 0.22 | 0.5 | 1 entry |
| `spotCheck` | 2.0 / 2.0 / 1.9 | **7.0 / 7.1 / 6.6** | 0.3 | whole detection pass, includes `collectSides`; max 16 / 9 / 22 ms |
| ┗ `collectSides` | 0.9 / 0.9 / 0.7 | 3.2 / 3.3 / 2.4 | 0.3 | 356 units, 14 vehicles |
| `rcScan` | under 0.02 | 0.1–0.6 | 0.03 | |

### Headless client

`owner_unit` 1.4 / 1.1 / 0.9 ms/s, `owner_veh` 0.3, `spotOwner` 0.3 / 0.2 / 0.1.

### A listen-server host

Not measured directly. Adding server and curator client gives roughly **120–170
ms/s**, of which the renderers are about 95 %.

### Frame rate (`diag_fps`, mean over steady state; lowest `diag_fpsMin` in brackets)

| | run 1 | run 2 | run 3 |
|---|---|---|---|
| Client | 42 (14) | 44 (28) | 48 (24) |
| Server (capped at 50) | 32 (15) | 47 (33) | 28 (15) |
| Headless client | 30 (13) | 47 (35) | 27 (15) |

The runs differ far more than RTZ's measured time can explain, and the cause is
unknown. Treat fps as context, not as a result. There is no RTZ-off control run, so
no "fps cost of RTZ" is claimed.

## What the renderer cost is made of

A micro-benchmark at the end of a run calls the real functions in a tight loop on the
client (`rtz_load_bench.sqf`). A hot loop is a best case: use it for proportions and
scaling, and the tables above for absolute cost (in-frame, spots ran about 1.5×,
vehicle tags 1.5–2× and supply lines 3–4× their loop figures).

| Call | µs (range over three benchmark runs) |
|---|---|
| Unit-tag renderer, live selection of 6 / 12 / 24 | 180–390 / 560–770 / 1270–1730 |
| Vehicle-tag renderer, 4 vehicles | 140–150 |
| Spot renderer (without its 0.2 s cull pass) | 440–500 |
| Supply-line renderer | 28–32 |
| `drawTagLine`, 1 segment / 3 segments | 6.0–6.3 / 13.3–13.7 |
| `drawTagBar` (off at default settings) | 14–16 |
| `tagAnchor` / `objectFromNetId` / `worldToScreen` | 2.3–2.5 / 0.9–1.0 / 0.9 |
| One `drawIcon3D` with text | 2.3–2.5 |
| `gatherUnitInfo`, one local unit | 12–14 |
| Empty `call` (the loop's own overhead) | 0.5 |

The live-selection figures swing because tag text follows what the AI is doing at
that instant. So scaling was measured separately, in a short fourth run, with **one unit's tag
drawn n times**: identical content, every copy on the same spot (three rounds, spread about ±8 %).

| Tags | 6 | 12 | 24 | 48 |
|---|---|---|---|---|
| µs per frame | 374 | 884 | 2530 | 7880 |
| µs per tag | 62 | 74 | 105 | 164 |

This fits **48 µs per tag plus 2.4 µs × n²**. The only n² code is the overlap pass in
`fnc_drawUnitTags`, and every tag on one spot is its worst case: there it is 1.4 ms of
2.5 ms at 24, but 0.16 ms of 0.54 ms for a squad of 8. The test's real selection
stacks heavily but not completely; the pass's share there was not isolated. On these
figures unit tags overtake the spot renderer only above about 10 selected.

## Growth over time

First third of steady state against the last third (mean ms per call):

| Id | run 2 | run 3 |
|---|---|---|
| `rtz_hud_unitTags` | 1.80 → 1.81 | 2.20 → 2.42 |
| `rtz_spotting_spots` | 0.65 → 0.64 | 0.79 → 0.70 |
| `streamServer` | 1.40 → 1.32 | 0.68 → 0.60 |
| `spotCheck` | 7.16 → 7.17 | 6.98 → 5.41 |
| `collectSides` | 3.32 → 3.32 | 2.45 → 1.85 |
| `owner_unit` (client) | 0.64 → 0.65 | 0.61 → 0.33 |

Nothing grew in all runs; the rise in unit tags in run 3 is within the spread.
Per-frame handler counts stayed constant; CBA's wait queue and the script count did
not trend.

Three server stores grow as churn brings new netIds. Each is pruned of expired
entries only once it passes a cap, so this is expected and bounded:

| Store | mean entries, first → last third | cap before pruning |
|---|---|---|
| `rtz_spotting_chevronLatch` (all sides) | 55 → 100 (run 3) | 1024 per side |
| `rtz_spotting_blinkThrottle` | 34 → 83 (run 2), 29 → 62 (run 3) | 512 |
| `rtz_spotting_spotGroupLastSeen` (all sides) | 9 → 14 (run 3) | 512 per side |

`remoteCache`, `ownerSent`, `markerTexCache`, `markerSuffixCache`, `wedgeByUnit`, the
tag caches and the client's spot stores stayed flat. Runs this short rule out fast
leaks only, and never reached a cap, so pruning itself was not exercised.

## Optimisation candidates

Ranked by measured cost **and how often a curator pays it**. The largest *measured*
cost is unit tags (about 64 % of renderer time at 24 selected). The spot renderer is
listed first only because 24-man selections are rare; the crossover at about 10
selected comes from the hot-loop fit, not from an in-frame run. The fixes named are
ideas to test, not measured gains.

1. **Spot renderer** (`rtz_spotting_fnc_drawSpots`). *Round 1: per-icon work trimmed, no
   in-frame change. The broad phase measured at about 6 % of the cost, so it was left alone (see Spot broad phase).* Evidence: 0.65–0.76 ms every
   frame with Zeus open **whatever is selected**, the largest RTZ cost at squad-sized
   selections; 13–15 µs per icon against 2.4 µs for a bare `drawIcon3D`. It scales
   with what is spotted, and about 28 chevrons is a small contact. Ideas: compute
   distance-derived alpha, width and colour in the 0.2 s cull pass; profile the
   per-icon position reads.
2. **Per-tag work in the unit-tag renderer** (`rtz_hud_fnc_drawUnitTags`). *Round 1:
   done together with 3, 29–44 % less in-frame.* Evidence:
   1.8–2.3 ms per frame at 24 selected, the largest id; the linear term of the fit is
   about 48 µs per tag, of which the engine reads and the `drawTagLine` call account
   for roughly 11–19 µs. The rest is SQF repeated every frame: building and unpacking
   records, a second pass, a sort, colour arrays. Ideas: keep per-tag layout between
   frames, build colours when the entry or alpha changes, merge the passes.
   `drawTagLine` is shared, so vehicle tags (10–16 ms/s at 4 vehicles) gain too.
3. **Unit-tag overlap pass** (same file). Evidence: the n² term above, up to 1.4 ms
   per frame at 24 stacked tags, near zero for a squad. Ideas: recompute offsets a few
   times a second and reuse them; narrow what each tag is compared against. Rank it
   first if large, bunched selections turn out to be common.
4. **Spread the detection pass** (`spotCheck` with `collectSides`). *Done: worst frame
   about 2.4 ms, down from about 7 (see Detection pass spread over frames).* Evidence: little
   total time (2 ms/s) but **about 7 ms in one frame** every 3 s or so on the server,
   which on a listen server is the host's frame. Measured with one curator side;
   opposing curators add per-side work. Ideas: run `collectSides` and each side's loop
   on separate frames.

**Not worth touching on this evidence:** the stream engine and gathers (server and
owner), `selPoll`, `spotOwner`, `rcScan`, supply lines and the idle renderers, each
under 5 ms/s.

## Round 1 results (2026-11-30)

Changes: unit tags re-run the overlap sweep at 10 Hz instead of every frame, use
colour arrays pre-built on the tag entry, and inline the head anchor; chevrons cache
size and faded colour per whole metre of camera distance; per-frame short-circuit
braces dropped in both renderers. One 10-minute load run, machine at baseline speed
(reference timings within 5 %):

| Id (ms per frame) | baseline runs 1 / 2 / 3 | after |
|---|---|---|
| `rtz_hud_unitTags` | 1.78 / 1.77 / 2.26 | **1.26** |
| `rtz_spotting_spots` | 0.67 / 0.65 / 0.76 | 0.66 |
| `rtz_hud_vehicleTags` | 0.25 / 0.22 / 0.34 | 0.26 |

Unit tags fell 29–44 %. Spots did not move in-frame, though the hot loop is about
12 % faster (406 µs against 443–495). The micro-benchmark says why: a chevron now
costs about 9 µs, of which the head-position read is 2.2 µs (`eyePos` would save 1 µs
but loses the render-interpolated pose, so it was not taken). In-frame spots run about
1.6x the hot loop, and the loop skips the 0.2 s broad phase that walks every spotted
enemy, so **that broad phase is the next thing to measure** (`spotsWithCull` in the
benchmark now times it). The same-tag scaling test was invalid in this round (it
picked a unit beyond tag range); it now picks one within range.

### Spot broad phase (2026-11-30)

A 5-minute load run timed it (`spotsWithCull` minus `spots`), with 28 chevrons and
6 group icons spotted: **about 325 µs per broad phase**. That figure includes the narrow phase rebuilding
every chevron's size and colour cache, which a broad phase throws away. At the run's
33 fps the broad phase falls on about one frame in seven, which is **about 50 µs per frame on
average, roughly 6 % of the 0.76 ms in-frame spot cost**. Spreading it across frames
would smooth that single frame but not lower the average, so it was not done.

The rest of the gap between in-frame (0.66–0.76 ms) and the hot loop (0.42 ms) is
not SQF the benchmark can see. The likely cause is `drawIcon3D` doing real render work inside
a Draw3D frame, which it may skip when called from the loop. So the spot renderer is
near its floor at this contact size, unless it draws fewer icons. The same run had
unit tags at 1.52 ms (1.26 in Round 1): run-to-run noise on this machine is that large.

### Detection pass spread over frames (2026-11-30)

The server's detection tick now runs as a chain of frames instead of one:
- `spotStart`: the remote-knowledge merge and `collectSides`.
- `spotSide`: one frame per manned-curator side.
- `spotFinish`: retraction, blink lists and pruning.

Results from one 10-minute load run with one curator side (mean ms per tick):

| Id | before (one frame) | after |
|---|---|---|
| `spotCheck`, whole tick | 7.0 / 7.1 / 6.6 / 8.7 | 6.8, now summed over 3 frames |
| largest single frame | the whole tick | **3.6** (`spotStart`, of which `collectSides` 3.1) |
| `spotSide` | | 2.9 |
| `spotFinish` | | 0.3 |

The host's worst detection frame roughly halves. Total work is unchanged. With two or three
opposing curator sides, the old single frame grew with each side; now each side gets
its own frame. That two-side path has not run in-engine yet (see the checklist in
Testing.md).

**Classification sliced too.** The `allUnits`/vehicles walk now runs as
`spotClassify` frames of 128 entities, three for this mission. A second 10-minute run
(mean ms per frame):

| Frame | before | after |
|---|---|---|
| `spotStart` | 3.6 (with `collectSides`) | 0.7 |
| `spotClassify`, each | | 1.3 |
| `spotSide` | 2.9 | 3.4 |
| `spotFinish` | 0.3 | 0.3 |

The classification is no longer the peak. The worst frame is now the per-side pass at
about 3 ms. This run was slower overall (whole tick 8.4 ms against 6.8, `collectSides` 4.0
against 3.1), so compare frames within a run. Inside `spotSide`, the knowledge
inversion took 1–2 ms. Splitting it from the group loop would be the next cut.

**Each side split in two.** `spotSide` now does the knowledge inversion and contact
gate, and `spotScore` scores the groups and emits on the frame after. A third 10-minute run
(mean ms per frame, max in brackets):

| Frame | mean (max) |
|---|---|
| `spotStart` | 0.6 (2.0) |
| `spotClassify`, each of 3 | 1.3 (3.1) |
| `spotSide` | 1.2 (3.0) |
| `spotScore` | **2.4** (4.0) |
| `spotFinish` | 0.3 (3.0) |
| whole tick, summed | 8.4 (14) |

The worst detection frame is now group scoring and emitting, at about 2.4 ms. The
original single frame was about 7–9 ms. Total work is unchanged.
`diag_tickTime` resolves about 1 ms, so the maxima are coarse. Further splits
would cut scoring by group, at the cost of a tick spanning more frames. That isn't worth it at
this size.

## Limits of this baseline

- Dedicated server + client + headless client, not a listen server; three processes
  share one PC.
- One manned curator side, so spotting is measured at `sides=1`. A second curator
  needs a second Steam account.
- Zeus cannot be made to select objects by script: the mission writes the selection
  where the poll would. `selPoll` therefore ran on an empty selection.
- A 24-man selection is the cap and, per the deployment profile, rare.
- Camera fixed and not moving; map closed; mouse not hovering tags or icons.
- Not exercised: destination and target overlays, selection dialog, map icons, path
  planning, missile and mine warnings, officer areas and auras, remote control,
  resupply jobs (only the supply-line record).
- Not timed at all: event handlers (`FiredMan` fire-blink and grenade detection,
  stream and spot receivers), the officer, economy and mine loops, map `Draw` handlers.
- AI is invulnerable and the contact lines hold position.

## What was added to measure this

The existing `RTZ_perf` gate covered the renderers, `spotCheck`, `collectSides` and
`rcScan`. This baseline added gated samples, with no behaviour change, to the stream
server tick (`streamServer`, `gather_<stream>`), the stream owner (`owner_<stream>`),
the spotting owner pass (`spotOwner`) and the selection poll (`selPoll`).
