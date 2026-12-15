#include "script_component.hpp"
/*
 * Author: Maxim
 * NON-SERVER. The owner half of spotting: reports what this machine's local AI
 * groups know, and forwards shots fired by its spotted units for the fire-blink.
 *
 * Target knowledge (`targets`, `knowsAbout`) answers only where the spotter is
 * local, and RTZ AI is local to the curator who spawned it. FUNC(collectSides) can
 * therefore only use server-local spotters; without this, a side whose AI all
 * belongs to a remote curator would spot nothing.
 *
 * Knowledge. Every GVAR(spotCheckInterval), for each local AI group on a side that
 * has a manned curator (GVAR(spotterSides), published by the server), one
 * representative's target list is read exactly as FUNC(spotCheck) reads a
 * server-local rep's, crediting hulls and crews both ways. The best knowsAbout per
 * entity is sent to the server as
 *   [ownerId, [[side, [[entityNetId, knowsAbout, repNetId, groupKey], ...]], ...]]
 * and FUNC(spotCheck) merges it with its own spotters. Arrays rather than HashMaps,
 * so the payload has one well-defined wire form. An unchanged payload is not resent;
 * the server ages reports out (SPOT_REPORT_TTL), so a quiet machine re-sends at half
 * that interval.
 *
 * Fire-blink. FiredMan fires only where the shooter is local, so the server's own
 * handler misses curator-owned units. The server pushes this machine the netIds of
 * its local units that are currently wedge-spotted (QGVAR(blinkWatch)); a shot by one
 * of them is forwarded as QGVAR(remoteFired), throttled per unit.
 *
 * Loading: called from FUNC(spottingSystem) on every non-server machine. Registers
 * one PFH, one CBA event handler and one FiredMan class event handler.
 *
 * Arguments:
 * None
 *
 * Return Value:
 * None
 *
 * Example:
 * call rtz_spotting_fnc_spottingOwner
 *
 * Public: No
 */

if (isServer) exitWith {};

// ── Fire-blink forwarding ────────────────────────────────────────────────────
// netId -> last forward time. Replaced wholesale on every watch update, so it is
// bounded by the watch list, which the server bounds by the live chevrons.
GVAR(blinkWatch) = createHashMap;

[QGVAR(blinkWatch), {
    params ["_ids"];
    private _watch = createHashMap;
    { _watch set [_x, GVAR(blinkWatch) getOrDefault [_x, 0]] } forEach _ids;
    GVAR(blinkWatch) = _watch;
}] call CBA_fnc_addEventHandler;

["CAManBase", "FiredMan", {
    // Same ordering as the server's handler: the cheap tests come before `netId`,
    // which is an engine call paid on every local infantry shot.
    if (count GVAR(blinkWatch) == 0) exitWith {};
    if !(GETGVAR(enableFireBlink,true)) exitWith {};
    params ["_unit"];

    private _id   = netId _unit;
    private _last = GVAR(blinkWatch) get _id;
    if (isNil "_last") exitWith {};

    private _now = CBA_missionTime;
    if (_now - _last < FIRE_BLINK_THROTTLE) exitWith {};
    GVAR(blinkWatch) set [_id, _now];

    [QGVAR(remoteFired), [_unit]] call CBA_fnc_serverEvent;
}, true, []] call CBA_fnc_addClassEventHandler;

