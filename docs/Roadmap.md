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
- **Loot from containers** (`loot/fnc_forceTake`): the BI wiki documents a negative
  count to `addItemCargo`, `addWeaponCargo` and `addBackpackCargo` (and their Global
  forms) as removing entries since Arma 3 v2.14, so items and backpacks are fine.
  Still open: a weapon in cargo WITH attachments (a dropped rifle in a weapon holder)
  is listed by `weaponCargo` under its class, and whether `addWeaponCargoGlobal
  [_class, -1]` removes that one or leaves it (a duplicate) needs an engine test.
- **Smaller items:** A cover hold is not carried over when ownership transfers.
  Errand toasts and spotting callouts are now worded on the curator's own client;
  only a callout's place name is still the host's text.

Fixed on 2026-12-12, statically checked only (see "Roadmap clean-up fixes" in
Testing.md): Assemble/Disassemble skip players; the selection poll re-subscribes
after a respawn; errand toasts and Dig refusals are localized on the curator's
client; the bag maps are built once per session in `preStart`; Pack stops on a
transferred weapon or gunner; tag master settings work mid-mission.

### Found in the 2026-12-12 sweep, not fixed (each needs an engine test first)

- **Engineer repair ignores hit points** (`repair/fnc_findVehicle`, `fnc_repairJob`):
  like the supply truck before its fix, it reads only `damage`, so a car with shot
  tyres (whose damage does not pass through) is never offered for repair. The job
  steps `setDamage`, and whether that resets the hit points as it goes decides the
  fix.
- **Rearm reading** (`supply/fnc_ammoRatio`): if a vehicle drops a spent magazine
  when it loads the next, `magazinesAllTurrets` no longer shows it and a tank that
  fired most of its magazines reads nearly full. ACE's rearm counts against the
  turret's config list instead.
- **Static weapons and fuel** (`supply/fnc_serviceDeficit`): if `fuel` reads 0 on a
  static, a fuel truck is offered every static in range and the job stalls as
  "supply empty".
- **Airstrike firing window** (`airstrike/fnc_release`): `ammo` takes no turret
  path, so a turret weapon (a Blackfish's gunner gun) or a second rocket pod may
  read 0 after one shot and close the window early.
- **Discipline release on a prisoner**: releasing Discipline on a squad re-enables
  TARGET and clears `lambs_danger_disableAI` on a man who has since surrendered and
  stayed with it. Nothing visible seen to follow (MOVE and ANIM stay off).
- **Officer area just after a curator is assigned**: an area planted in the ~10 s
  before `monitorAreas` notices the new module is wiped by its orphan "clear".
- **Reload offered with nothing to reload** (`control/fnc_needsReload`): any turret
  magazine below capacity counts, even with no spare, so a tank that popped smoke
  once may keep offering a Reload that does nothing.
- **Magazine names matched case-sensitively** (`in` against `compatibleMagazines`
  in `loot/fnc_lootPlan`, `fnc_weaponScore`, `control/fnc_needsReload`): a mod whose
  config casing differs would silently fail to match (Gotchas §3).
- **Delete on seated crew** (`delete/fnc_deleteApply`): `deleteVehicle` on crewmen
  still in their seats, where CBA and ZEN use `deleteVehicleCrew`.
- **Squad Hide does not skip players**, where every other Control action does.

### Found in the 2026-12-14 review, not fixed

Fixed in the same review (statically checked; see "Review fixes (2026-12-14)" in
Testing.md): the spotting group key, Discipline after a remote-control rebuild,
Reset and stances ending errands (`common/fnc_endErrand`), Place at commit, and
five small guards.

Fix before switching these components on (each is small):
- **Captive refund:** capture never clears `rtz_economy_paid`, so the captors can
  delete the prisoner for a refund on top of their capture share.
- **Loot duplication:** `loot/fnc_forceTake` adds the item without checking the
  target still holds it; men sharing a body can both get the same rifle or vest.
- **Surrender in flight:** `captive/fnc_surrenderApply` lacks `captureApply`'s
  one-hop `!local` re-route.
- **Airstrike rail:** the run ends at the aim point, not when firing finishes (ZEN's
  CAS ends on fire-complete); fast jets likely reach it too low to pull out.

Small, worth doing when nearby:
- `hud/fnc_targetHolder` tests `isNull` on the gunner, not `alive`;
  `hud/fnc_gatherTarget`'s fallback compares after `ASLToAGL`, so it fails on maps
  whose origin is land; morale and suppression go out unrounded.
- `core/fnc_selectionPoll` keeps dead hulls in the slice; the `registerStream`
  header shows the gatherer argument nested where it is flat;
  `ZEUS_ICON_SIZE` is 1 but its comment says 0.65.
- Path: the drive retry measures from `points[0]` (always ≥ 8 m from the start),
  the planning hold is released after the commit, the map pick compares altitude.
- Assemble: autonomous HMG/GMG route on `unitIsUAV` to disassemble and on
  `StaticWeapon` to assemble; the pack fallback has no `backpack == ""` guard.
- Stale grenade-detection comment (Discipline also disables TARGET); battery's
  hostility comment; `ELINKFUNC` on its own component in missile and mine.

Engine questions: does FiredMan fire on the host for client-owned AI (if so the
blink forwarding is redundant)? Does `gunner` return a seated corpse? Does
`calculatePath` return ASL? Does Discipline's sweep tug a remote-controlled man?
And `path/fnc_smoothTail` may collapse paths over open ground to a straight line.

### Discipline gaps (`discipline`, v1)

- A man who joins a Disciplined squad from **another machine** than the one owning
  the squad's men is only picked up if his own machine already swept that squad;
  re-toggle the squad.
- No **fleeing** suppression: `allowFleeing` has no getter, so the prior value could
  not be restored on release.
- A man an RTZ errand or path takes out of a **stance** now takes it up again when
  it ends (2026-12-12, unverified in game): back to his old post after an errand,
  re-posted where a path left him, or where a curator dragged him while he was
  away. A Take Cover hold that lets him go (dragged off his slot, mounted) stamps
  its errand ended, so he is held where he is — by any distance since 2026-12-14
  (it used to need a 15 m drag).
- Giving or switching a stance **ends** a man's errand (2026-12-14, unverified in
  game) instead of stopping him under it; a man in a Take Cover hold keeps it.
- Ending a stance (or Discipline) no longer calls doFollow on a man who still holds
  a Take Cover slot (2026-12-12, unverified in game); the cover hold lets him go on
  the squad's next move.
- A stance whose order reaches a remote owner after the curator already gave the
  squad new waypoints: fixed 2026-12-12, unverified in game. The curator's client
  publishes the waypoint mark with the stance (`QGVAR(stanceMark)`), and the owner
  keeps it when it differs from its own reading by more than 1 m per waypoint.

## Planned work

- **Draw Aim** (`hud`): built 2026-12-12 and not yet run in game; see the Draw Aim
  checklist in Testing.md.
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
