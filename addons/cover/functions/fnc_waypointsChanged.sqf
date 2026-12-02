#include "script_component.hpp"
/*
 * Author: Maxim
 * Whether a group has been given new waypoints since FUNC(waypointMark) took a mark.
 *
 * A curator's move adds a waypoint (count changes) or replaces the group's waypoints
 * (the one at the marked index is gone or has moved). Completing a waypoint does
 * neither — the marked waypoint is still there, where it was — so it does not count.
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
_mark params ["_index", "_position", "_count"];

private _now = count waypoints _group;

_now != _count
|| {_now > _index && {((waypointPosition [_group, _index]) distance _position) > WP_MOVED}}
