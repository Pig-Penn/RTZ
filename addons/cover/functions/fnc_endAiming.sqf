#include "script_component.hpp"
/*
 * Author: Maxim
 * Closes the Take Cover session, if one is open: removes its display handlers and its
 * renderer and hands ZEN's pickers back. Safe to call with no session open.
 *
 * Arguments:
 * None
 *
 * Return Value:
 * None
 *
 * Example:
 * call rtz_cover_fnc_endAiming
 *
 * Public: No
 */

if (GVAR(aiming) isEqualTo []) exitWith {};

private _handlers = GVAR(aiming) select AIM_HANDLERS;

// Cleared BEFORE the handlers are removed, so one that fires during removal sees a
// closed session rather than a half-torn-down one.
GVAR(aiming) = [];

// Cleared outright: FUNC(beginAiming) refuses to open over an active picker, so this
// was false before the session set it.
zen_common_selectPositionActive = false;

private _display = findDisplay IDD_RSCDISPLAYCURATOR;

if (!isNull _display) then {
    {
        _x params ["_type", "_id"];
        _display displayRemoveEventHandler [_type, _id];
    } forEach _handlers;
};

[QGVAR(aim), RENDER_WORLD] call EFUNC(core,unregisterRenderer);
