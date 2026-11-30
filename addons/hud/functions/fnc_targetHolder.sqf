#include "script_component.hpp"
/*
 * Author: Maxim
 * The unit that holds a hull's target knowledge: the man himself on foot, the
 * gunner for a vehicle, failing that its effective commander (objNull if empty).
 *
 * Shared by FUNC(gatherTarget), which reads assignedTarget / targetKnowledge from
 * it, and the target stream's holder, which routes the gather to wherever it is
 * local. A vehicle can be local to one machine while its gunner's group belongs to
 * another, so the hull's own locality is not the right test.
 *
 * Arguments:
 * 0: Watched entity <OBJECT> (unused, part of the slice-entry shape)
 * 1: Its hull (vehicle of it) <OBJECT>
 *
 * Return Value:
 * Knowledge holder, or objNull <OBJECT>
 *
 * Example:
 * [_unit, vehicle _unit] call rtz_hud_fnc_targetHolder
 *
 * Public: No
 */

params ["", "_veh"];

if (_veh isKindOf "CAManBase") exitWith { _veh };
private _gunner = gunner _veh;
if (isNull _gunner) then { effectiveCommander _veh } else { _gunner }
