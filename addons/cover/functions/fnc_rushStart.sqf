#include "script_component.hpp"
/*
 * Author: Maxim
 * Sprints a soldier to his cover slot as a puppet, so he cannot stop to return fire on
 * the way. Runs where he is local, right after EFUNC(common,approach) has ordered the
 * walk, and only once FUNC(canRush) has judged the leg safe to run blind.
 *
 * A puppet has MOVE and ANIM off: he is carried by a looping sprint animation and
 * turned toward the slot by hand each frame (FUNC(rushTick)). Nothing in that can pick
 * a target, so he does not shoot back until FUNC(rushEnd) gives him his AI back on
 * arrival. This is Zeus Wargame's scripted move, cut down to one straight leg.
 *
 * approach stays the errand: its watcher notices the arrival, owns the timeout, the
 * toast and the token; this only changes how the man gets there. Its doMove has
 * already been issued and simply goes nowhere while MOVE is off. The token is read
 * HERE, after approach has stamped it, so a newer order on him ends the rush
 * (FUNC(rushTick)) — approach resolves a superseded order silently, and would
 * otherwise leave him a puppet under someone else's.
 *
 * Arguments:
 * 0: Soldier <OBJECT>
 * 1: Slot position, ASL <ARRAY>
 * 2: Sprint animation, from FUNC(canRush) <STRING>
 *
 * Return Value:
 * None
 *
 * Example:
 * [_unit, _posASL, _run] call rtz_cover_fnc_rushStart
 *
 * Public: No
 */

params ["_unit", "_pos", "_run"];

if (!local _unit || {!alive _unit}) exitWith {};

// Already rushing (a second cover order before the first arrived): take the old
// record down first, so its handler and its AI snapshot are not orphaned.
[_unit, false] call FUNC(rushEnd);

private _ai = [_unit checkAIFeature "MOVE", _unit checkAIFeature "ANIM"];
_unit disableAI "MOVE";
_unit disableAI "ANIM";

// Handler code captures no locals, so the animation it re-loops rides on the unit.
// It stops looping when that is cleared, but it is NOT the way out — FUNC(rushEnd)
// is, and is reached from the tick, the arrival and the failure alike. An event that
// is only likely to fire cannot own the only path back (Gotchas §1).
_unit setVariable [QGVAR(rushAnim), _run];

private _animEH = _unit addEventHandler ["AnimDone", {
    params ["_unit"];
    if (!local _unit) exitWith {};
    private _looping = _unit getVariable [QGVAR(rushAnim), ""];
    if (_looping isEqualTo "") exitWith {};
    _unit playMoveNow _looping;
}];

_unit setDir (_unit getDir ASLToAGL _pos);
_unit playMoveNow _run;

GVAR(rushing) pushBack [
    _unit, _pos, [_unit] call EFUNC(common,errandToken), _animEH, _ai,
    CBA_missionTime + RUSH_STUCK_TIME, _unit distance2D _pos
];

if (GVAR(rushPFH) == -1) then {
    GVAR(rushPFH) = [LINKFUNC(rushTick), 0] call CBA_fnc_addPerFrameHandler;
};
