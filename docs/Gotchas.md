# SQF & Arma 3 Gotchas

Traps that bite repeatedly in RTZ: the rule, a minimal example where it helps, and the incident that taught it.

> When a command misbehaves, open its Biki page and read the **Multiplayer** box (`Arguments`/`Effect`: Local/Global) and **Problems/Notes** before assuming your logic is wrong. Most "random" Arma bugs are locality or scheduler bugs.

---

## 1. Scheduler & execution environment

### `sleep` / `waitUntil` are illegal in the unscheduled environment

The engine ignores the suspension and throws `Suspending not allowed in this context`; the next line runs immediately, so the delay silently vanishes. Use the CBA equivalents:

```sqf
[{ params ["_unit"]; _unit setDamage 0 }, [_unit], 3] call CBA_fnc_waitAndExecute;   // sleep
[{ _cond }, { _code }, _args] call CBA_fnc_waitUntilAndExecute;                      // waitUntil
```

Everything here is unscheduled: XEH, all event handlers, every PFH body, anything `call`ed from them, and `remoteExecCall`. Only `spawn` / `execVM` / `remoteExec` are scheduled. `canSuspend` tests the current scope.

### Scheduled code gets ~3 ms per frame and can be starved

A `spawn`ed loop can resume many frames late under load. This is why RTZ uses `CBA_fnc_addPerFrameHandler` rather than `spawn` + `sleep` ([fnc_remoteControlIndicator.sqf:20-21](../addons/spotting/functions/fnc_remoteControlIndicator.sqf#L20-L21)).

### State goes stale across a suspension

Any wait (`sleep`, `waitUntil`, `CBA_fnc_waitAndExecute`) lets the unit die, the vehicle be deleted or the player disconnect. Re-validate **after** the wait:

```sqf
[{ params ["_unit", "_vehicle"]; if (!alive _unit || {isNull _vehicle}) exitWith {}; ... }, [_unit, _vehicle], 5] call CBA_fnc_waitAndExecute;
```

### A `waitUntilAndExecute` without a timeout polls forever

It re-evaluates its condition **every frame** with no upper bound, and re-armed watches stack. Pass a timeout and timeout branch:

```sqf
[{ _cond }, { _onTrue }, _args, 600, { _onTimeout }] call CBA_fnc_waitUntilAndExecute;
```

Shipped in `fnc_addWaypoint`: one per-frame watch per attack order, forever, one more per re-task. It was deleted outright, since a DESTROY waypoint on infantry retires itself (§5, "A DESTROY waypoint binds to a vehicle but never to a man") — **completed**, not deleted.

### `while` loops in unscheduled code silently stop at 10,000 iterations

The engine quits the loop without error. "Processes only part of the list" on a busy server is usually this.

---

## 2. Scopes & control flow

### `exitWith` inside `forEach` is `continue`, not `break`

`exitWith` exits only the current scope, which in a `forEach` body is one iteration. Use **`break`** (Arma 3 v2.02+; works in `for`/`while`/`forEach`) and put the test at the **TOP** of the body, or the iteration's work is paid first:

```sqf
{ if (_x == _needle) then { _found = true; break } } forEach _units;   // GOOD
{ if (_x == _needle) exitWith { _found = true } } forEach _units;      // BAD - skips to next element
```

Shipped five times. Three were inert "stop at the first hit" parameters: `_firstOnly` in [fnc_collectDeletables.sqf](../addons/delete/functions/fnc_collectDeletables.sqf), `_limit` in `supply/fnc_findTargets.sqf` (since removed), `_firstOnly` in [fnc_findCountermeasureWeapons.sqf](../addons/smoke/functions/fnc_findCountermeasureWeapons.sqf). Two returned the **wrong answer**: they walked `lineIntersectsSurfaces` hits (sorted from the begin position) for the first flat surface, but the loop ran on, so the **last** one won.

- [fnc_surfaceStack.sqf](../addons/common/functions/fnc_surfaceStack.sqf): teleported units landed on a building's ground floor / under a bridge. Now collects every hit, with no short-circuit left to get wrong.
- [fnc_cursorSurface.sqf](../addons/common/functions/fnc_cursorSurface.sqf): the placement ghost snapped through the roof to the ground.

An `exitWith` that **assigns** is a silent last-wins reducer. Grep `exitWith` inside `forEach` before trusting any "take the first match" loop.

`scopeName` / `breakOut` is still needed to unwind several scopes, but **the value must ride along**: a bare `breakOut "scan"` returns `nil` (shipped in `fnc_collectLootables`: the Loot condition broke exactly when there was loot). Name the scope on a *parent*, not inside the `forEach` body. `findIf` short-circuits natively and is unaffected ([fnc_canLoot.sqf](../addons/loot/functions/fnc_canLoot.sqf)).

### `exitWith` inside `apply` yields **no value** — the element comes back `nil`

A block left via `exitWith` contributes nothing, so the slot is `nil` with no error. The same holds for any command that takes a block's *value*, including the default block of `getOrDefaultCall`: `rtz_core`'s stream memo dropped every server-local entry this way, silently, until the in-engine test caught it.

```sqf
_classes apply { if (_hide) exitWith {[false, 0]}; [true, _x call FUNC(getCost)] };            // BAD
_classes apply { if (_hide) then {[false, 0]} else {[true, _x call FUNC(getCost)]} };          // GOOD
```

Shipped in [fnc_registerCosts.sqf](../addons/economy/functions/fnc_registerCosts.sqf): hidden modules kept appearing, and a function-scope `if (!GVAR(enable)) exitWith` moved inside the `apply` broke "economy disabled ⇒ everything free" for every class. Generally: in blocks whose **return value** matters (`apply`, `select`, `count`, `findIf`, sort comparators) use `if/then/else`; reserve `exitWith` for side-effect blocks.

### `params` with the same name twice silently discards the first argument

```sqf
params ["_path", "_path"];   // BAD - the second binding wins
```

Shipped in `fnc_splicePath`, whose caller also shadowed the engine's answer (`params ["_agent", "_path"]` then `private _path = ...`) and passed `[_path, _path]`; `rtz_path`'s route-around-obstacles had never once worked. Give the engine's answer and your own state different names, and treat a `private` shadowing a param right after `params` as a smell.

### `&&` and `||` only short-circuit with a code block on the right

```sqf
if (count _arr > 0 && (_arr select 0) isEqualTo _x) then {...};    // BAD: both sides evaluated
if (count _arr > 0 && {(_arr select 0) isEqualTo _x}) then {...};  // GOOD: lazy
```

Hence `_a && {_b} && {_c}` throughout ([fnc_collectLootables.sqf:50-58](../addons/loot/functions/fnc_collectLootables.sqf#L50-L58)).

### A `nil` condition aborts the whole script

`if (nil) then {...}` is a type error that kills the rest of the running script. In `XEH_postInit` the rest of your init silently never runs (the settings race in §4).

### `continue` does not escape a `switch do` case

A `switch` case is its own block, so `continue` inside it does not reliably reach the enclosing loop. Hoist the test above the `switch`:

```sqf
{
    if (_source == SRC_HULLS && {!(_stream in _streams)}) then { continue };
    private _list = switch (_source) do { ... };
} forEach _streams;
```

### Nested `forEach` does **not** clobber `_x` — but alias anyway for readability

`_x` / `_forEachIndex` live in the *called* scope, so nesting is safe (also for `count`, `apply`, `select`, `findIf`, `configClasses`). Alias (`private _group = _x;`) only so readers need not hold the rule in their head. Variables you set yourself follow ordinary `private` rules. (An older version of this entry claimed the opposite; that was wrong.)

---

## 3. Variables & types

### `call` shares the caller's variable scope; `spawn` inherits nothing

Without `private`, `_i = 0` inside `call`ed code stomps the caller's `_i`. `spawn`ed and `remoteExec`'d code gets a fresh scope: pass locals through `_this`.

### Arrays and hashmaps are assigned by reference

`private _b = _a;` aliases; `private _b = +_a;` copies. Copy with `+` at a getter boundary if the caller might mutate.

### `getOrDefaultCall` passes `[key, hashMap]` as `_this`, not the key

Close over the outer variable holding the key (`supply/fnc_needsAmmo.sqf` (since removed)), or `params ["_key"]` at the top of the block:

```sqf
_cap = GVAR(magCapCache) getOrDefaultCall [_mag, { getNumber (configFile >> "CfgMagazines" >> _mag >> "count") }, true];   // GOOD
// BAD: ... >> _this >> ...
```

Shipped twice, only one errored: [fnc_gatherUnitInfo.sqf](../addons/hud/functions/fnc_gatherUnitInfo.sqf) threw *Type Array, expected String*; [fnc_unitMarker.sqf](../addons/spotting/functions/fnc_unitMarker.sqf) used `format` (accepts any type), built a broken texture path and **cached it**. A default block feeding `_this` into anything stringly-typed fails silently and poisons the cache. ([fnc_getCost.sqf:37](../addons/economy/functions/fnc_getCost.sqf#L37)'s `{_this call FUNC(categorize)}` works by accident: `categorize` opens with `params ["_class"]`.)

### An Object is not a valid HashMap key — use its `netId`

Valid keys: Number, Bool, Array, String, Namespace, NaN, Code, Side, Config entry. An Object throws on every `set`/`get`/`getOrDefault*`, per **call**, so a per-tick memo logs thousands of lines and never caches. Key on `netId _unit` ([fnc_spotCheck.sqf](../addons/spotting/functions/fnc_spotCheck.sqf), [fnc_streamServer.sqf](../addons/core/functions/fnc_streamServer.sqf)). Arrays are valid keys only if everything inside is hashable (`[_unit, "x"]` throws).

### A packed NUMBER key silently collides — SQF numbers are 32-bit floats

Integers are exact only to 2^24 (16,777,216); above that, distinct keys round together with no error.

```sqf
private _key = _xCell * 100000 + _yCell;   // WRONG - ~6e8 on a 30 km map, floats 64 apart, y term gone
private _key = [_xCell, _yCell];           // RIGHT - exact at any size
```

`rtz_missile`'s grenade coalescing shipped packed: the "5 m" cell was 8 m to 320 m of y resolution across Altis, causing a **dropped warning** ([fnc_reportGrenade.sqf](../addons/missile/functions/fnc_reportGrenade.sqf)). Array keys are deep-copied on insertion; do not mutate them after reading back via `keys`/`forEach`. The allocation is only a concern on per-tick/per-entity paths, not once per network event.

### `==` on strings is case-**in**sensitive; `isEqualTo` is case-sensitive

`"B_Soldier_F" == "b_soldier_f"` is `true`; `isEqualTo` is `false`. Use `==` for class names and `typeOf` results. `isEqualTo` also **never errors on type mismatch** (`"eleven" isEqualTo 11` is `false`), hiding type bugs `==` would surface.

`in` and `find` on string arrays are case-sensitive too. Normalise both sides: a mixed-case entry in a list tested with `toLowerANSI _class in` never matches (economy's flare modules), and `unitPos` answers mixed case (`"Auto"`, `"Up"`), which broke a `find` against `["DOWN","MIDDLE","UP"]` in [orders/fnc_switchStance.sqf](../addons/orders/functions/fnc_switchStance.sqf).

### `select` out of range: sometimes `nil`, sometimes a hard error

Index `== count` returns `nil`; beyond that throws *Zero Divisor*. Use `param`/`params` with defaults for anything that may be short:

```sqf
params [["_radius", 50, [0]]];
private _mode = _args param [2, "default"];
```

**A NEGATIVE index counts from the end** for `select` and `set` (Arma 3 **v2.12**, FT-T166810): `_arr select -1` is the last element. Safe here (`REQUIRED_VERSION` 2.18, CBA needs 2.20) and used in nine places ([reducePath.sqf:78](../addons/path/functions/fnc_reducePath.sqf#L78), [isPatrol.sqf:41](../addons/path/functions/fnc_isPatrol.sqf#L41), [followTick.sqf:145](../addons/path/functions/fnc_followTick.sqf#L145)...). Do not "fix" it. Write the version next to version-dependent claims (see also `break`, v2.02).

### `params` destructures `_this` — passing one array gives the callee its first element

`params ["_ctx"]` receives `_this select 0`:

```sqf
_ctx call _renderer;     // WRONG - renderer's _ctx is _camPos
[_ctx] call _renderer;   // right
```

Shipped in `rtz_core`'s frame loop, breaking every `RENDER_WORLD` renderer: bare-number reads threw *Generic error* then *Zero Divisor*, and since an error aborts the scope the mod drew nothing while native Zeus icons kept working. The reported line can be the propagation point rather than the fault, and a guard placed **after** the throwing statement never runs. If the header says `Arguments: 0: <thing>`, the caller owes `[thing]`.

### A unit released from remote control cannot aim, and only recreating it helps (T179189)

An engine bug: a released unit turns toward the enemy but never puts its gun on target, with nothing wrong visible (`animationState` identical, `checkAIFeature` all enabled). Tried in-game and **failed**: LAMBS `taskReset`, `disableAI`/`enableAI "ALL"`, re-applying all skills, `setUnitLoadout` + `selectWeapon`, fresh group + `joinSilent`. Only `createUnit` a replacement, copy state, `deleteVehicle` the original **works**; `rtz_control_fnc_rcRebuild` does this (Zeus Wargame hit the same bug, `jac_wargameMain.sqf:2054`). The released *pose* is a separate bug with a separate fix (`lambs_main_fnc_doAnimation`, `doWatch objNull`, `lookAt objNull`); fixing it alone looks like success but the unit still cannot shoot.

### `_applyInitRetroactively` is silently forced false for non-init events

`CBA_fnc_addClassEventHandler`'s sixth argument only works for `"init"`/`"initPost"`; for `"Fired"`, `"FiredMan"`, `"IncomingMissile"` etc. CBA resets it. Units already on the map are still covered, by the unconditional `forEach _entities` sweep further down. Drop the argument on non-init registrations and do not credit it in comments (`rtz_missile` did).

### CBA's XEH re-runs on `createUnit`; hand-added event handlers do not

CBA XEH classes (ACE3, ZEN, LAMBS, RTZ `XEH_preInit`) re-attach to a recreated unit, so replacement is cheap. A bare runtime `addEventHandler`, or anything a registry holds by object reference, is **not** carried. Ask "who holds a handle on this object?" before replacing it. `allVariables _object` works on objects and moves per-object variables without a stale list (it cannot tell if one was set public).

#### …so never store a MACHINE-LOCAL HANDLE in an object variable

`rcRebuild` copies every variable to the replacement and **broadcasts it public**, so an EH index, PFH id or display/control reference lands on a unit where it means nothing. The danger is the *guard* built on it:

```sqf
if (!isNil {_unit getVariable QGVAR(myEH)}) exitWith {};                                          // BAD - latches shut after a rebuild
if (netId _unit in GVAR(myEHs)) exitWith {};                                                      // GOOD - machine-local map by netId
GVAR(myEHs) set [netId _unit, _unit addEventHandler ["AnimDone", {...}]];
```

Shipped in `rtz_orders`' gear animation: after a remote-control release the rebuilt unit had a non-nil marker and no handler, so the animation never played again for that man, mission-long, on every machine. Do not clear the stale index (it may now name another mod's handler). Values that are true *about the unit* (timestamp, claim, loadout flag) stay on the object: would it still be true if the unit woke up on another machine?

### `BIS_fnc_getPitchBank` takes the object bare; its setter takes an array

```sqf
[_object, _pitch, _bank] call BIS_fnc_setPitchBank;
(_object call BIS_fnc_getPitchBank) params ["_pitch", "_bank"];   // BARE object
```

`[_object]` throws *getdir: Type Array, expected Object* naming a line inside the BIS file, not your call site. `hemtt check` cannot catch it; it aborted the strike order in-game testing. Copy the convention from a mod that uses it (ZEN `zen_modules_fnc_moduleRotateObject`, ACE3 `ace_common_fnc_getPitchBankYaw`).

### Position commands return `[]`, and one fallback is not enough

`unitAimPositionVisual` returns `[]` for an empty hull or the frames before a crewed vehicle's crew is moved in; `modelToWorldVisual` also returns `[]` while the model is unresolved. So the obvious fallback is `[]` exactly when needed. Test `count _base < 3` (not `isEqualTo []`), **re-test after the fallback**, and skip the frame:

```sqf
private _base = unitAimPositionVisual _veh;
if (count _base < 3) then { _base = _veh modelToWorldVisual [0, 0, ((boundingBoxReal _veh) param [1, []]) param [2, 0]] };
if (count _base < 3) then { continue };
```

Shipped in one edit: `distance` threw *Generic error* and killed the renderer pass ([fnc_drawVehicleTags.sqf](../addons/hud/functions/fnc_drawVehicleTags.sqf)); `vectorAdd` + `drawIcon3D` was a silent no-op ([fnc_drawSpots.sqf](../addons/spotting/functions/fnc_drawSpots.sqf)).

### `selectionPosition` is animated, not a per-class constant — never memoize it

It returns the position "in model space pertaining to the current animation in render time scope": head/hands/weapon move as a man leans, crouches or goes prone (`CBA_fnc_modelHeadDir` derives live head facing from it). Re-read per frame, via a macro rather than a function when per entity per frame ([script_macros.hpp](../addons/main/script_macros.hpp)):

```sqf
GVAR(headOffsetCache) getOrDefaultCall [typeOf _unit, {_unit selectionPosition "Head"}, true]   // BAD - frozen in the first unit's pose
#define HEAD_POS(obj) ((obj) modelToWorldVisual ((obj) selectionPosition "Head"))                // GOOD
```

Memoizing on `typeOf` is right for genuine *config* reads (`EFUNC(common,classInfo)`, `GVAR(magazineCapacities)`); the line is config vs. model-state.

#### …but a *label* does not want an animated anchor at all

`HEAD_POS` suits an icon meaning "this man" (spot chevron, RC portrait). A **head tag** dived ~1.3 m when a man went prone (live head ~1.65 m standing, ~0.3 m prone). The first fix, `boundingBoxReal`, was **wrong and shipped**: for `CAManBase` the engine returns a generic, stance-quantized box (top 1.9 upright, 0.8 prone; x/y identical on every man; `boundingBox` is byte-identical). Use a flat model-space constant (`MAN_TAG_TOP`, `EFUNC(hud,tagAnchor)`):

```sqf
_obj modelToWorldVisual [0, 0, 1.9]
```

Then the `typeOf` memo made the stance error permanent: one prone rifleman pinned every rifleman's tag at 0.8 m. Lessons: (1) "real" is not "static": sample the class in two states and diff before caching; (2) a memo turns a small dynamic error into a large permanent one; (3) a wrong fix that removes the symptom is worse than none: verify the mechanism.

### `ctrlTextWidth` measures a control, not the glyphs — it adds 0.008 UI-x per side

For `drawIcon3D` text use `getTextWidth`; `ctrlTextWidth` includes hardcoded 0.008 margins per side (+0.016 per string).

```sqf
_text getTextWidth ["RobotoCondensedBold", _size]   // GOOD; also works before findDisplay 46 exists
```

Plausible and silent: `EFUNC(hud,drawTagLine)` walks its cursor by these widths, so each chunk landed 0.016 past the baked-in `" · "` and the line sat 0.008 left of its entity. The error scales with strings measured, so no `ICON_TEXT_GAP` can be tuned against it. If you nudge a spacing constant to make icons sit right, check what measured them first.

### `drawIcon3D` centres its ICON on the anchor but hangs its TEXT below it

The texture is centred; the string starts at about `y + height/2`. Mixing them (a tag row, text on a zero-size icon in `EFUNC(hud,drawTagLine)`) leaves icons half a line high. `ICON_BASELINE` (half the font height, `addons/hud/script_component.hpp`) nudges every icon, applied in [`drawUnitTags`](../addons/hud/functions/fnc_drawUnitTags.sqf) and [`drawTagBar`](../addons/hud/functions/fnc_drawTagBar.sqf). No aspect correction (text size is UI-y). Alternatively use a negative `offsetY` (params 13-14) on the text; pick one and use it everywhere. Tags nudge icons because de-confliction measures the text anchor.

### The texture's own crop is part of its size

The *sheet* is scaled, not the glyph. The simpletask family (`\a3\ui_f\data\igui\cfg\simpletasks\types\*`) insets ~12% per side; the map-marker flag (`...\markers\military\flag_ca.paa`) is a pin that rendered taller and top-heavy, and no `ICON_TEXT_GAP`/`ICON_DRAW` value fixes art mismatch. At ~30 px **ink** decides legibility: of the four flag textures only `\a3\ui_f\data\igui\cfg\actions\takeflag_ca.paa` is solid (45% ink; the rest are 21-28% hairlines). It is edge-to-edge, so `FLAG_ICON_SCALE` trims the draw and `FLAG_ICON_FOOT` narrows the layout slot. Check by decoding the sheet's alpha bounding box and ink fraction.

### `drawIcon3D`'s icon size is a fixed SCREEN size — do not divide it by `_perMetre`

`ICON_DRAW 23` / `ICON_FOOT 1.1` are one icon in two units; their ratio (20.9) is an engine constant, not a camera term.

```sqf
private _iconDraw = (_size * ICON_FOOT) / _perMetre;   // BAD - 1/_perMetre is ~21 at 16 m, ~67 at 50 m: a white slab over the unit
private _iconDraw = _size * ICON_DRAW;                 // GOOD
```

Clean disproof: tripling the size argument at one range tripled the glyph, so rendered size tracks the argument only; one screenshot settles any screen-vs-world question. The flag icon appearing to drift from the words when zoomed out is real and still **unexplained**; placement provably cannot cause it (`_camRight` is perpendicular to the view axis). ACE3's `ace_finger` zoom term is FOV, not distance, and its `proximityScaling` is deliberate.

### A screen-space offset added to an AGL position rides the terrain

`drawIcon3D`, `drawLine3D`, `worldToScreen` take **PositionAGL**, Z measured from terrain *under the point*. Adding a horizontal camera-basis vector holds height-above-ground constant, so the point climbs and descends hills. Offset in ASL:

```sqf
_agl vectorAdd (_camRight vectorMultiply _metres)                           // BAD
ASLToAGL ((AGLToASL _agl) vectorAdd (_camRight vectorMultiply _metres))     // GOOD
```

Large multiplier: a 0.1 UI-x chunk at 150 m is ~20 m of world offset. [`EFUNC(hud,drawTagLine)`](../addons/hud/functions/fnc_drawTagLine.sqf) put three chunks on three patches of ground, so the tag tore apart on hills (flat terrain hid it). Altitude also changes depth, so spacing drifts, and the `_perMetre` probe is wrong too. The older two-draw version shared one anchor, so the shared error was invisible; splitting it made it a tear.

### `findIf` returns `-1`, so test `!= -1`

`findIf {...} > 0` misses index 0. Use `findIf` (stops at first hit), not `count` (evaluates every element), for existence tests.

### `getVariable` without a default returns `nil`

Use `getVariable [QGVAR(count), 0]`; the `nil` otherwise errors far from the read.

### `isNil` vs `isNull` vs `alive`

`isNil`: never set. `isNull`: holds `objNull`/`grpNull`/a deleted object (use `isNull _obj`, not `== objNull`); a deleted object's variable is *not* `nil`. `alive`: the object exists but may be a corpse or wreck, so test it separately ([fnc_collectLootables.sqf:50-52](../addons/loot/functions/fnc_collectLootables.sqf#L50-L52)).

### `typeOf` vs `typeName`

`typeOf _unit` is the config class (`"B_Soldier_F"`); `typeName _x` is the SQF data type (`"OBJECT"`).

---

### A negative `add*Cargo` count removes entries (Arma 3 v2.14+)

`_box addItemCargoGlobal [_class, -1]` takes one out; the same holds for `addWeaponCargo`, `addMagazineCargo` and `addBackpackCargo` and their Global forms (BI wiki). Unconfirmed for a weapon stored with attachments: test it before relying on it ([fnc_forceTake.sqf](../addons/loot/functions/fnc_forceTake.sqf)).

## 4. Multiplayer & locality

### AI orders only take effect where the group is local

`doMove`, `commandMove`, waypoint creation, `setSkill`, `setUnitPos`, inventory changes do nothing, silently, if issued elsewhere. Route with `CBA_fnc_targetEvent` / `remoteExec` to the owner.

### Argument-local vs argument-global is decided per command, not per family

Failure is silent, and "done" toasts still fire. `rtz_supply` repaired and rearmed correctly but never refuelled units owned by a headless client or player, because `setDamage` and `setFuel` sit on opposite sides. The component no longer writes either (engine service actions do), but `actionNow` is argument-local too.

| Command | Arguments | Notes |
|---|---|---|
| `setDamage` | **Global** | Works from anywhere (ACE3 `fnc_doFullRepair` calls it bare) |
| `action` / `actionNow` | **Local** (acting unit) | Routed by `QGVAR(service)` in [supply/fnc_applyService.sqf](../addons/supply/functions/fnc_applyService.sqf); `rtz_supply` correctness rests on it |
| `setFuel`, `setVehicleAmmo` | **Local** | ZEN routes them (and `setAmmoCargo`/`setFuelCargo`/`setRepairCargo`) the same way |
| `setHit` / `setHitPointDamage` | **Local** | Unlike `setDamage` |
| `disableAI` / `enableAI` | **Local** | Stored per machine; does not travel with locality |
| `setVelocity`, `setDriveOnPath` | **Local** | |
| `setDir` | **Local** | Unlike `setPosASL`. ZEN routes it through `zen_common_setDir`; [place/fnc_commitPlacement.sqf](../addons/place/functions/fnc_commitPlacement.sqf) does the same (evidence, not proof) |
| `allowFleeing` | **Local** (group) | [officer/fnc_applyAuraEffects.sqf](../addons/officer/functions/fnc_applyAuraEffects.sqf) guards on `local _group` |

`community.bistudio.com` returns 403 to automated fetches (WebFetch, API, `Special:Export`, `?action=raw`), and search summaries paraphrase (one wrongly said `setDamage` is local). Read a mature mod's source via `raw.githubusercontent.com` (`acemod/ACE3`, `CBATeam/CBA_A3`): a command called unguarded in code that works in MP is arg-global; one behind a `local` check or event route is arg-local. That is evidence, not proof; record which you have.

### The server is *not* always where the AI is local

AI on a headless client or in a player-led group is local to that machine. "AI ⇒ server" breaks on exactly those setups ([fnc_grantCurators.sqf:10-14](../addons/common/functions/fnc_grantCurators.sqf#L10-L14) forwards with `CBA_fnc_serverEvent`).

### Locality is not established once — a long-running order must re-test it every tick

Ownership moves after issue (`rtz_control` transfer, HC rebalance, JIP) and an AI order does not survive the move; a merely *waited-on* order runs to its timeout and reports the wrong cause. [common/fnc_approach.sqf](../addons/common/functions/fnc_approach.sqf) did this to `assemble`/`mine`/`loot`/`repair` until `!local _lead` joined its watch condition. Test on every tick:

```sqf
private _finished = !alive _unit || {!local _unit} || { /* ... */ };
```

See [path/fnc_followTick.sqf:78](../addons/path/functions/fnc_followTick.sqf#L78) and [slide/fnc_slideTick.sqf](../addons/slide/functions/fnc_slideTick.sqf) (hoists `local` out of the throttled block so handover is noticed the same frame).

- **Teardown runs on the wrong machine:** restore commands are argument-local and no-op on the machine that lost the object. [slide/fnc_endSlide.sqf](../addons/slide/functions/fnc_endSlide.sqf) applies the local half and targets the owner for the rest.
- **Split pairs ping-pong:** if the receiver re-runs the routing, an object split across machines (player in an AI-owned hull) bounces the event forever. Send an explicit "apply only" flag (`endSlide`'s `_reroute`).
- **Machine-local state does not travel:** a unit changing hands arrives with AI enabled. `rtz_captive` re-applies from a `CAManBase` `"Local"` handler ([captive/fnc_surrenderApply.sqf](../addons/captive/functions/fnc_surrenderApply.sqf)).

### One errand per unit at a time — `approach` SUPERSEDES, it does not queue

[common/fnc_approach.sqf](../addons/common/functions/fnc_approach.sqf) stamps a fresh `approachOrder` token per call; the previous order resolves **silently** (neither `onArrive` nor `onFail`, no toast, no log). Right for redirecting an engineer, a trap for lists of jobs. `rtz_dig`'s `startDig` dispatched a digger's whole run of cells in one frame, so every cell but the last was superseded: a ten-cell trench with two engineers dug two cells, `TRENCH_PENDING` never hit zero, and it looked like a pathing problem. Dispatch one errand per unit and send the next when it reports back; `rtz_mine`/`loot`/`assemble`/`repair` do, and `rtz_dig` now chains via [dig/fnc_dispatchCell.sqf](../addons/dig/functions/fnc_dispatchCell.sqf).

A drawn path claims the token too. Anything that moves a man by hand with `MOVE`/`ANIM` off must also let go on the local event `rtz_common_errandTakeover`, not on its next tick: two such systems each save the flags, and one that saves them while the other has them off "restores" them off for good.

### `remoteExec`'d code does not capture local variables

Code runs in a fresh scope on the target; pass everything in the argument array. Targets: `0` everyone, `2` server, negative ID = everyone **except** it. `remoteExec` is scheduled, `remoteExecCall` unscheduled (the wrong one puts a `sleep` in an unscheduled scope, §1). JIP only happens if you pass a JIP parameter.

### `setVariable` broadcast vs. JIP

`_obj setVariable ["x", _v, true]` broadcasts **and** persists for JIP; `publicVariable` broadcasts but does **not** reach later joiners. `SETPVAR` ([script_macros.hpp:22-23](../addons/main/script_macros.hpp#L22-L23)) is the public-flag helper. Proof: `CBA_fnc_globalEventJIP` creates a networked namespace and writes entries with `setVariable [_jipID, _value, true]` ([source](https://github.com/CBATeam/CBA_A3/blob/master/addons/events/fnc_globalEventJIP.sqf)); it would be one line if `publicVariable` reached JIP clients. Shipped in `rtz_economy`: a mid-operation curator read `-1` and saw a blank countdown until the next payout. It now uses `CBA_fnc_globalEventJIP` under a **stable JIP id** so each payout overwrites the last.

### CBA settings are not ready in `postInit`

Synced values arrive a frame or more after `postInit`. Gate on the event:

```sqf
["CBA_settingsInitialized", { if (GVAR(enabled)) then { call FUNC(start) } }] call CBA_fnc_addEventHandler;
```

The early read is **not `nil`**: `cba_settings_fnc_init` ends by raising `refreshSetting`, which sets the variable synchronously, so a setting registered in your own `XEH_preInit` has a value before it returns. What lands later (`refreshAllSettings` under `CBA_fnc_execNextFrame`) is the **server's value replacing the local default**. The hazard is a one-shot decision off the stale default (starting a system the server disabled), so a default (`GETGVAR`) is no help. Code that **re-reads on every event** (class EH body, per-frame renderer) needs no gate, and gating it "defensively" is a regression (`GETGVAR` builds an array literal per call; see [fnc_detectGrenade.sqf](../addons/missile/functions/fnc_detectGrenade.sqf), per infantry shot). **`CBA_fnc_runAfterSettingsInit` does not exist** (ACE3/ZEN only): calling the `CBA_` name is a silent `nil` no-op ([spotting/XEH_postInit.sqf:3-10](../addons/spotting/XEH_postInit.sqf#L3-L10)).

### `allPlayers` includes headless clients

Also virtual curators and spectators, and can be incomplete early in a mission: `allPlayers - entities "HeadlessClient_F"`.

### `isServer` / `isDedicated` / `hasInterface` are not interchangeable

A hosted server is `isServer` *and* `hasInterface`, not `isDedicated`. Use `isServer` for who owns logic, `hasInterface` for who can draw.

### AI-state reads answer only where **the unit you ask about** is local

`expectedDestination`, `assignedTarget`, `targetKnowledge` return empty/stale data elsewhere, silently. For a crewed vehicle the state belongs to the **crewman** (`effectiveCommander` for movement, `gunner` for targeting), and a vehicle can be local while its crew's group is not: test `local` on the unit you query ([fnc_gatherTarget.sqf](../addons/hud/functions/fnc_gatherTarget.sqf)).

- `expectedDestination` returns `[position, planningMode, forceReplan]`, `[0,0,0]` when no plan. Runtime modes are **spaced and uppercase** (`DoNotPlan`, `DoNotPlanFormation`, `LEADER PLANNED`, `LEADER DIRECT`, `FORMATION PLANNED`, `VEHICLE PLANNED`); normalize, and remember `VEHICLE PLANNED` is what every driving vehicle reports.
- `targetKnowledge` returns `[knownByGroup, knownByUnit, lastSeen, lastThreat, side, positionError, position, ignoreTarget]`: index 2 sighting time, 5 error in metres, 6 an **ASL** position (needs `ASLToAGL` to draw).

### Incremental world state must be computed from a captured original, never read back

`rtz_dig` lowers a cell over ~15 steps. Read-modify-write breaks twice: progress arrives over the network (one dropped or duplicated event compounds forever), and neighbouring cells share a vertex (result depends on tick order). The digger reports a **fraction**; the server writes an absolute value from the height captured once:

```sqf
private _height = _original - (_fraction * GVAR(depth));
```

Add a monotonic guard (`CELL_SUNK`) so a late event cannot raise dug ground ([fnc_sinkCell.sqf](../addons/dig/functions/fnc_sinkCell.sqf)). Same shape as the stale-mirror findings of the 2026-09-13 sweep.

---

### `localize` answers in the language of the machine that runs it

A message built on the server (or wherever a unit is local) and shown on a curator's client reads in the HOST's language. Send stringtable keys (`LSTRING`, not `LLSTRING`) and word them on the receiver: `zen_common_fnc_showMessage` localizes every argument that is a key, so `EFUNC(common,notifyCurator)` takes keys; a composed report sends its parts as keys and formats them where it is shown ([fnc_spottingClient.sqf](../addons/spotting/functions/fnc_spottingClient.sqf)'s spotAlert receiver).

## 5. Zeus & curator specifics

### Scripted objects are not editable by any curator

`createVehicle` does not add to anyone's editable set. `_curator addCuratorEditableObjects [[_object], _addCrew];` must run on the **server** (curator modules are server-local; [fnc_grantCurators.sqf](../addons/common/functions/fnc_grantCurators.sqf)).

### A scripted module logic is renamed out from under you one frame after creation

`zen_modules_fnc_initModule` defers a `joinSilent` that moves the logic into a `bis_fnc_initModules_<category>` group, and **that reassignment resets the name**: `setName` reads back correctly in the creation frame and is blank a frame later. ZEN avoids it by naming from the dialog's confirm callback. The rehome is observable (`group _logic` changes): re-name after it, folded into the same bounded wait as the `zen_position_logics_fnc_add` server round trip ([fnc_selectFireMission.sqf](../addons/battery/functions/fnc_selectFireMission.sqf)). `add`'s `CBA_fnc_globalEventJIP` entry is unaffected; only the re-assert needs a plain `globalEvent`. The position is **not** disturbed, so do not hunt a placement bug (an unnamed target beside a bogus distance has the cause below).

### A module logic's POSITION is an input to `zen_modules_fnc_gui_fireMission`, not just its attachment

It reads the gun via `attachedTo` and a **position** via `getPosASL` before deleting the logic; the target combo measures every distance from that position. A logic created at `[0, 0, 0]` (the usual throwaway idiom, including ZEN's `fnc_createZeus`) reports every target tens of km from a gun beside it. Create it **at** the anchor, then attach (position first, as in [fnc_rcRebuild.sqf](../addons/control/functions/fnc_rcRebuild.sqf)).

### Remote-control state cannot be read remotely

`remoteControlled` / `isRemoteControlling` only answer where the unit is local (the controller's client). Read the `"bis_fnc_moduleRemoteControl_owner"` object variable (set public by the BI module, ACE3 and ZEN): [fnc_remoteControlIndicator.sqf:11-18](../addons/spotting/functions/fnc_remoteControlIndicator.sqf#L11-L18).

### `getAssignedCuratorUnit`: an `isNull` guard is not enough — use `isPlayer`

A playable Zeus slot without AI disabled leaves its body behind, so it returns a non-null, server-local **non-player** (`owner` 2). Events routed to it go to the server: a no-op on dedicated, but on a **listen server** the host renders a departed curator's data as its own. `isPlayer objNull` is `false`, so it subsumes the null check ([fnc_spotCheck.sqf:104-112](../addons/spotting/functions/fnc_spotCheck.sqf#L104-L112)).

### Context-menu conditions run constantly — keep them cheap

A `CfgContext.hpp` `condition` is evaluated as the menu builds, against the whole selection. Scans should take a limit and bail early (`FUNC(canLoot)`, pass `1`).

### A `modifierFunction` mutates a fixed-layout array — use the `ACTION_INDEX_*` macros

ZEN hands `modifierFunction` the compiled action as `_this select 0` (`zen_context_menu_fnc_compileActions`): `0` name, `1` displayName, `2` icon, `3` iconColor, `4` statement, `5` condition, `6` args, `7` insertChildren, `8` modifierFunction. Use `ACTION_INDEX_DISPLAYNAME` / `_ICON` / `_ICONCOLOR`... ([script_macros.hpp](../addons/main/script_macros.hpp)), never bare indices.

### `localize` and double-quoted strings cannot go inside `QUOTE(...)`

`QUOTE` makes a double-quoted config string, so any `"` in the expansion ends it and `hemtt check` reports *"macro's result could not be parsed"*. This hits `LLSTRING(x)` (expands to `localize "STR_…"`) and `#define`s holding double-quoted literals. Define such constants with **single** quotes (`#define STREAM_DEST 'dest'`) and resolve localized labels inside the called function from a plain id ([rtz_hud](../addons/hud)).

### A DESTROY waypoint binds to a vehicle but never to a man

`waypointAttachVehicle` takes **only on a vehicle**; against a `CAManBase` it is a silent no-op (`waypointAttachedVehicle` stays `objNull`). `waypointAttachObject` does nothing in either case. The RPT logs `Destroy waypoint not linked to a target...` every frame. An unbound DESTROY waypoint is **positional** and retired within seconds whether or not the target died; a bound one completes on the vehicle's destruction. "Retired" is **completed, not deleted**: `count waypoints _group` is unchanged and `currentWaypoint` advances past the end, and Zeus stops drawing it, so it *looks* deleted.

| Order | Target | Bound? | Held before completing |
|---|---|---|---|
| `EFUNC(attack,orderDestroy)` | infantry | no | 3.6 s, target untouched |
| Zeus right-click | infantry | no | ~11 s, target untouched |
| `EFUNC(attack,orderDestroy)` | vehicle | yes | ~9.6 s, target still alive |
| Zeus right-click | vehicle | yes | ~17 s, ending when the target died |

An engine limit (vanilla Zeus has it too): an attack on infantry is a one-shot nudge, not a standing order. Persistent tracking must be supplied and bounded (§1).

### `curatorSelected` is `[objects, groups, waypoints, markers]`

Use `SELECTED_OBJECTS` / `SELECTED_GROUPS` ([script_macros.hpp:44-45](../addons/main/script_macros.hpp#L44-L45)) and normalize through `EFUNC(common,collectUnits)` / `collectSquads` / `collectVehicles`; a selection can hand you vehicles when you wanted crew, or groups when you wanted units.

---

## 6. Preprocessor & CBA macros

### A trailing space after a line-continuation `\` breaks the macro

The `\` must be the **last** character on the line. The error is baffling and often points at a different file.

### Macros do not expand inside string literals

`"GVAR(enabled)"` is literal text. Use `QUOTE()` / `QGVAR()` for event names and `setVariable` keys (`_unit setVariable [QGVAR(state), _v]`); hand-rolled `"rtz_..."` strings drift on rename.

### `GETMVAR` / `GETGVAR` take a NAME to quote, not a variable holding one

The family wraps its first argument in `QUOTE()`:

```sqf
private _v = GETMVAR(_settingVar,2);                       // BAD - reads "_settingVar", returns the default forever
private _v = missionNamespace getVariable [_settingVar, 2];   // GOOD for runtime names (e.g. EFUNC(hud,registerStream))
```

### Commas inside macro arguments need `ARR_N`

`getVariable [ARR_2(QUOTE(var1),var2)]` is one argument; the bare form breaks inside another macro. See [script_macros.hpp:7-23](../addons/main/script_macros.hpp#L7-L23).

### Config values that contain code need `QUOTE()`

`statement` / `condition` in `CfgContext.hpp` are compiled at runtime: `statement = QUOTE([_objects] call FUNC(orderResupply));`. Without it the inner macros never expand.

### Every user-facing string goes through the stringtable

Use `LLSTRING` (SQF), `CSTRING` (configs), `LSTRING` (fully-qualified key); `hemtt check` validates stringtables. A missing entry renders the raw `STR_RTZ_...` key in-game, not an error.

---

## 7. Quick reference

| Symptom | Likely cause |
|---|---|
| Delay does nothing, code runs instantly | `sleep` in unscheduled (§1) |
| Per-frame `waitUntilAndExecute` never stops | No timeout passed (§1) |
| Loop only processes some elements | `exitWith` acting as `continue` (§2), or the 10k unscheduled `while` cap (§1) |
| `_limit` / `_firstOnly` costs as much as no limit | `exitWith` used as `break`; use `break` at the TOP of the body (§2) |
| Loop skips its `continue` and runs on | `continue` inside a `switch do` case (§2) |
| Function returns `nil` exactly when it succeeds | Bare `breakOut` with no value (§2) |
| `apply` result has `nil` slots, or a `getOrDefaultCall` entry vanishes | `exitWith` inside a value-taking block (§2) |
| Function runs on the wrong argument, no error | Duplicate `params` name, or a `private` shadowing it (§2) |
| Error on the *left* guard's own condition | `&&` without `{}` on the right (§2) |
| Rest of `postInit` silently missing | `if (nil) then` on an unsynced CBA setting (§4) |
| *Type Array, expected String* in a hashmap default block, or a cached value built from a stringified array | `_this` in `getOrDefaultCall` is `[key, hashMap]` (§3) |
| *Type Object, expected Number,Bool,Array,String,…* on hashmap access, repeating per tick | Object used as a HashMap key; use `netId` (§3) |
| Unrelated hashmap keys merge, no error | Packed number key past 2^24 (§3) |
| *Generic error* on `distance` for freshly Zeus-placed objects | `unitAimPositionVisual` and `modelToWorldVisual` return `[]` for those frames (§3) |
| Error naming a line inside a stock `\A3\Functions_F\` file | BIS function handed `[obj]` when it wants `obj` bare (§3) |
| Every renderer draws nothing, native Zeus icons fine | `_ctx call` instead of `[_ctx] call` (§3) |
| Tag/icon height frozen per class, or dives on prone | `selectionPosition` / `boundingBoxReal` memoized or misused (§3) |
| Text line lopsided; separators wider after than before | `ctrlTextWidth` instead of `getTextWidth` (§3) |
| Drawn line/icon breaks apart on slopes, fine on flat | Camera-basis offset added to an AGL position; offset in ASL (§3) |
| Icon grows into a slab as the camera pulls back | Screen-size icon divided by `_perMetre` (§3) |
| Unit released from remote control turns toward enemies but never fires | Engine bug T179189; only recreating clears it (§3) |
| Recreated object loses some behaviour, keeps most | XEH re-attaches; hand-added EHs and registry refs do not (§3) |
| Behaviour permanently dead on one unit after remote control | EH index kept in an object variable; the rebuild carried it and the guard latched (§3) |
| Order works in SP / as host, not on dedicated | Locality (§4) |
| Works for the host, breaks for clients | `isServer` vs `hasInterface` (§4) |
| One field of a multi-part write never applies, "done" toast fires | Command is argument-**local** while siblings are global (§4) |
| Order stops part-way, ends only at its timeout | Ownership moved mid-order; nothing re-tested `local` (§4) |
| Unit released everywhere except the machine holding it | Teardown ran on the machine that lost the object (§4) |
| Event bounces between two machines forever | Teardown re-routes at both ends; pass an "apply only" flag (§4) |
| Unit arrives on a new owner with AI back on | `disableAI` is machine-local; re-apply from a `"Local"` handler (§4) |
| Only the last of several queued jobs ever runs | `approach` supersedes silently (§4) |
| Late-joining curator sees a stale/blank global | `publicVariable` does not reach JIP; use `globalEventJIP` (§4) |
| Zeus can't edit a spawned object | Missing `addCuratorEditableObjects` (§5) |
| Module logic named, then blank one frame later | `initModule`'s deferred `joinSilent` resets the name (§5) |
| ZEN target combo reports tens of km | Carrier logic created at `[0, 0, 0]` (§5) |
| Attack waypoint on infantry vanishes after seconds | DESTROY cannot bind to a man; it completes, not deleted (§5) |
| Baffling error pointing at an unrelated file | Trailing space after `\` in a macro (§6) |
| Variable name appears literally in-game | Macro inside a string literal, missing `QUOTE` (§6) |
| A setting never takes effect, no error | `GETMVAR` given a variable instead of a name (§6) |
| Icons draw in first person, or behind the Zeus map | Own `Draw3D` handler instead of an `EFUNC(hud,registerRenderer)` renderer (see CLAUDE.md) |
