#include "script_component.hpp"
/*
 * Author: Maxim
 * Keeps Discipline matched to squad membership, and the stance posts held, on
 * this machine, only while there is something to watch. Runs every
 * DISCIPLINE_SWEEP_INTERVAL seconds; joiners are looked for on every
 * DISCIPLINE_MEMBERSHIP_PASSES-th pass only.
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
 *   while the squad's public QGVAR(groupOn) marker says it is still
 *   Disciplined. That marker only ever ADDS men, so a late-arriving marker costs
 *   at most one membership pass.
 *
 *   Stances: a man whose applied stance differs from his squad's order is
 *   re-applied (the order's marker can reach a remote owner after the event, and
 *   this is also how a stance ended on another machine reaches this one). A held
 *   man is kept at his post. Captives are skipped: rtz_captive's hold owns them,
 *   and a re-apply could enable TARGET under it (stand-down re-applies anyway).
 *     - new waypoints on his squad end the stance for the whole squad (the group
 *       marker is cleared, so the other owners follow on their next pass). Zeus
 *       moves and rtz_attack both arrive as waypoints;
 *     - an order that moves him without waypoints drops his post without touching
 *       him, as rtz_cover's hold does: the order owns him, and dragging him back
 *       would cancel it. He stays Disciplined. Those are an RTZ errand
 *       (EFUNC(common,errandToken) moved on) and an rtz_path follow (a soft read
 *       of that component's local rtz_path_active). Once it is over he takes the
 *       stance up again: after an errand (EFUNC(common,clearErrand) stamped the
 *       latest token as ended) he walks back to the post he left; after a path, or
 *       a jump of TELEPORT_JUMP while he was away (a curator's drag cuts dig and
 *       loot short), he is re-posted where he stands. A man still in a Take Cover
 *       hold has not ended his errand, so he stays where the cover put him; a hold
 *       that lets him go stamps its errand ended (rtz_cover's FUNC(holdTick)), and
 *       he is re-posted where he stands, as after a path;
 *     - a jump of TELEPORT_JUMP since the last pass (Zeus drag, rtz_place) means
 *       the curator put him there: he is re-posted where he stands;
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

GVAR(sweepPass) = GVAR(sweepPass) + 1;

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
private _marks = [];     // [group, mark] pairs: one waypoint read per squad per pass
private _paths = missionNamespace getVariable [QEGVAR(path,active), []];
{
    _y params ["_unit", "_grp", "_stance", "_post", "_token", "_mark", "_returning", "_last"];
    if (group _unit isNotEqualTo _grp || { captive _unit }) then { continue };

    if ((_grp getVariable [QGVAR(stance), STANCE_NONE]) != _stance) then {
        _reconcile pushBack _unit;
        continue;
    };
    private _resume = _y param [REC_RESUME, []];
    // A man off his post still counts towards the mark: if every man of the squad
    // were away on errands, a Zeus move would otherwise go unseen and they would
    // walk back to posts the curator had moved them on from.
    if (
        _stance == STANCE_NONE
        || { _post isEqualTo [] && { _resume isEqualTo [] } }
        || { _grp in _ended }
    ) then { continue };

    private _markIdx = _marks findIf { (_x select 0) isEqualTo _grp };
    private _markNow = if (_markIdx == -1) then {
        private _m = WAYPOINT_MARK(_grp);
        _marks pushBack [_grp, _m];
        _m
    } else {
        (_marks select _markIdx) select 1
    };
    if (_markNow isNotEqualTo _mark) then {
        _ended pushBack _grp;
        continue;
    };

    private _tokenNow = [_unit] call EFUNC(common,errandToken);
    private _onPath = (_paths findIf { (_x select 0) isEqualTo _unit }) != -1;

    // Away on another order: take the stance up again once it is over. Over means
    // off any path, and either no errand since he left (a path alone) or the latest
    // one ended (stamped public by EFUNC(common,clearErrand) where he is local).
    if (_post isEqualTo []) then {
        // A path or a curator's drag while he is away decides where he holds, not
        // the post he left: an errand cut short by the move (dig and loot abort on
        // distance) must not walk him back over it. Sticky, so the drag is still
        // known on the pass the errand's end is stamped.
        // A Take Cover slot counts the same way (rtz_cover's public slot, a soft read):
        // cover's hold lets him go when a curator drags him off it, by any distance,
        // and then he holds where he was put — not back on the post he had before the
        // cover order. The slot is cleared in the same step that stamps his errand
        // ended, so it is caught here, on the passes he spends in cover.
        private _here = getPosASL _unit;
        if (
            _onPath
            || { (_here distance2D _last) > TELEPORT_JUMP }
            || { (_unit getVariable [QEGVAR(cover,slot), []]) isNotEqualTo [] }
        ) then {
            _resume set [0, RESUME_PATH];
        };
        _y set [REC_LAST, _here];
        if (_onPath) then { continue };
        if (_tokenNow != _token && { (_unit getVariable [QEGVAR(common,errandEnded), -1]) != _tokenNow }) then { continue };

        _resume params ["_kind", "_left"];
        _y set [REC_TOKEN, _tokenNow];
        _y set [REC_RESUME, []];
        _y set [REC_RETURNING, false];
        if (_kind == RESUME_PATH || { !isNull objectParent _unit }) then {
            // Where the path left him, or the seat an errand put him in (a gunner
            // on the static he assembled): the mounted branch below keeps him there
            _y set [REC_POST, _here];
            doStop _unit;
        } else {
            _y set [REC_POST, _left];
            _unit doMove (ASLToAGL _left);
            _y set [REC_RETURNING, true];
        };
        continue;
    };

    if (_tokenNow != _token || { _onPath }) then {
        _y set [REC_RESUME, [[RESUME_ERRAND, RESUME_PATH] select _onPath, _post]];
        _y set [REC_POST, []];
        // From here, not from a pass before he mounted: the jump test above
        _y set [REC_LAST, getPosASL _unit];
        continue;
    };

    if (!isNull objectParent _unit) then {
        if (!stopped _unit) then { doStop _unit };
        continue;
    };

    private _pos = getPosASL _unit;
    _y set [REC_LAST, _pos];

    // 2D throughout, against ASL positions: an object-to-array `distance` would
    // not read the array as ASL (rtz_cover's FUNC(settleCover) makes the same point).
    if ((_pos distance2D _last) > TELEPORT_JUMP) then {
        _y set [REC_POST, _pos];
        _y set [REC_RETURNING, false];
        doStop _unit;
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

    if ((_pos distance2D _post) > _limit) then {
        _unit doMove (ASLToAGL _post);
        _y set [REC_RETURNING, true];
    } else {
        if (!stopped _unit) then { doStop _unit };
    };
} forEach GVAR(units);

if (_ended isNotEqualTo []) then {
    {
        _x setVariable [QGVAR(stance), nil, true];
        _x setVariable [QGVAR(stanceMark), nil, true];
    } forEach _ended;
    {
        _y params ["_unit", "_grp"];
        if (_grp in _ended && { !captive _unit }) then { _reconcile pushBackUnique _unit };
    } forEach GVAR(units);
};

// Reads each squad's (now current) marker.
if (_reconcile isNotEqualTo []) then {
    [_reconcile, true] call FUNC(apply);
};

// ── Joiners (membership passes only) ─────────────────────────────────────────
if (GVAR(sweepPass) % DISCIPLINE_MEMBERSHIP_PASSES == 0) then {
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
};

if (count GVAR(units) == 0) then {
    // Squads with a live marker but no man on here yet keep it running, so a
    // joiner is still caught; a marker gone stale empties the list next pass.
    GVAR(groups) = GVAR(groups) select { !isNull _x && { _x getVariable [QGVAR(groupOn), false] } };
    if (GVAR(groups) isEqualTo []) then {
        [_pfhId] call CBA_fnc_removePerFrameHandler;
        GVAR(sweepPFH) = -1;
    };
};
