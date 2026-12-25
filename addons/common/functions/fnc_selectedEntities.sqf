#include "script_component.hpp"
/*
 * Author: Maxim
 * The curator's selection as one list of entities. A Zeus selection arrives as two
 * DISJOINT lists: a group picked by its group icon lands in SELECTED_GROUPS with none
 * of its units in SELECTED_OBJECTS, so a handler that reads only the second does
 * nothing for it. Every keybind that acts on units or vehicles reads the selection here.
 *
 * A group picked by icon contributes its living men, never their vehicles: the men may
 * be passengers of somebody else's. Callers that want hulls resolve them from the men.
 *
 * Arguments:
 * None
 *
 * Return Value:
 * Selected entities, unique <ARRAY>
 *
 * Example:
 * call rtz_common_fnc_selectedEntities
 *
 * Public: No
 */

private _objects = SELECTED_OBJECTS;
private _groups = SELECTED_GROUPS;
if (_groups isEqualTo []) exitWith {_objects};

_objects = +_objects;   // never mutate the array a command handed back
{
    private _group = _x;    // ALIAS: the inner loop rebinds _x
    if (_group isEqualType grpNull) then {
        {
            if (alive _x) then {_objects pushBackUnique _x};
        } forEach units _group;
    };
} forEach _groups;

_objects
