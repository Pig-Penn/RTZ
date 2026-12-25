#include "script_component.hpp"
/*
 * Author: Maxim
 * Receives an airstrike order on the machine that owns the aircraft, captures what
 * the strike is about to override, and registers the record the tick will drive.
 *
 * Arguments:
 * 0: Aircraft <OBJECT>
 * 1: Aim point ASL <ARRAY>
 * 2: Bearing, direction of flight in degrees <NUMBER>
 * 3: Weapon as [weapon, turretPath, type] <ARRAY>
 *
 * Return Value:
 * None
 *
 * Example:
 * [_vehicle, _aim, 270, ["Bomb_04_Plane_CAS_01_F", [-1], 3]] call rtz_airstrike_fnc_executeStrike
 *
 * Public: No
 */

params ["_vehicle", "_aim", "_bearing", "_weaponData"];

// The setting is GLOBAL, so this machine holds its own copy and is entitled to refuse.
// The condition on the curator's client is a UI gate, not an authorization: a curator
// whose client has the feature on must not be able to fly an aircraft on a machine
// where it is off.
if (!GVAR(enabled)) exitWith {};

if (!local _vehicle) exitWith {};
if (!alive _vehicle) exitWith {};

private _driver = driver _vehicle;
if (isNull _driver || {!alive _driver} || {isPlayer _driver}) exitWith {};

// A re-order REPLACES, it never stacks. Without this a curator who re-tasks the same
// jet three times gets three records driving one hull, each fighting the others for
// its velocity — the same shape as the per-order watch EFUNC(attack,addWaypoint)
// used to stack, since deleted.
private _existing = GVAR(active) findIf {(_x select STRIKE_PLANE) isEqualTo _vehicle};

if (_existing != -1) then {
    [GVAR(active) select _existing] call FUNC(endStrike);
    GVAR(active) deleteAt _existing;
};

// Captured BEFORE anything is forced, so teardown restores the state the aircraft
// actually had rather than the state this strike put it in. Restoring blanket-enabled
// AI would switch on features some other RTZ order had deliberately disabled.
private _restore = [
    _driver checkAIFeature "MOVE",
    _driver checkAIFeature "TARGET",
    _driver checkAIFeature "AUTOTARGET",
    behaviour _driver,
    combatMode (group _driver)
];

// Published for a machine that gains the aircraft with no record of the strike: the
// record and its PFH live only here, so if this machine leaves mid-strike (a curator's
// own jet, his client disconnecting) nothing would ever hand back the CARELESS /
// hold-fire group, which travels with it. See the "Local" handler in XEH_postInit.
_vehicle setVariable [QGVAR(strike), [_driver, _restore, objNull], true];

_driver disableAI "MOVE";
_driver disableAI "TARGET";
_driver disableAI "AUTOTARGET";
_driver setBehaviour "CARELESS";
(group _driver) setCombatMode "BLUE";

private _start = _aim getPos [RUN_IN_DISTANCE, _bearing + 180];
_start set [2, (getTerrainHeightASL _start) + RUN_IN_ALTITUDE];

// Derived ONCE, here, rather than re-read from config on every tick. Bounded at BOTH
// ends: uncapped, a fast jet flies the whole rail in seven seconds and the dive reads
// as a blur, while a propeller aircraft on the floor alone takes over a minute and runs
// out of RUN_TIMEOUT partway down.
private _cruise = ((((getNumber (configOf _vehicle >> "maxSpeed") * CRUISE_COEF) / 3.6) max CRUISE_MIN) min CRUISE_MAX);

// The steering rate-limits pitch and bank, so both are STATE carried between ticks and
// both have to start from what the aircraft is ACTUALLY doing. Seeded from zero, the
// first ingress tick would level a banked aircraft in one frame — the exact snap the
// rate limits exist to remove.
//
// The getter takes the object BARE, unlike BIS_fnc_setPitchBank next door, which takes
// it in an array with the two angles. Handing this one an array reaches a `getDir` on it
// inside fn_getPitchBank and throws "Type Array, expected Object". ZEN's
// zen_modules_fnc_moduleRotateObject is the pattern.
(_vehicle call BIS_fnc_getPitchBank) params ["_pitch", "_bank"];

private _now = CBA_missionTime;
private _ingressBy = _now + INGRESS_TIMEOUT + (_vehicle distance2D _start) / _cruise;

GVAR(active) pushBack [
    _vehicle, _driver, _aim, _bearing, _weaponData,
    PHASE_INGRESS, _start, _restore, [], objNull,
    0, 0, _ingressBy, _ingressBy + STRIKE_TIMEOUT, 0,
    _cruise, 0, 0, false,
    _pitch, _bank, 0, [], false
];

// Created by the first strike, destroyed by the last. Between strikes the handler
// does not exist, so idle cost is nothing rather than merely small.
if (GVAR(pfh) == -1) then {
    GVAR(lastTick) = _now;
    GVAR(pfh) = [LINKFUNC(strikeTick), 0] call CBA_fnc_addPerFrameHandler;
};
