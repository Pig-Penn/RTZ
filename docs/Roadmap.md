# Roadmap

Known issues first, then planned work. For in-game checks that are still owed,
see the checklist in [Testing.md](Testing.md). `Ramblings.md` is Maxim's own scratch list.

## Known issues

### Remote curators' AI is invisible to the gather/spotting pipeline (high)

On a listen server, only AI owned by the **host** is fully observed. Every other
curator's spawned AI is local to that curator's machine, but:

- `core/fnc_streamServer` runs every gatherer on the server only.
- `hud/fnc_gatherDestination` and `fnc_gatherTarget` return `[]` for non-local units,
  and `hud/fnc_gatherUnitInfo` falls back to defaults, so destination/target overlays
  and AI-state tag fields are empty for remote curators' units.
- `spotting/fnc_collectSides` admits only server-local spotter representatives, and
  the fire-blink `FiredMan` detector is installed on the server only.

Fix shape: owner-side gathering/knowledge reports, batched per owning machine and
merged on the server, with replies tied to the subscription generation and bounded
pending requests. Removing the `local` filters alone does not work (`knowsAbout` and
AI state only answer where the unit is local; see Gotchas §4). Measure with
`RTZ_perf` before and after, and test with a host plus a second curator (transfer
while selected, reselect during a pending reply, disconnect/reconnect).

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
