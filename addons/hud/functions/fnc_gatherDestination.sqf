#include "script_component.hpp"
/*
 * Author: Maxim
 * Destination-stream gatherer: turns one watched entity and its hull into a
 * snapshot entry, or [] when there is nothing worth drawing. Runs wherever the
 * path unit (FUNC(pathHolder)) is local: on the server via EFUNC(core,streamServer),
 * or on the owning curator's machine via EFUNC(core,streamOwner).
 *
 * The entry carries the WATCHED entity, not the hull — that is what the client
 * matches its selection against — and the raw planningMode string, which the
 * client localises once per snapshot.
 *
 * Arguments:
 * 0: Watched entity <OBJECT>
 * 1: Its hull (vehicle of it) <OBJECT>
 *
 * Return Value:
 * [unit, destination, planningMode, forceReplan] or [] <ARRAY>
 *
 * Example:
 * [_unit, vehicle _unit] call rtz_hud_fnc_gatherDestination
 *
 * Public: No
 */

params ["_unit", "_veh"];

// Only whoever steers owns a path (an empty vehicle has nobody, so it drops out).
// Player judgement isn't AI state, and expectedDestination is only meaningful where
// the path unit is local — the stream routes the gather there, and this guard holds
// if ownership moved since.
private _pathUnit = _this call FUNC(pathHolder);
if (isNull _pathUnit || {isPlayer _pathUnit} || {!local _pathUnit}) exitWith { [] };

(expectedDestination _pathUnit) params ["_dest", "_mode", "_forceReplan"];
if (_dest isEqualTo [0, 0, 0]) exitWith { [] };                 // no plan at all

private _dist = _veh distance _dest;
if (_dist < ARRIVE_RADIUS) exitWith { [] };                     // idle / arrived
if (_dist > KNOWLEDGE_MAX_DIST) exitWith { [] };

[_unit, _dest, _mode, _forceReplan]
