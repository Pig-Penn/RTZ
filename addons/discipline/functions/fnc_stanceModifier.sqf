#include "script_component.hpp"
/*
 * Author: Maxim
 * CfgContext modifierFunction for the stance entries. Labels each with what the
 * click will do, by FUNC(stanceToggle)'s rule over the same set.
 *
 * Arguments:
 * 0: The action array (mutated in place) <ARRAY>
 * 1: Selection objects + hovered entity <ARRAY>
 * 2: Selected groups <ARRAY>
 * 3: Stance, STANCE_HOLD or STANCE_DEFENSIVE <NUMBER>
 *
 * Return Value:
 * None
 *
 * Example:
 * [_action, _objects, _groups, 1] call rtz_discipline_fnc_stanceModifier
 *
 * Public: No
 */

params ["_action", "_objects", "_groups", "_stance"];

private _units = [_objects, _groups] call FUNC(collectUnits);
if (_units isEqualTo []) exitWith {};

private _set = (_units findIf {
    !(_x getVariable [QGVAR(on), false])
    || { ((group _x) getVariable [QGVAR(stance), STANCE_NONE]) != _stance }
}) != -1;

if (_stance == STANCE_HOLD) then {
    if (_set) then {
        SET_ACTION(_action,LLSTRING(ActionHold),ICON_HOLD,COLOR_DISCIPLINE_ON);
    } else {
        SET_ACTION(_action,LLSTRING(ActionHoldOff),ICON_HOLD,COLOR_DISCIPLINE_OFF);
    };
} else {
    if (_set) then {
        SET_ACTION(_action,LLSTRING(ActionDefensive),ICON_DEFENSIVE,COLOR_DISCIPLINE_ON);
    } else {
        SET_ACTION(_action,LLSTRING(ActionDefensiveOff),ICON_DEFENSIVE,COLOR_DISCIPLINE_OFF);
    };
};
