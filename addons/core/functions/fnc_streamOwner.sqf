#include "script_component.hpp"
/*
 * Author: Maxim
 * NON-SERVER. The owner half of the stream engine: gathers the stream entries whose
 * holder is local to this machine and reports changed ones to the server.
 *
 * RTZ AI is local to the curator who spawned it, and the AI brain state the
 * overlays and tags read answers only there (docs/Gotchas.md §4). FUNC(streamServer)
 * therefore assigns each such entry to its owner (QGVAR(assign)), and this machine
 * gathers it with the stream's own gatherer, at the stream's own cadence, and sends
 * back only entries that differ from what it last reported (QGVAR(report)). The
 * server merges them into the same per-tick memo its local gathers use, so nothing
 * downstream can tell where an entry was gathered.
 *
 * An entry whose holder is no longer local here (ownership moved) is skipped, not
 * reported: the server reroutes it on its next tick. Every entry is rebuilt from its
 * netId key exactly as the server builds slice entries, so a gatherer sees the same
 * argument shape on either machine.
 *
 * State:
 *   GVAR(assigned)  — stream id -> [plainKeys, detailedKeys], replace-set per stream
 *   GVAR(ownerSent) — stream id -> [plainMap, detailedMap], key -> last reported entry
 * Both are bounded by the assignment, which the server bounds by the selection caps.
 *
 * Loading: called unconditionally from XEH_postInit. The listen-server host and a
 * dedicated server gather their own entries in FUNC(streamServer), so this exits on
 * the server. Registers one CBA event handler and one PFH that bails while nothing
 * is assigned.
 *
 * Arguments:
 * None
 *
 * Return Value:
 * None
 *
 * Example:
 * call rtz_core_fnc_streamOwner
 *
 * Public: No
 */

if (isServer) exitWith {};

GVAR(assigned)  = createHashMap;
GVAR(ownerSent) = createHashMap;

[QGVAR(assign), {
    params ["_stream", "_plain", "_detailed"];

    if (_plain isEqualTo [] && {_detailed isEqualTo []}) exitWith {
        GVAR(assigned) deleteAt _stream;
        GVAR(ownerSent) deleteAt _stream;
    };

    // Re-capped: a malformed payload must not make this machine gather without limit.
    // Generous on purpose: the server's caps are PER WATCHER, and an owner's assignment
    // is the union across every watcher selecting its AI, so a cap at one selection's
    // size would silently drop keys whenever two curators' selections overlap it.
    private _cap = SEL_MAX_HULLS * 8;
    GVAR(assigned) set [_stream, [_plain select [0, _cap], _detailed select [0, _cap]]];

    // Forget the baseline for keys no longer assigned, so a key that comes back
    // later is reported afresh rather than diffed against an answer the server has
    // since pruned.
    private _sent = GVAR(ownerSent) getOrDefaultCall [_stream, {[createHashMap, createHashMap]}, true];
    {
        private _keep = [_plain, _detailed] select _forEachIndex;
        private _map  = _x;
        { _map deleteAt _x } forEach ((keys _map) select { !(_x in _keep) });
    } forEach _sent;
}] call CBA_fnc_addEventHandler;

// Tell the server this machine can now receive assignments (see QGVAR(ownerReady)
// in FUNC(streamServer)).
[QGVAR(ownerReady), [clientOwner]] call CBA_fnc_serverEvent;

[{
    // _nextRuns: stream id -> the CBA_missionTime it may next run.
    (_this select 0) params ["_nextRuns"];
    if (count GVAR(assigned) == 0) exitWith {};

    private _now  = CBA_missionTime;
    private _perf = GETMVAR(RTZ_perf,false);
    private _t0   = 0;

    {
        private _stream = _x;
        _y params ["_plain", "_detailed"];

        private _reg = GVAR(streams) get _stream;
        // Assigned before this machine registered the stream (JIP): nothing to run yet.
        if (isNil "_reg") then { continue };
        _reg params ["_gather", "_source", "_intervalVar", "_defaultInterval", "_holder"];
        if !(_holder isEqualType {}) then { continue };

        private _dueAt = _nextRuns getOrDefault [_stream, -1];
        if (_now < _dueAt) then { continue };
        private _interval = (missionNamespace getVariable [_intervalVar, _defaultInterval]) max STREAM_TICK;
        _nextRuns set [_stream, STREAM_NEXT_RUN(_dueAt,_now,_interval)];

        if (_perf) then { _t0 = diag_tickTime };

        private _sent    = GVAR(ownerSent) getOrDefaultCall [_stream, {[createHashMap, createHashMap]}, true];
        private _changes = [];

        {
            private _detIdx  = _forEachIndex;
            private _isDet   = _detIdx == 1;
            private _sentMap = _sent select _detIdx;
            {
                private _key = _x;
                private _obj = objectFromNetId _key;
                if (isNull _obj || {!alive _obj}) then { continue };

                // Same shapes FUNC(streamServer) builds, key last.
                private _sliceEntry = if (_source == SRC_HULLS) then {
                    [_obj, vehicle _obj, _isDet, _key]
                } else {
                    [_obj, _key, _isDet, _key]
                };

                private _h = _sliceEntry call _holder;
                if (isNull _h || {!local _h}) then { continue };

                private _entry = _sliceEntry call _gather;
                if (_entry isEqualTo (_sentMap getOrDefault [_key, objNull])) then { continue };
                _sentMap set [_key, _entry];
                _changes pushBack [_key, _detIdx, _entry];
            } forEach _x;
        } forEach [_plain, _detailed];

        if (_changes isNotEqualTo []) then {
            [QGVAR(report), [_stream, _changes]] call CBA_fnc_serverEvent;
        };

        if (_perf) then {
            ["owner_" + _stream, (diag_tickTime - _t0) * 1000,
                format ["assigned=%1 changed=%2", count _plain + count _detailed, count _changes]
            ] call FUNC(perfSample);
        };
    } forEach GVAR(assigned);
}, STREAM_TICK, [createHashMap]] call CBA_fnc_addPerFrameHandler;
