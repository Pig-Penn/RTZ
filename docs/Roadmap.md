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

### Found in the 2026-12-02 sweep, not fixed (each needs an engine test first)

- **Dismount lock vs owner change** (`control/fnc_dismountApply`): `setUnloadInCombat`,
  `allowCrewInImmobile` and the GetIn/GetOut handlers are applied once, where the
  vehicle is local, and are not re-applied after a transfer.
- **Path speed cap after transfer** (`path/fnc_endFollow`): when the hull is no longer
  local, `limitSpeed SPEED_UNLIMITED` is skipped. Route it to the new owner if the cap
  travels with the hull.
- **`switchMove ""` effect locality**: ACE3 broadcasts it as local-effect. Affects
  `captive/fnc_surrenderApply`, `path/fnc_setPuppet`, `cover/fnc_rushEnd` and
  `repair/fnc_finishRepair`. Check from a second client.
- **Cover sprint from prone** (`cover/fnc_rushStart`): a man who starts prone now
  gets `RUSH_RISE_TIME` (1.5 s) extra before the first stuck check, and a stuck
  sprint is re-sent as the ordinary walk with the 2.5 m radius. Both unverified in
  game: confirm the extra time is enough to get up.
- **Loot from containers** (`loot/fnc_forceTake`): whether `add*CargoGlobal [_class, -1]`
  removes an item, or is a no-op that duplicates it.
- **Tag master settings** (`hud`): turning unit/vehicle tags on mid-mission after they
  started off does nothing until restart.
- **Smaller items:** Disassemble has no `isPlayer` filter and would pack a
  player-manned static (`assemble/fnc_collectDisassembleSets`, `fnc_findAssembleSets`).
  The selection poll's diff baseline omits `player` (`core/fnc_selectionPoll`). Dig's
  refusal reason is localised on the server, so the toast shows in the host's
  language. A cover hold is not carried over when ownership transfers. `assemble/fnc_buildBagMaps` scans CfgVehicles at every mission start; move it to
  preStart with a uiNamespace cache, as `mine` does.
- **Pack with the lead transferred** (`assemble/fnc_packWeapon`): the same missing
  `local` guard that `buildWeapon` now has.

### Discipline gaps (`discipline`, v1)

- A man who joins a Disciplined squad from **another machine** than the one owning
  the squad's men is only picked up if his own machine already swept that squad;
  re-toggle the squad.
- No **fleeing** suppression: `allowFleeing` has no getter, so the prior value could
  not be restored on release.
- A man an RTZ errand or path takes out of a **stance** stays Disciplined but
  holds no post afterwards (neither says when it ends); re-give the stance.
- Ending a stance (or Discipline) calls doFollow on the held men, which would
  pull a man out of a Take Cover hold given BEFORE the stance.
- A stance whose order reaches a remote owner after the curator already gave the
  squad new waypoints is not ended by that move (its waypoint mark is taken late).

## Planned work

- **Weapon-aim overlay ("Draw Aim").** A line from each selected unit's weapon
  along `weaponDirection (currentWeapon _unit)` from `eyePos`, so the curator sees
  where the unit is physically aimed now, next to the existing Draw Targets overlay
  (which shows AI intent). Built as a `core` stream plus renderer with the usual
  toggle, action modifier and `setDemand`. "Close enough" accuracy is fine.
- **Cover system:** `rtz_cover` (Take Cover) is built but not yet run in game; see
  the Take Cover checklist in Testing.md. Not done yet: Wargame's extras (an accuracy bonus in cover, leaning
  animations) if wanted. The In Cover tag icon is lost with the hold on an ownership
  transfer; when the old owner disconnected it stays until the man walks 3 m off.
- **Restore the default Zeus camera teleport**, if possible.
- **Zubr LCAC:** working front ramp.
- **Path planning:** rebuild and fix (see the known issues above).
- **Behaviour display:** improve.
- **Counter-battery:** improve.
- **`extras/`:** `casualty` may be revived one day. `unit_info` and `vehicle_info`
  are superseded by `hud` tags.
