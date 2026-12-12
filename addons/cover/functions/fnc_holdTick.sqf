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
 * A man let go while no newer errand has him gets his cover errand stamped ended
 * (EFUNC(common,errandEnded), as clearErrand stamps it), so rtz_discipline can take
 * up a stance the cover interrupted.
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

        if (_ours && {(_unit distance2D _slot) >= LEAVE_DISTANCE}) then {
            _ours = false;
        };

        // Leaving the hold for any reason hands back the stance and watch this
        // component set. setUnitPos is a hard lock that no errand's setUnitPosWeak
        // or clearErrand can override, and a doWatch survives doFollow, so without
        // this a man taken by another errand stays locked in his cover stance,
        // staring at the old watch point, for the rest of the mission. Neither
        // command cuts movement, and there is no doFollow here, so a newer order
        // keeps him. A newer cover hold on the same man replaces this entry in
        // FUNC(settleCover) before it can be dropped, so it is never undone here.
        if (!_ours && {alive _unit} && {local _unit} && {!isPlayer _unit}) then {
            _unit doWatch objNull;
            _unit setUnitPos "AUTO";

            // Let go with no newer errand (dragged off his slot, mounted): the cover
            // errand is over, so stamp it as EFUNC(common,clearErrand) would.
            // rtz_discipline resumes a stance the cover interrupted only on that
            // stamp. No clearErrand itself: its doFollow would fight the move.
            if (([_unit] call EFUNC(common,errandToken)) == _token) then {
                _unit setVariable [QEGVAR(common,errandEnded), _token, true];
            };
        };

        // The tag icon goes with the hold, from whichever machine notices — also a
        // dead man, or one gone to another machine. Only while it still names THIS
        // slot: a man who changed group and was ordered into cover there carries the
        // newer hold's slot, which this stale record must not wipe.
        if (!_ours && {!isNull _unit} && {(_unit getVariable [QGVAR(slot), []]) isEqualTo _slot}) then {
            _unit setVariable [QGVAR(slot), nil, true];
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
