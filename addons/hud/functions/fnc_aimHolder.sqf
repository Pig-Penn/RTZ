#include "script_component.hpp"
/*
 * Author: Maxim
 * The unit whose machine the aim stream's gather should run on: the man himself on
 * foot, a vehicle's effective commander otherwise (objNull for an empty hull).
 *
 * Only the vehicle half matters. A turret's selected weapon is locality-bound
 * (`currentWeaponTurret` is read only where the vehicle is local, as
 * FUNC(gatherVehicleInfo) does), and a vehicle is local where its effective
 * commander is, so routing on him puts the gather where that read answers. A man's
 * weapon is argument-global, but routing him to his own machine costs nothing and
 * keeps one rule for both.
 *
 * Arguments:
 * 0: Watched entity <OBJECT> (unused, part of the slice-entry shape)
 * 1: Its hull (vehicle of it) <OBJECT>
 *
 * Return Value:
 * Gather holder, or objNull <OBJECT>
 *
 * Example:
 * [_unit, vehicle _unit] call rtz_hud_fnc_aimHolder
 *
 * Public: No
 */

params ["", "_veh"];

if (_veh isKindOf "CAManBase") exitWith { _veh };
effectiveCommander _veh
