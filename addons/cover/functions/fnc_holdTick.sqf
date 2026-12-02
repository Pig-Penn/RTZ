#include "script_component.hpp"
/*
 * Author: Maxim
 * HOLD_POLL per-frame handler on any machine holding soldiers in cover. Lets a squad
 * go when it is given new waypoints, and forgets men something else has taken over.
 *
 * Why a poll and not an event: the hold has to end when a curator moves the squad on,
 * and Zeus's own move order is the thing that does that. It arrives as new waypoints
 * on the group and nothing else, wherever the group is local. One handler per machine,
 * at 1 Hz, walking only the groups this machine holds — bounded by the groups it owns
 * and empty most of the time — and removed outright the moment the last hold ends.
 *
 * A man is dropped from his hold WITHOUT being touched when he is dead, mounted, gone
 * to another machine or another group, or another errand took him (his
 * EFUNC(common,errandToken) moved on). A man more than LEAVE_DISTANCE from his slot
 * is dropped too, with only his stance and watch handed back: something else moved
 * him, and dragging him back would fight it.
 * The squad's remaining men are released (FUNC(releaseUnits)) when its waypoints
 * change (FUNC(waypointsChanged)).
 *
 * Arguments:
 * 0: PFH arguments (unused) <ARRAY>
 * 1: PFH handle <NUMBER>
 *
 * Return Value:
 * None
 *
 * Example:
 * [rtz_cover_fnc_holdTick, 1] call CBA_fnc_addPerFrameHandler
 *
 * Public: No
 */

params ["", "_handle"];

for "_i" from (count GVAR(holds)) - 1 to 0 step -1 do {
    (GVAR(holds) select _i) params ["_group", "_mark", "_held"];

    _held = _held select {
        _x params ["_unit", "_slot", "_token"];

        private _ours = alive _unit
            && {local _unit}
            && {isNull objectParent _unit}
            && {group _unit isEqualTo _group}
            && {([_unit] call EFUNC(common,errandToken)) == _token};

        // Still ours but off his slot: LAMBS or a plain doMove has him. The stance
        // and watch this component set would otherwise stay locked on him for the
        // rest of the mission, so those are handed back — but no doFollow, which
        // would cut across whatever is moving him.
        if (_ours && {(_unit distance2D _slot) >= LEAVE_DISTANCE}) then {
            _unit doWatch objNull;
            _unit setUnitPos "AUTO";
            _ours = false;
        };

        _ours
    };

    if (_held isEqualTo [] || {isNull _group}) then {
        GVAR(holds) deleteAt _i;
        continue;
    };

    if ([_group, _mark] call FUNC(waypointsChanged)) then {
        [_held apply {_x select 0}] call FUNC(releaseUnits);
        GVAR(holds) deleteAt _i;
        continue;
    };

    (GVAR(holds) select _i) set [HOLD_UNITS, _held];
};

if (GVAR(holds) isEqualTo []) then {
    [_handle] call CBA_fnc_removePerFrameHandler;
    GVAR(holdPFH) = -1;
};
