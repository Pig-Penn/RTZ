#include "script_component.hpp"
/*
 * Author: Maxim
 * Takes a soldier out of the rush, if he is in one: removes the re-loop handler,
 * restores MOVE and ANIM to what they were, and brings him out of the sprint.
 * Idempotent — called from the arrival, the failure, the tick and a repeat order, and
 * a no-op for a man who is not rushing.
 *
 * Safe on a man who has died, been deleted or moved machine, because that is exactly
 * when it matters most that it runs. The handler is removed on THIS machine, which
 * installed it; AI and animation are only written while he is still local, so the old
 * owner never drives a new owner's soldier (rtz_path's FUNC(setPuppet) makes the same
 * split). MOVE and ANIM go back to their captured values, never simply on.
 *
 * Arguments:
 * 0: Soldier <OBJECT>
 * 1: Stop in place — play the standing animation rather than leave him mid-stride.
 *    True on arrival; false where his own AI or a doMove is about to take over and
 *    picks its own animation <BOOL> (default: true)
 *
 * Return Value:
 * He was rushing <BOOL>
 *
 * Example:
 * [_unit] call rtz_cover_fnc_rushEnd
 *
 * Public: No
 */

params ["_unit", ["_stop", true]];

private _index = GVAR(rushing) findIf {(_x select RUSH_UNIT) isEqualTo _unit};

if (_index == -1) exitWith {false};

(GVAR(rushing) deleteAt _index) params ["", "", "", "_animEH", "_ai"];

if (isNull _unit) exitWith {true};

_unit removeEventHandler ["AnimDone", _animEH];
_unit setVariable [QGVAR(rushAnim), nil];

if (local _unit) then {
    _ai params ["_move", "_animate"];
    if (_move) then {_unit enableAI "MOVE"} else {_unit disableAI "MOVE"};
    if (_animate) then {_unit enableAI "ANIM"} else {_unit disableAI "ANIM"};

    // Stopping: blend into the standing pose, or where his set has none, hand the pose
    // back to the engine outright. Not stopping: nothing at all — with the loop
    // variable cleared the current stride simply finishes and his own AI picks the
    // next animation, which is smoother than any reset written here.
    if (_stop && {alive _unit} && {!isPlayer _unit}) then {
        private _halt = ([_unit] call FUNC(rushAnim)) param [1, ""];

        if (_halt isNotEqualTo "") then {
            _unit playMoveNow _halt;
        } else {
            _unit switchMove "";
        };
    };
};

true
