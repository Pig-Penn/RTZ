#include "script_component.hpp"
/*
 * Author: Maxim
 * The unit that owns a hull's path: a man on foot is his own pilot, a vehicle
 * paths through its effective commander (objNull for an empty vehicle).
 *
 * Shared by FUNC(gatherDestination), which reads expectedDestination from it, and
 * the destination stream's holder, which routes the gather to wherever it is local.
 *
 * Arguments:
 * 0: Watched entity <OBJECT> (unused, part of the slice-entry shape)
 * 1: Its hull (vehicle of it) <OBJECT>
 *
 * Return Value:
 * Path unit, or objNull <OBJECT>
 *
 * Example:
 * [_unit, vehicle _unit] call rtz_hud_fnc_pathHolder
 *
 * Public: No
 */

params ["", "_veh"];

if (_veh isKindOf "CAManBase") then { _veh } else { effectiveCommander _veh }
