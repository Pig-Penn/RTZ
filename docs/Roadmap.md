# Roadmap

Known issues first, then planned work. For in-game checks that are still owed,
see the checklist in [Testing.md](Testing.md). `Ramblings.md` is Maxim's own scratch list.

## Known issues

### Remote curators' AI observation: implemented, passing the in-engine test

Each curator's spawned AI is local to that curator's machine, so the server used to
observe only the host's AI. Now:

- Streams that declare a **holder** (`hud`'s four) are gathered on the machine where
  the holder is local (`core/fnc_streamOwner`) and reported back to the server's
  per-tick memo. Supply stays server-gathered.
- Spotting merges knowledge reports from every machine's local groups
  (`spotting/fnc_spottingOwner`) into `fnc_spotCheck`, and fire-blink shots from
  client-owned units are forwarded.

`tools/tests/run-ingame.ps1` covers it in a real multiplayer session (server, a
player client, a headless client). Still open from the "Distributed observation"
checklist: the Zeus selection UI path, ownership transfer mid-selection, a second
curator's own view, and `RTZ_perf` numbers.

### Path: no restoration after ownership transfer (unverified)

When a pathed unit changes owner, the old owner stops writing and removes its
handlers, but AI flags and speed limits set there are not restored on the new
owner. Whether that matters needs an engine test.
Files: `path/fnc_setPuppet`, `fnc_endFollow`, `fnc_followTick`.

### Path tuning never flown

`FLIGHT_ACCEL` / `FLIGHT_DECEL` / `FLIGHT_TURN_FULL`, steep-climb attitude,
`ARRIVAL_PUPPET` (2.5 m) vs `PROF_SCRIPTED_SPACING` (4 m), `REPLAN_TOLERANCE` on the
AI fallback, and door opening on modded buildings. Details in Testing.md.

### Repair/job lifecycle fixes untested in multiplayer

Token replication and machine-local animation state under ownership transfer
during an errand. Files: `repair/*`, `common/fnc_progressJob`, `common/fnc_approach`.

## Planned work

- **Regroup CBA settings** into about six thematic subcategories (Zeus Tools,
  Movement, Field Actions, Personnel, Logistics & Economy, Combat Systems) instead of
  one per component. Put the shared category strings in `main/stringtable.xml` and
  reference them as `ELSTRING(main,CategoryX)` so no component gains a dependency.
  `hud`/`core` already share an "Overlays" category this way. CBA groups by the
  *localized string*, so components must reference the identical key.
- **Weapon-aim overlay ("Draw Aim").** A line from each selected unit's weapon
  along `weaponDirection (currentWeapon _unit)` from `eyePos`, so the curator sees
  where the unit is physically aimed now, next to the existing Draw Targets overlay
  (which shows AI intent). Built as a `core` stream plus renderer with the usual
  toggle, action modifier and `setDemand`. "Close enough" accuracy is fine.
- **Cover system** inspired by Zeus Wargame's.
- **Restore the default Zeus camera teleport**, if possible.
- **Zubr LCAC:** working front ramp.
- **Path planning:** rebuild and fix (see the known issues above).
- **Behaviour display:** improve.
- **Counter-battery:** improve.
- **Lint hygiene:** `hemtt check --pedantic` reports 112 `L-S26` hints (braces
  around a cheap comparison in `&&`/`||`), shadowed `_category` in the
  `initKeybinds.inc.sqf` files, and one unnecessary `_this` in `mine/CfgContext.hpp`.
- **`extras/`:** `casualty` may be revived one day. `unit_info` and `vehicle_info`
  are superseded by `hud` tags.
