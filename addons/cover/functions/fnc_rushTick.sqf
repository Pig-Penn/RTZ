#include "script_component.hpp"
/*
 * Author: Maxim
 * Per-frame handler steering every soldier this machine is sprinting to cover. Runs
 * only while someone is rushing — a few seconds per order — and removes itself when
 * the last one stops.
 *
 * Each frame: turn the hull toward the slot, at most RUSH_TURN degrees. Arrival is not
 * decided here; EFUNC(common,approach) is watching for it and calls
 * FUNC(settleCover), which ends the rush. This tick ends a rush only for the reasons
 * approach cannot see or does not act on:
 * - the soldier is dead, deleted, mounted, taken over by a player, or no longer
 *   local (his animation and AI are no longer this machine's to drive);
 * - a newer order superseded the cover order — approach drops a superseded errand
 *   silently, which would leave him a puppet under the new order;
 * - he stopped making progress (RUSH_STUCK_GAIN over RUSH_STUCK_TIME, plus
 *   RUSH_RISE_TIME on the first check for a man who started prone): something the
 *   line test missed is in the way. The cover order is re-issued as the ordinary walk
 *   — a doMove held to ARRIVE_DISTANCE, with its own timeout — which supersedes the
 *   sprint's errand. A bare doMove under the sprint's errand would still be held to
 *   the sprint's RUSH_ARRIVE, which a doMove near a wall often stops short of, and
 *   the man would time out and be sent back to his squad.
 *
 * Arguments:
 * 0: PFH arguments (unused) <ARRAY>
 * 1: PFH handle <NUMBER>
 *
 * Return Value:
 * None
 *
 * Example:
 * [rtz_cover_fnc_rushTick, 0] call CBA_fnc_addPerFrameHandler
 *
 * Public: No
 */

params ["", "_handle"];

private _now = CBA_missionTime;

// Walked backwards: FUNC(rushEnd) deletes from this array.
for "_i" from (count GVAR(rushing)) - 1 to 0 step -1 do {
    private _record = GVAR(rushing) select _i;
    _record params ["_unit", "_pos", "_token", "", "", "_checkAt", "_lastDist", "_walk"];

    if (isNull _unit
        || {!alive _unit}
        || {!local _unit}
        || {isPlayer _unit}
        || {!isNull objectParent _unit}
        || {([_unit] call EFUNC(common,errandToken)) != _token}
    ) then {
        [_unit, false] call FUNC(rushEnd);
        continue;
    };

    private _dist = _unit distance2D _pos;

    if (_now >= _checkAt) then {
        if (_lastDist - _dist < RUSH_STUCK_GAIN) then {
            [_unit, false] call FUNC(rushEnd);
            _walk call EFUNC(common,approach);
            continue;
        };

        _record set [RUSH_CHECKAT, _now + RUSH_STUCK_TIME];
        _record set [RUSH_LASTDIST, _dist];
    };

    // Shortest signed turn to the slot, clamped. Clamped so a man who overshoots by a
    // stride swings round rather than snapping 180 degrees in one frame.
    private _dir = getDir _unit;
    private _turn = ((((_unit getDir ASLToAGL _pos) - _dir) + 540) % 360) - 180;
    _unit setDir (_dir + ((_turn max -RUSH_TURN) min RUSH_TURN));
};

if (GVAR(rushing) isEqualTo []) then {
    [_handle] call CBA_fnc_removePerFrameHandler;
    GVAR(rushPFH) = -1;
};
