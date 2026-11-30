#include "script_component.hpp"
/*
 * Author: Maxim
 * SERVER. Flash the wedge marker of a spotted unit that just fired, on every curator
 * watching it. Throttled per unit to bound network cost in a firefight.
 *
 * Called by the server's own FiredMan handler for server-local shooters, and by the
 * QGVAR(remoteFired) handler for shooters local to another machine
 * (FUNC(spottingOwner) forwards those, since FiredMan fires only where the shooter
 * is local).
 *
 * Arguments:
 * 0: Shooter <OBJECT>
 *
 * Return Value:
 * None
 *
 * Example:
 * [_unit] call rtz_spotting_fnc_fireBlink
 *
 * Public: No
 */

params ["_unit"];

private _id = netId _unit;
// get + isNil, not getOrDefault with an inline []: SQF evaluates a getOrDefault
// default EAGERLY, so that form built and discarded an array on every shot.
private _spotters = GVAR(wedgeByUnit) get _id;
if (isNil "_spotters") exitWith {};

// Throttle: one blink event per FIRE_BLINK_THROTTLE per unit (slightly under the blink
// duration, so sustained auto-fire stays lit).
private _now = CBA_missionTime;
if (_now - (GVAR(blinkThrottle) getOrDefault [_id, 0]) < FIRE_BLINK_THROTTLE) exitWith {};
GVAR(blinkThrottle) set [_id, _now];

{
    _x params ["_mrkr", "_player"];
    // The lookup is rebuilt only once per check interval, so the player may have
    // disconnected since. isPlayer, not isNull: a departed player's leftover AI body is
    // non-null and server-local, so the blink would land on the server/host instead.
    if (isPlayer _player) then {
        [QGVAR(blink), [_mrkr], _player] call CBA_fnc_targetEvent;
    };
} forEach _spotters;
