#include "script_component.hpp"
/*
 * Author: Maxim
 * Snapshots a group's waypoints so a later new order can be told apart from the group
 * simply working through the orders it already had. Compared by
 * FUNC(waypointsChanged).
 *
 * The mark is the position of EVERY waypoint, in order. Completing a waypoint changes
 * none of them — completed waypoints stay in the list — whereas adding, deleting or
 * replacing one changes the list, even a one-for-one replacement after the group has
 * run out of waypoints. A mark of the current waypoint alone was blind in exactly that
 * case: at rest, past the last waypoint, a curator's move that swapped one waypoint
 * for another left nothing to compare.
 *
 * Groups carry a handful of waypoints, so this stays cheap at HOLD_POLL.
 *
 * Arguments:
 * 0: Group <GROUP>
 *
 * Return Value:
 * Waypoint positions <ARRAY>
 *
 * Example:
 * [group _unit] call rtz_cover_fnc_waypointMark
 *
 * Public: No
 */

params ["_group"];

(waypoints _group) apply {waypointPosition _x}
