#include "script_component.hpp"
/*
 * Author: Maxim
 * Context-menu statement (and keybind body) for the Hold Ground and Defensive
 * stances: gives the resolved squads the stance, or takes it away.
 *
 * Any-not-in-wins, as FUNC(toggle): while one unit in the set is not Disciplined
 * or his squad has another stance, the click puts the whole set in this stance,
 * turning Discipline on where it was off. Only a set fully in it is taken out,
 * and that leaves the squads Disciplined with no stance — the curator asked to end
 * the stance, not the mode. FUNC(stanceModifier) applies the same rule.
 *
 * The stance is sent in the event as well as published on the group, so a remote
 * owner does not depend on which of the two arrives first; FUNC(sweep) settles any
 * difference within one pass. The squad's waypoint mark is published with it, as
 * seen here at the click, so a Zeus move made before the order reaches a remote
 * owner still ends the stance there (QGVAR(stanceMark), script_component.hpp).
 *
 * Arguments:
 * 0: Selected objects (hovered entity may be included) <ARRAY>
 * 1: Selected groups <ARRAY>
 * 2: Stance, STANCE_HOLD or STANCE_DEFENSIVE <NUMBER>
 *
 * Return Value:
 * Something was changed <BOOL>
 *
 * Example:
 * [_objects + [_hoveredEntity], _groups, 1] call rtz_discipline_fnc_stanceToggle
 *
 * Public: No
 */

params ["_objects", "_groups", "_stance"];

private _units = [_objects, _groups] call FUNC(collectUnits);
if (_units isEqualTo []) exitWith { false };

private _set = (_units findIf {
    !(_x getVariable [QGVAR(on), false])
    || { ((group _x) getVariable [QGVAR(stance), STANCE_NONE]) != _stance }
}) != -1;
private _newStance = [STANCE_NONE, _stance] select _set;

private _grps = [];
{ _grps pushBackUnique group _x } forEach _units;
{
    _x setVariable [QGVAR(groupOn), true, true];
    if (_newStance == STANCE_NONE) then {
        _x setVariable [QGVAR(stance), nil, true];
        _x setVariable [QGVAR(stanceMark), nil, true];
    } else {
        _x setVariable [QGVAR(stance), _newStance, true];
        // The waypoints as the curator sees them NOW (see QGVAR(stanceMark))
        _x setVariable [QGVAR(stanceMark), WAYPOINT_MARK(_x), true];
    };
} forEach _grps;

[QGVAR(apply), [_units, true, false, true, _newStance], _units] call CBA_fnc_targetEvent;

private _icon = [ICON_DISCIPLINE, ICON_HOLD, ICON_DEFENSIVE] select _newStance;
private _drawn = [];
{
    private _veh = vehicle _x;
    if !(_veh in _drawn) then {
        _drawn pushBack _veh;
        [[["ICON", [_veh, _icon, COLOR_DISCIPLINE_ON]]], HINT_DURATION, _veh] call zen_common_fnc_drawHint;
    };
} forEach _units;

[[LLSTRING(MsgStanceOff), LLSTRING(MsgHold), LLSTRING(MsgDefensive)] select _newStance, count _grps] call EFUNC(common,showCountMessage);

true
