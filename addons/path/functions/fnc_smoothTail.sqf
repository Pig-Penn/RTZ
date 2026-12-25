#include "script_component.hpp"
/*
 * Author: Maxim
 * Removes the hook a traced path leaves when the cursor doubles back: if the
 * position about to be appended comes back to a point the path has already
 * passed, that point and everything after it is detour and is dropped.
 *
 * "Comes back to" means closer to that point than the path's own next point was
 * (capped at the profile's sampling distance). That is a turn of more than about
 * 120 degrees in one step, so a curve, a corner or a wide hairpin is kept.
 * Dragging back along the line takes it up again, one point at a time.
 *
 * Line of sight alone must never decide this. It did once, and over open ground
 * every earlier point can see the new one, so each append dropped the whole
 * curve and any path came out as a straight line.
 *
 * Points on a straight run are left alone; FUNC(reducePath) thins them at commit.
 *
 * The scan runs from the OLDEST candidate forward and stops at the first hit,
 * because that is the one that cuts the most.
 *
 * Arguments:
 * 0: Path record, mutated in place <ARRAY>
 * 1: Position about to be appended, ASL <ARRAY>
 * 2: Drawing profile for the path's kind <ARRAY>
 *
 * Return Value:
 * Points were dropped <BOOL>
 *
 * Example:
 * [_path, _target, _profile] call rtz_path_fnc_smoothTail
 *
 * Public: No
 */

params ["_path", "_target", "_profile"];

private _steps = _profile select PROF_SMOOTH_STEPS;
if (_steps <= 0) exitWith {false};

private _points = _path select PATH_POINTS;
private _count = count _points;

// Nothing to double back over until there are two points
if (_count < 2) exitWith {false};

private _hull = _path select PATH_HULL;
private _spacing = _profile select PROF_SPACING;
private _lift = [0, 0, _profile select PROF_CLEAR_HEIGHT];
private _liftedTarget = _target vectorAdd _lift;
private _lodNear = _profile select PROF_LOD_NEAR;
private _lodFar = _profile select PROF_LOD_FAR;

// The last point is the current head, which the caller has already measured the
// target against, so the scan stops before it.
private _i = (_count - _steps) max 0;
private _cut = false;

while {!_cut && {_i < _count - 1}} do {
    private _point = _points select _i;

    // The stride out of this point, not the sampling distance alone: a climb is
    // drawn in much shorter steps than a traverse, and would otherwise read as
    // the path coming back on itself.
    private _reach = _spacing min (_point distance (_points select (_i + 1)));

    // The target takes this point's place, so the leg that has to be clear is
    // the one from the point before it. The first point has none and stays.
    private _keep = (_i - 1) max 0;

    // Distance first: the ray is only cast for a point the trace came back to
    _cut = _point distance _target < _reach && {(lineIntersectsSurfaces [
        (_points select _keep) vectorAdd _lift,
        _liftedTarget,
        _hull,
        objNull,
        true,
        1,
        _lodNear,
        _lodFar,
        true
    ]) isEqualTo []};

    if (_cut) then {
        // Keep 0.._keep, drop the detour after it, and with it any facing span
        // that started inside the detour
        _points resize (_keep + 1);
        _path set [PATH_HEAD, _points select _keep];
        _path set [PATH_FACING, (_path select PATH_FACING) select {(_x select 0) <= _keep}];
    };

    _i = _i + 1;
};

_cut
