#include "script_component.hpp"
/*
 * Author: Maxim
 * Keeps Tight Control matched to squad membership on this machine, every
 * OBEY_SWEEP_INTERVAL seconds, and only while there is something to watch.
 *
 * Tight Control is a squad order, but disableAI is per man, so membership
 * changes would otherwise leak: a man who joins a Tight Control squad later
 * would run his own AI, and a man who leaves would carry it into a squad that
 * never asked for it.
 *
 * A poll rather than the group "UnitJoined" / "UnitLeft" handlers. Those attach
 * where the group is local and would have to be rebuilt on every machine that
 * gains the group; the poll needs none of that bookkeeping, and its cost is a
 * few variable reads per Tight Control squad.
 *
 *   Leavers: a man whose group is no longer the one he was turned on in. He is
 *   released WITHOUT the group-level LAMBS claim, which belongs to the squad he
 *   left. Membership is read only from this machine's own record, never from a
 *   public marker, so a release racing a toggle cannot misfire.
 *
 *   Joiners: local, eligible men in a squad this machine has turned men on in,
 *   while the squad's public QGVAR(groupOn) marker says it is still under Tight
 *   Control. That marker only ever ADDS men, so a late-arriving marker costs at
 *   most one interval.
 *
 * Also prunes the dead, the deleted, the transferred (the new owner's "Local"
 * handler re-applies there) and the released. Removes itself when both records
 * are empty.
 *
 * Arguments:
 * 0: PFH args (unused) <ARRAY>
 * 1: PFH id <NUMBER>
 *
 * Return Value:
 * None
 *
 * Example:
 * Registered by FUNC(startSweep)
 *
 * Public: No
 */

params ["", "_pfhId"];

// ── Leavers, and pruning ─────────────────────────────────────────────────────
private _leavers = [];
{
    _y params ["_unit", "_grp"];
    if (
        isNull _unit
        || { !alive _unit }
        || { !local _unit }
        || { !(_unit getVariable [QGVAR(on), false]) }
    ) then {
        GVAR(units) deleteAt _x;
        continue;
    };
    if (group _unit isNotEqualTo _grp) then { _leavers pushBack _unit };
} forEach +GVAR(units);

// FUNC(apply) drops each from GVAR(units) as it releases him.
if (_leavers isNotEqualTo []) then {
    [_leavers, false, false, false] call FUNC(apply);
};

// ── Joiners ──────────────────────────────────────────────────────────────────
GVAR(groups) = GVAR(groups) select {
    !isNull _x && { _x getVariable [QGVAR(groupOn), false] } && { units _x isNotEqualTo [] }
};
{
    private _join = (units _x) select {
        local _x
        && { alive _x }
        && { !isPlayer _x }
        && { !captive _x }
        && { !(_x getVariable [QGVAR(on), false]) }
    };
    if (_join isNotEqualTo []) then {
        [_join, true] call FUNC(apply);
    };
} forEach GVAR(groups);

if (count GVAR(units) == 0 && { GVAR(groups) isEqualTo [] }) then {
    [_pfhId] call CBA_fnc_removePerFrameHandler;
    GVAR(sweepPFH) = -1;
};
