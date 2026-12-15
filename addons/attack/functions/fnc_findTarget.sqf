#include "script_component.hpp"
/*
 * Author: Maxim
 * Finds the live enemy nearest to the given position that any of the groups
 * is hostile to. The target does not have to be Zeus editable since it is
 * looked up by position, not from the curator selection.
 *
 * Arguments:
 * 0: Position ASL <ARRAY>
 * 1: Groups <ARRAY>
 *
 * Return Value:
 * Target, objNull if there is none <OBJECT>
 *
 * Example:
 * [_position, _groups] call rtz_attack_fnc_findTarget
 *
 * Public: No
 */

params ["_position", "_groups"];

private _pos = ASLToAGL _position;

// Mounted crews are represented by their vehicle
private _target = objNull;
private _minDistance = 1e10;

{
    private _candidate = _x;
    private _side = side _candidate;

    // Never a hidden or frozen entity: rtz_control's Squad Hide parks a squad with
    // hideObjectGlobal and simulation off, and nearEntities still returns it
    // (rtz_repair's findVehicle filters the same way). Without this the cursor tint
    // gave away a hidden enemy squad's position, and confirming sent a reveal and
    // a DESTROY waypoint at men who cannot be seen or fight back.
    if (
        alive _candidate
        && {!isObjectHidden _candidate}
        && {simulationEnabled _candidate}
        && {_groups findIf {side _x getFriend _side < HOSTILE_THRESHOLD} != -1}
    ) then {
        private _distance = _candidate distance2D _pos;

        if (_distance < _minDistance) then {
            _minDistance = _distance;
            _target = _candidate;
        };
    };
} forEach (_pos nearEntities [["CAManBase", "LandVehicle", "Air", "Ship"], SEARCH_RADIUS]);

_target
