#include "script_component.hpp"
/*
 * Author: Maxim
 * QGVAR(take) handler: walks one soldier to his cover slot. Runs on every machine the
 * event reaches, and acts only where the soldier is local.
 *
 * The walk is EFUNC(common,approach), one errand per soldier with himself as the lead,
 * so each one arrives, times out or is superseded on his own. approach forces a LAMBS
 * move and a standing stance for the run, which is the right way to get into cover.
 *
 * The group's waypoints are marked HERE, at the order, rather than on arrival: a
 * curator who moves the squad on while it is still running for cover has already
 * cancelled the hold, and a mark taken on arrival would have missed that.
 *
 * Where the leg allows it (FUNC(canRush)) the soldier is then sprinted there as a
 * puppet (FUNC(rushStart)), so he cannot stop to return fire on the way; otherwise
 * approach's own doMove walks him.
 *
 * onFail is FUNC(failCover): end any rush, then common's clearErrand, which puts the
 * soldier back in formation. clearErrand is NOT the arrival hook: its doFollow and
 * stance reset would undo the hold.
 *
 * Arguments:
 * 0: Soldier <OBJECT>
 * 1: Slot position, ASL <ARRAY>
 * 2: Facing, degrees <NUMBER>
 * 3: Stance, setUnitPos value <STRING>
 * 4: Curator to toast on timeout, objNull for none <OBJECT>
 *
 * Return Value:
 * None
 *
 * Example:
 * [_unit, _posASL, 90, "MIDDLE", player] call rtz_cover_fnc_takeCover
 *
 * Public: No
 */

params ["_unit", "_pos", "_dir", "_stance", "_curator"];

if (!local _unit || {!IS_COVER_UNIT(_unit)}) exitWith {};

private _mark = [group _unit] call FUNC(waypointMark);

// The ordinary walk. A sprint is the same errand held to the tighter RUSH_ARRIVE, and
// keeps this one to fall back on if it sticks (FUNC(rushTick)).
private _walk = [
    [_unit], ASLToAGL _pos, ARRIVE_DISTANCE, GVAR(timeout),
    LINKFUNC(settleCover), LINKFUNC(failCover),
    [_unit, _pos, _dir, _stance, _mark],
    true, _curator, [LLSTRING(MsgTimeout), ""] select (isNull _curator)
];

private _run = [_unit, _pos] call FUNC(canRush);

if (_run isEqualTo "") exitWith {
    _walk call EFUNC(common,approach);
};

private _sprint = +_walk;
_sprint set [2, RUSH_ARRIVE];
_sprint call EFUNC(common,approach);

// After approach, which stamps the errand token the rush snapshots.
[_unit, _pos, _run, _walk] call FUNC(rushStart);
