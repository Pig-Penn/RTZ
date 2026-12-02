#include "script_component.hpp"
/*
 * Author: Maxim
 * Whether a soldier can be sprinted to his cover slot as a puppet (FUNC(rushStart)),
 * and on what animation. Decided BEFORE the walk is ordered, because the answer also
 * sets how close EFUNC(common,approach) waits for him to get (RUSH_ARRIVE for a rush,
 * ARRIVE_DISTANCE for a doMove).
 *
 * A puppet cannot see a wall in front of it, so a rush is offered only when the leg is
 * safe to run blind:
 * - the feature is on (GVAR(rush));
 * - within RUSH_MAX;
 * - a clear straight line at knee and chest height, terrain included — the test
 *   Wargame makes before its own scripted move (jac_fnc_linePath);
 * - legs that can sprint;
 * - a sprint animation for the weapon in hand (FUNC(rushAnim)).
 * A refusal costs only the sprint: he walks the ordinary doMove instead.
 *
 * Arguments:
 * 0: Soldier <OBJECT>
 * 1: Slot position, ASL <ARRAY>
 *
 * Return Value:
 * Sprint animation, or "" when he should walk <STRING>
 *
 * Example:
 * [_unit, _posASL] call rtz_cover_fnc_canRush
 *
 * Public: No
 */

params ["_unit", "_pos"];

if (!GVAR(rush) || {(_unit distance2D _pos) > RUSH_MAX}) exitWith {""};

if (isForcedWalk _unit || {(_unit getHit "legs") > 0.5}) exitWith {""};

private _from = getPosASL _unit;

// Men do not block the line: a squadmate standing between a soldier and his slot is
// the normal case when a whole squad is sent at once, and running men pass each other.
// The first in-engine run had one man in three refused his sprint for exactly this.
// Up to RUSH_LINE_HITS hits are read so the man in the way does not hide a wall
// behind him.
private _blocked = RUSH_LINE_HEIGHTS findIf {
    private _lift = [0, 0, _x];
    private _hits = lineIntersectsSurfaces [_from vectorAdd _lift, _pos vectorAdd _lift, _unit, objNull, true, RUSH_LINE_HITS, "GEOM", "NONE"];
    _hits findIf {
        private _obj = _x select 2;
        isNull _obj || {!(_obj isKindOf "CAManBase")}
    } != -1
};

if (_blocked != -1) exitWith {""};

([_unit] call FUNC(rushAnim)) param [0, ""]
