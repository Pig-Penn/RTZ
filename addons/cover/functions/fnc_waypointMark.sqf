#include "script_component.hpp"
/*
 * Author: Maxim
 * Snapshots a group's waypoints so a later new order can be told apart from the group
 * simply working through the orders it already had. Compared by
 * FUNC(waypointsChanged).
 *
 * Holds the CURRENT waypoint's index and position plus the waypoint count, rather than
 * the current index alone: a group completing a waypoint advances that index without
 * anyone ordering anything, and a hold that ended on it would let a squad walk out of
 * cover the moment its leader reached the spot it was already heading for.
 *
 * Arguments:
 * 0: Group <GROUP>
 *
 * Return Value:
 * [index, position, count] <ARRAY>
 *
 * Example:
 * [group _unit] call rtz_cover_fnc_waypointMark
 *
 * Public: No
 */

params ["_group"];

private _index = currentWaypoint _group;

[_index, waypointPosition [_group, _index], count waypoints _group]
