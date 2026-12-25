# Architecture

RTZ is a set of CBA components under `addons/`, each its own PBO. The design
rationale for individual features lives in the header comments of their
`fnc_*.sqf` files; this page covers only what spans components.

## Layers

| Layer | Component | Role |
|---|---|---|
| Framework | `main` | Prefix, version, `script_macros.hpp` (mod-wide macros), `script_curator.hpp` (Zeus/ZEN host constants: IDCs, `SELECTED_*`, `CHECK_CURATOR_INPUT`, `ACTION_INDEX_*`). No runtime code. |
| Engines | `core` | The single `Draw3D` frame loop with its renderer registry, and the stream engine (selection poll → server gather → diffed push → client receiver). Public contract: `addons/core/script_macros_core.hpp`. |
| Shared infra | `common` | Selection normalizers (`selectedEntities`, `collectUnits`/`Squads`/`Vehicles`/`Specialists`), the errand/job engine (`approach`, `progressJob`, `errandToken`, `clearErrand`), curator helpers (`curatorsOf`, `grantCurators`), presentation helpers, ZEN context-menu root and clean-up. |
| Features | everything else | Depend on `main`, usually `common`, and on `core` only if they draw or stream. |

## Components

| Component | What it does |
|---|---|
| `airstrike` | Scripted attack run by one plane against a curator-drawn point and bearing. Off by default. |
| `assemble` | AI assemble/disassemble static weapons and UAVs from backpacks. |
| `attack` | Order groups to find and destroy a target via a DESTROY waypoint. |
| `battery` | Outgoing: map/3D target pick → ZEN fire-mission dialog. Incoming: counter-battery zones on opposing curators' maps (fuzzed server-side; off by default). |
| `captive` | Surrender/stand-down toggle and proximity capture (prisoner joins captor, curators paid). |
| `control` | Squad control: LAMBS reset, reload, hide/freeze, ownership transfer, dismount lock, and the remote-control rebuild (works around engine bug T179189). |
| `cover` | Take Cover: cursor-driven cover slots behind nearby objects and terrain; infantry walk there and hold until the squad gets new waypoints. |
| `delete` | Point-free deletion of units, vehicles, bodies and wrecks. |
| `dig` | Curator-drawn trenches dug into the heightmap (`setTerrainHeight`) by engineers. Off by default. |
| `economy` | Zeus point costs, per-curator coefficients, and the income clock. |
| `flag` | Fly each selected vehicle's own faction flag. |
| `hud` | Selection info dialog, unit/vehicle head tags, destination/target/aim overlays. |
| `loot` | AI sweep bodies, holders, crates and vehicles to improve their loadout. |
| `mine` | Mine placement and mine overlay. |
| `missile` | "Incoming Threats": markers for guided missiles and curator-ordered grenades, shown to the owning curators. |
| `discipline` | Discipline: per-squad RTS-style obedience — switches off AI initiative (auto-combat, cover, suppression, danger FSM, target chasing, LAMBS brains) so squads go where ordered and fight from where they stand. Hold Ground and Defensive stances hold a squad on its post until the next Zeus move. |
| `officer` | Officer auras / area buffs with cooldowns. |
| `orders` | One-shot keybind orders: camera-to-cursor, stance, fly height, combat mode, inventory. |
| `path` | Modal path-drawing session; puppet / drive-on-path / flight executors. Off by default. See [design/path-planning.md](design/path-planning.md). |
| `place` | Modal placement session for repositioning the selection (Shift+T). |
| `repair` | AI repair vehicles. |
| `restrict` | Lock servicing attribute edits outside the curator's editing areas. |
| `skill` | Per-class skill table applied on spawn. |
| `slide` | Straight-line forward/reverse drive for land vehicles via `setVelocity`. |
| `smoke` | Fire smoke/flare/chaff countermeasures on selected vehicles. |
| `spotting` | AI detection pass, contact callouts, spot chevrons on 3D view and map. |
| `supply` | Supply vehicles repair/refuel/rearm nearby friendlies via engine actions; supply-lines stream. |
| `zubr` | CSAT Zubr LCAC vehicle, ported from CUP Vehicles (assets, configs, three CUP helper scripts via `CfgFunctions`). See its README. |

`extras/` holds unbuilt, unchecked components; HEMTT scans `addons/` only.

## Dependency rules

- The graph is **acyclic**, and every hard edge is declared: each `EFUNC`/`EGVAR`
  call and each `zen_*_fnc_` / `lambs_*_fnc_` call appears in the caller's
  `requiredAddons`, and nothing unused does.
