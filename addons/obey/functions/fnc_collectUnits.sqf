#include "script_component.hpp"
/*
 * Author: Maxim
 * Resolves a Zeus selection to the AI men Tight Control acts on. The order is
 * per SQUAD: a selected man or vehicle contributes every member of its group(s),
 * and a group picked in the tree contributes itself. Vehicle crews are included,
 * so a driver does not peel off to chase (whether gunners still get targets with
 * TARGET off is on the docs/Testing.md checklist).
 *
 * Dropped: players, the dead, and captives. A surrendered man is held by
 * rtz_captive's own disableAI set, and releasing Tight Control on him would
 * re-enable TARGET under it.
 *
 * Shared by the context action's condition, statement and modifier and by the
 * keybind, so all four always agree on the set.
 *
 * Arguments:
 * 0: Selected objects (hovered entity may be included; objNull is ignored) <ARRAY>
 * 1: Selected groups <ARRAY> (default: [])
 *
 * Return Value:
 * Unique AI units <ARRAY>
 *
 * Example:
 * [_objects + [_hoveredEntity], _groups] call rtz_obey_fnc_collectUnits
 *
 * Public: No
 */

params ["_objects", ["_groups", []]];

private _grps = [_objects] call EFUNC(common,collectSquads);
{
    if (_x isEqualType grpNull && { !isNull _x }) then { _grps pushBackUnique _x };
} forEach _groups;

private _units = [];
{
    {
        if (alive _x && { !isPlayer _x } && { !captive _x }) then { _units pushBackUnique _x };
    } forEach units _x;
} forEach _grps;

_units