// ── Knowledge reports ────────────────────────────────────────────────────────
[{
    (_this select 0) params ["_nextRun", "_lastPayload", "_lastSent"];
    private _now = CBA_missionTime;
    if (_now < _nextRun) exitWith {};
    private _interval = (GETGVAR(spotCheckInterval,3)) max 1;
    (_this select 0) set [0, _now + _interval];

    private _perf = GETMVAR(RTZ_perf,false);
    private _t0   = 0;
    if (_perf) then { _t0 = diag_tickTime };

    private _sides = GETGVAR(spotterSides,[]);

    // side -> (entityNetId -> [knowsAbout, repNetId, groupKey])
    private _bySide = createHashMap;

    if (_sides isNotEqualTo []) then {
        {
            private _group = _x;
            if (!local _group) then { continue };
            private _side = side _group;
            if !(_side in _sides) then { continue };

            // One representative answers for the group: target knowledge is stored per
            // group. Players are skipped — the curator's own avatar is not a spotter,
            // matching FUNC(collectSides). Never a captive either, as on the server
            // (FUNC(classifyEntities)): his own side reads civilian, and `targets [true]`
            // judged from there could blank the whole group's knowledge.
            private _repIdx = (units _group) findIf { alive _x && {!isPlayer _x} && {simulationEnabled _x} && {!captive _x} };
            if (_repIdx == -1) then { continue };
            private _rep   = (units _group) select _repIdx;
            private _repId = netId _rep;

            private _known = _bySide get _side;
            if (isNil "_known") then {
                _known = createHashMap;
                _bySide set [_side, _known];
            };

            // Credit one entity with this rep's knowledge if it beats what another
            // local group already reported for it.
            private _credit = {
                params ["_entity"];
                private _id = netId _entity;
                // Floored to 0.1 so ordinary knowledge decay does not make every payload
                // differ (and floored, never rounded, so no threshold is crossed early).
                private _k  = (floor ((_rep knowsAbout _entity) * 10)) / 10;
                // Below SOFT_THRESHOLD the server can never use it: FUNC(spotScore) takes
                // the MAX over reps and draws nothing under SOFT, so a sub-SOFT report
                // cannot change any output. Dropping it here keeps hours of old,
                // decaying contacts off the wire — their 0.1 steps otherwise made the
                // payload differ on most intervals and defeated the unchanged skip.
                if (_k < SOFT_THRESHOLD) exitWith {};
                private _prev = _known get _id;
                if (!isNil "_prev" && {(_prev select 0) >= _k}) exitWith {};
                // The group's key (see GRP_KEY). "" for an entity with no group or no
                // leader, which the server's grouping never buckets anyway.
                private _grp = group _entity;
                private _groupKey = if (isNull leader _grp) then { "" } else { netId _grp };
                _known set [_id, [_k, _repId, _groupKey]];
            };

            // Same crediting as FUNC(spotCheck)'s inversion: a known man also credits
            // his vehicle, a known vehicle also credits its crew.
            {
                private _tgt = _x;
                [_tgt] call _credit;
                if (_tgt isKindOf "CAManBase") then {
                    private _hull = objectParent _tgt;
                    if (!isNull _hull) then { [_hull] call _credit };
                } else {
                    { [_x] call _credit } forEach crew _tgt;
                };
            } forEach (_rep targets [true]);
        } forEach allGroups;
    };

    if (_perf) then {
        private _known = 0;
        { _known = _known + count _y } forEach _bySide;
        ["spotOwner", (diag_tickTime - _t0) * 1000,
            format ["groups=%1 sides=%2 known=%3", count allGroups, count _sides, _known]
        ] call EFUNC(core,perfSample);
    };

    private _payload = [];
    {
        private _entries = [];
        { _entries pushBack [_x, _y select 0, _y select 1, _y select 2] } forEach _y;
        _payload pushBack [_x, _entries];
    } forEach _bySide;

    // Skip an unchanged payload, but never stay silent long enough for the server to
    // expire this machine's last report.
    if (_payload isEqualTo _lastPayload && {_now - _lastSent < SPOT_REPORT_TTL(_interval) / 2}) exitWith {};
    (_this select 0) set [1, _payload];
    (_this select 0) set [2, _now];

    [QGVAR(knowledgeReport), [clientOwner, _payload]] call CBA_fnc_serverEvent;
}, 1, [0, objNull, -1e9]] call CBA_fnc_addPerFrameHandler;
