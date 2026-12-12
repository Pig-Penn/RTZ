#include "script_component.hpp"
/*
 * Author: Maxim
 * Context-menu statement (and the keybind's body): flips the resolved squads
 * into or out of Discipline, driving the whole set to one state.
 *
 * Any-off-wins: while one unit in the set is not Disciplined, the click
 * puts all of them in; only a set that is fully on is released.
 * FUNC(actionModifier) applies the same rule, so the label predicts the click.
 *
 * Release also clears the squad's stance (Hold Ground, Defensive), so turning it
 * back on starts with none.
 *
 * One event targeted at the whole unit list: CBA delivers it once per owning
 * machine, and FUNC(apply) keeps only the units local there.
 *
 * Arguments:
 * 0: Selected objects (hovered entity may be included) <ARRAY>
 * 1: Selected groups <ARRAY> (default: [])
 *
 * Return Value:
 * Something was toggled <BOOL>
 *
 * Example:
 * [_objects + [_hoveredEntity], _groups] call rtz_discipline_fnc_toggle
 *
 * Public: No
 */

params ["_objects", ["_groups", []]];

private _units = [_objects, _groups] call FUNC(collectUnits);
if (_units isEqualTo []) exitWith { false };

private _newOn = (_units findIf { !(_x getVariable [QGVAR(on), false]) }) != -1;

// The squad-level marker FUNC(sweep) reads to bring in men who join later.
// Public, so the owner of every member sees it. FUNC(apply) never reads it, and
// the sweep only uses it to ADD men, so it does not matter whether it or the
// event reaches a remote owner first.
private _grps = [];
{ _grps pushBackUnique group _x } forEach _units;
{
    if (_newOn) then {
        _x setVariable [QGVAR(groupOn), true, true];
    } else {
        _x setVariable [QGVAR(groupOn), nil, true];
        _x setVariable [QGVAR(stance), nil, true];
        _x setVariable [QGVAR(stanceMark), nil, true];
    };
} forEach _grps;

[QGVAR(apply), [_units, _newOn], _units] call CBA_fnc_targetEvent;

// One icon per entity: a crew's icons would all stack on the vehicle.
private _color = [COLOR_DISCIPLINE_OFF, COLOR_DISCIPLINE_ON] select _newOn;
private _drawn = [];
{
    private _veh = vehicle _x;
    if !(_veh in _drawn) then {
        _drawn pushBack _veh;
        [[["ICON", [_veh, ICON_DISCIPLINE, _color]]], HINT_DURATION, _veh] call zen_common_fnc_drawHint;
    };
} forEach _units;

[[LLSTRING(MsgOff), LLSTRING(MsgOn)] select _newOn, count _grps] call EFUNC(common,showCountMessage);

true
