#include "script_component.hpp"
/*
 * Author: Maxim
 * Keeps Discipline matched to squad membership on this machine, every
 * DISCIPLINE_SWEEP_INTERVAL seconds, and only while there is something to watch.
 *
 * Discipline is a squad order, but disableAI is per man, so membership
 * changes would otherwise leak: a man who joins a Disciplined squad later
 * would run his own AI, and a man who leaves would carry it into a squad that
 * never asked for it.
 *
 * A poll rather than the group "UnitJoined" / "UnitLeft" handlers. Those attach
 * where the group is local and would have to be rebuilt on every machine that
 * gains the group; the poll needs none of that bookkeeping, and its cost is a
 * few variable reads per Disciplined squad.
 *
 *   Leavers: a man whose group is no longer the one he was turned on in. He is
 *   released WITHOUT the group-level LAMBS claim, which belongs to the squad he
 *   left. Membership is read only from this machine's own record, never from a
 *   public marker, so a release racing a toggle cannot misfire.
 *
 *   Joiners: local, eligible men in a squad this machine has turned men on in,
 *   while the squad's public QGVAR(groupOn) marker says it is still Disciplined. That marker only ever ADDS men, so a late-arriving marker costs at
 *   most one interval.
 *
 *   Stances: a man whose applied stance differs from his squad's order is
 *   re-applied (the order's marker can reach a remote owner after the event, and
 *   this is also how a stance ended on another machine reaches this one). A held
 *   man is kept at his post:
 *     - new waypoints on his squad end the stance for the whole squad (the group
 *       marker is cleared, so the other owners follow on their next pass);
 *     - an RTZ errand that took him (EFUNC(common,errandToken) moved on) drops his
 *       post without touching him, as rtz_cover's hold does: the errand owns him,
 *       and dragging him back would cancel it. He stays Disciplined;
 *     - past his stance's limit he is walked back (doMove) and stopped again on
 *       arrival (unitReady). Defensive's limit is the leash in COMBAT and the slack
 *       once the fight is over, which is what "returns to its post" means;
 *     - otherwise doStop is re-asserted if something lifted it (errand clean-up,
 *       rtz_cover and rtz_path all doFollow). Men in vehicles only get that, since
 *       a crewman cannot be walked anywhere.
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

// ── Stances ──────────────────────────────────────────────────────────────────
private _reconcile = [];
private _ended = [];
{
    _y params ["_unit", "_grp", "_stance", "_post", "_token", "_mark", "_returning"];
    if (group _unit isNotEqualTo _grp) then { continue };

    if ((_grp getVariable [QGVAR(stance), STANCE_NONE]) != _stance) then {
        _reconcile pushBack _unit;
        continue;
    };
    if (_stance == STANCE_NONE || { _post isEqualTo [] } || { _grp in _ended }) then { continue };

    if (WAYPOINT_MARK(_grp) isNotEqualTo _mark) then {
        _ended pushBack _grp;
        continue;
    };

    if (([_unit] call EFUNC(common,errandToken)) != _token) then {
        _y set [REC_POST, []];
        continue;
    };

    if (!isNull objectParent _unit) then {
        if (!stopped _unit) then { doStop _unit };
        continue;
    };

    if (_returning) then {
        if (unitReady _unit) then {
            doStop _unit;
            _y set [REC_RETURNING, false];
        };
        continue;
    };

    private _limit = if (_stance == STANCE_HOLD) then {
        HOLD_SLACK
    } else {
        [DEFENSIVE_SLACK, DEFENSIVE_LEASH] select (behaviour _unit == "COMBAT")
    };

    // 2D, against the ASL post: an object-to-array `distance` would not read the
    // array as ASL (rtz_cover's FUNC(settleCover) makes the same point).
    if ((_unit distance2D _post) > _limit) then {
        _unit doMove (ASLToAGL _post);
        _y set [REC_RETURNING, true];
    } else {
        if (!stopped _unit) then { doStop _unit };
    };
} forEach GVAR(units);

if (_ended isNotEqualTo []) then {
    {
        _x setVariable [QGVAR(stance), nil, true];
    } forEach _ended;
    {
        _y params ["_unit", "_grp"];
        if (_grp in _ended) then { _reconcile pushBackUnique _unit };
    } forEach GVAR(units);
};

// Reads each squad's (now current) marker.
if (_reconcile isNotEqualTo []) then {
    [_reconcile, true] call FUNC(apply);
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
