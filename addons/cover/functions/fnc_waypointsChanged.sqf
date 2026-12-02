#include "script_component.hpp"
/*
 * Author: Maxim
 * Whether a group has been given new waypoints since FUNC(waypointMark) took a mark:
 * any waypoint added, removed, replaced or moved. Completing one does not count — see
 * FUNC(waypointMark).
 *
 * Arguments:
 * 0: Group <GROUP>
 * 1: Mark from FUNC(waypointMark) <ARRAY>
 *
 * Return Value:
 * New orders since the mark <BOOL>
 *
 * Example:
 * [_group, _mark] call rtz_cover_fnc_waypointsChanged
 *
 * Public: No
 */

params ["_group", "_mark"];

([_group] call FUNC(waypointMark)) isNotEqualTo _mark
