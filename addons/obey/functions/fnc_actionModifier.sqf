#include "script_component.hpp"
/*
 * Author: Maxim
 * CfgContext modifierFunction for the Tight Control toggle. Labels the entry with
 * what the click will do, by FUNC(toggle)'s any-off-wins rule over the same set.
 *
 * Arguments:
 * 0: The action array (mutated in place) <ARRAY>
 * 1: Selection objects + hovered entity <ARRAY>
 * 2: Selected groups <ARRAY>
 *
 * Return Value:
 * None
 *
 * Example:
 * [_action, _objects, _groups] call rtz_obey_fnc_actionModifier
 *
 * Public: No
 */

params ["_action", "_objects", "_groups"];

private _units = [_objects, _groups] call FUNC(collectUnits);
if (_units isEqualTo []) exitWith {};

if ((_units findIf { !(_x getVariable [QGVAR(on), false]) }) != -1) then {
    SET_ACTION(_action,LLSTRING(ActionOn),ICON_OBEY,COLOR_OBEY_ON);
} else {
    SET_ACTION(_action,LLSTRING(ActionOff),ICON_OBEY,COLOR_OBEY_OFF);
};
