#include "script_component.hpp"
/*
 * Author: Maxim
 * Ends the cover hold on soldiers: clears the watch, hands the stance back to the AI
 * and returns them to formation. The mirror of what FUNC(settleCover) forces on
 * arrival. Acts only where each soldier is local.
 *
 * objNull for the watch, not a position: objNull hands the direction back to the AI
 * (rtz_control's FUNC(resetApply) makes the same point).
 *
 * Arguments:
 * 0: Soldiers <ARRAY of OBJECT>
 *
 * Return Value:
 * None
 *
 * Example:
 * [[_unit]] call rtz_cover_fnc_releaseUnits
 *
 * Public: No
 */

params ["_units"];

{
    // The In Cover tag icon (GVAR(slot)) ends with the hold, whoever is local.
    if (!isNull _x && {!isNil {_x getVariable QGVAR(slot)}}) then {
        _x setVariable [QGVAR(slot), nil, true];
    };

    if (alive _x && {local _x} && {!isPlayer _x}) then {
        _x doWatch objNull;
        _x setUnitPos "AUTO";
        _x doFollow (leader _x);
    };
} forEach _units;