- A stringtable key borrowed from another component is a bug, not a dependency.
- **Soft edges are not declared.** Reading another component's variable with a
  default (e.g. `spotting` reading `RTZ_officerZoneMap`) keeps that component
  optional. Comment the read site instead.
- A new feature gets its own component. `common` is only for code with real
  external callers, since every component loads it.

## Component skeleton

Use the `new-addon` skill to scaffold. Each component has:

- `config.cpp`: `CfgPatches` plus includes for `CfgEventHandlers.hpp`, `CfgContext.hpp`, settings.
- `script_component.hpp`: `COMPONENT`, includes `script_mod.hpp` + `script_macros.hpp`,
  plus `\x\rtz\addons\core\script_macros_core.hpp` if it draws or streams. Constants
  live with the component that uses them.
- `XEH_PREP.hpp`, `XEH_preStart.sqf`, `XEH_preInit.sqf`, `XEH_postInit.sqf`.
- `functions/fnc_*.sqf`: one function per file, ACE-style header.
- `initSettings.inc.sqf` (CBA settings), `initKeybinds.inc.sqf` (CBA keybinds). Settings
  go in one of the shared subcategories in `main/stringtable.xml` (Zeus Tools, Movement,
  Field Actions, Personnel, Logistics & Economy, Combat Systems; `hud`/`core` use
  Overlays and the tag groups), not one per component. CBA groups by the localized
  string, so always reference the shared key, and title settings so they read
  unambiguously next to other components'.
- `stringtable.xml`: all user-facing text. Omit if there is none.

## `core` contracts

**Drawing.** Never add a `Draw3D` mission event handler. Register a renderer:

```sqf
[QGVAR(myThing), LINKFUNC(drawMyThing), RENDER_WORLD, 50] call EFUNC(core,registerRenderer);
```

`RENDER_WORLD` renderers get the shared frame context (`CTX_*`: camera position
and basis, mouse, clock, view distance) and are skipped while the map covers the
view. `RENDER_UI` renderers drive curator-display controls and are also called on
Zeus-closed frames so they can tear down. Unregister when switched off: with no
renderers the loop does no camera work.

**Streaming.** Never build a second selection poll or server gather loop. Declare
a stream, both halves in one call:

```sqf
[
    STREAM_MINE, LINKFUNC(gatherMine), SRC_HULLS, QEGVAR(core,pollInterval), 2,
    ELINKFUNC(core,receiveOverlay),
    [   // toggle (omit for an always-on feed)
        LINKFUNC(drawMine), QGVAR(enableMineDisplay),
        [LLSTRING(MsgMinesHidden), LLSTRING(MsgMinesShown)],
        [LLSTRING(ActionDrawMines), LLSTRING(ActionHideMines)],
        COLOR_MINE
    ]
] call EFUNC(core,registerStream);
```

- Consumers of a selection slice declare demand from the same place they
  register the renderer: `[QGVAR(myDisplay), [SRC_UNITS]] call EFUNC(core,setDemand)`;
  pass `[]` to withdraw. No demand means no packets; stale demand means wasted packets.
- Payload rules live only in `EFUNC(core,buildReport)`. To force a re-subscribe,
  call `[] call EFUNC(core,reportNow)`. Never write `EGVAR(core,reported)` yourself.
- Gatherers report **absolute** timestamps, never ages, so the send diff stays quiet,
  and always in `CBA_missionTime`: snapshots are stamped with it, and an entry may be
  gathered on another machine, whose `time` differs.
- **Locality.** AI brain state answers only where the unit is local, and RTZ AI is
  local to the curator who spawned it. A stream that reads AI state passes a
  **holder** as its 8th argument: a function of the slice entry returning the unit
  whose locality matters. The server then gathers each entry where its holder is
  local: on the server itself, or on the owning machine via `fnc_streamOwner`, which
  reports changed entries back into the same memo. Omit it for global-state gathers.
  `spotting` does the same for knowledge with `fnc_spottingOwner`.
- **`core` never names a specific display or stream.** If you need to, the
  contract is missing something.

## ZEN integration

Context actions are declared per component in `CfgContext.hpp`; the shared RTZ
root is `common/CfgZenContext.hpp`. Show/Hide toggles keep their label in sync
through a `modifierFunction`, using the `ACTION_INDEX_*` macros. Entry points
expand ZEN selections through the `common` collectors.
