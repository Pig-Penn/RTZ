#include "script_component.hpp"
/*
 * Author: Maxim
 * SERVER ONLY. The ONE watcher registry and the ONE poll loop behind every
 * curator data feed — infantry packets, vehicle packets, destination overlays,
 * target overlays.
 *
 * This replaced three separate engines that had independently converged on the
 * same shape: a playerNetId registry, a subscribe event, a self-gating PFH, a
 * diff against the last payload actually sent, and a CBA_fnc_targetEvent push.
 * Keeping three meant three PFHs walking three registries and resolving the same
 * curator's selection three times per tick.
 *
 * Why the server: it holds every curator's subscription, so it is the one place
 * that can diff and push per curator. Per-curator streams also keep it PvP-fair: a
 * Zeus only watches what they can select, and only sees what those units know.
 *
 * Remote gathers. expectedDestination, assignedTarget, targetKnowledge and the
 * unit-state reads behind the packets are AI brain state, which exists only where
 * the unit is LOCAL (docs/Gotchas.md §4) — and RTZ AI is local to the curator who
 * spawned it. A stream that declares a HOLDER (FUNC(registerStream)) therefore has
 * each entry routed by its holder's locality: server-local or player-held entries
 * are gathered here as before; the rest are ASSIGNED to the owning machine, which
 * gathers them in FUNC(streamOwner) and reports changed entries back. Reports land
 * in GVAR(remoteCache), which this loop reads in place of calling the gatherer, so
 * the memo, the per-watcher diff and the push below are unchanged. Assignments are
 * re-sent only when a stream's per-owner key set changes, and the cache is pruned
 * to the assigned keys, so both are bounded by the selection caps.
 *
 * Each watcher's selection is resolved to its three slices ONCE per tick and
 * every due stream reads from that, so a curator running four displays pays for
 * one resolve pass, not four.
 *
 * Snapshots are DIFFED against the last one actually sent. The gather still runs
 * every tick — AI state has to be read to know it has not changed — but an
 * identical result is never re-serialized onto the network, so a squad walking a
 * long leg or a parked vehicle costs nothing after the first send. For the same
 * reason FUNC(gatherTarget) reports the ABSOLUTE time of the last sighting
 * rather than an age: an age changes every tick and would defeat the diff, while
 * a frozen timestamp diffs away and is aged client-side instead.
 *
 * Per-stream cadence: streams declare their own interval (FUNC(registerStream)),
 * read live from its CBA setting each tick and floored to STREAM_TICK, so the
 * 0.3 s unit/vehicle feeds and the 2 s overlay feeds share one loop without
 * either paying the other's rate. Due-ness is evaluated once per stream per
 * tick, not per watcher.
 *
 * Registry layout, keyed by player netId:
 *   [_player, _units, _vehs, _hulls, _streams, _detailed, _lastSent]
 *     _player   — the subscribing curator, null-checked each tick
 *     _units    — their selected infantry netIds (empty unless a consumer is up)
 *     _vehs     — their selected vehicle netIds
 *     _hulls    — their selection resolved to hulls, as OBJECTS
 *     _streams  — the overlay stream ids they currently have switched on
 *     _detailed — whether the info dialog is open (gates the expensive intel)
 *     _lastSent — stream id -> the entries last sent, the diff baseline
 *
 * Remote state (all created here):
 *   GVAR(remoteCache) — stream id -> [plainMap, detailedMap], key -> reported entry
 *   GVAR(ownerWants)  — stream id -> (owner id -> [plainKeys, detailedKeys]), sorted;
 *                       what each owner was last told to gather
 *   GVAR(remoteKeys)  — stream id -> [plainSet, detailedSet], the union of the above,
 *                       so a late report for a key nobody wants is dropped
 *
 * Loading: called unconditionally from XEH_postInit under isServer, NOT from the
 *   CBA_settingsInitialized gate. The enable* settings are all isGlobal 0
 *   (per-client display preferences); gating this on one would make a dedicated
 *   server decide whether to feed its clients based on its own copy of a client
 *   preference — flip "Vehicle Tags" off in a server CBA config and every
 *   client's tags go permanently blank with nothing in the log to explain it.
 *   Registers one CBA event handler and one PFH, no scheduled ops.
 *
 * Arguments:
 * None
 *
 * Return Value:
 * None
 *
 * Example:
 * call rtz_core_fnc_streamServer
 *
 * Public: No
 */

if (!isServer) exitWith {};

GVAR(watchers)    = createHashMap;
GVAR(remoteCache) = createHashMap;
GVAR(ownerWants)  = createHashMap;
GVAR(remoteKeys)  = createHashMap;

// ── Remote-gather plumbing ───────────────────────────────────────────────────
// An owner's changed entries: [stream, [[key, detailedIndex, entry], ...]]. Only
// keys this server currently assigns are accepted, which is what keeps a report
// that crossed a reassignment from re-growing the cache.
[QGVAR(report), {
    params ["_stream", "_changes"];
    private _sets = GVAR(remoteKeys) get _stream;
    if (isNil "_sets") exitWith {};
    private _maps = GVAR(remoteCache) getOrDefaultCall [_stream, {[createHashMap, createHashMap]}, true];
    {
        _x params ["_key", "_detIdx", "_entry"];
        if (_key in (_sets select _detIdx)) then { (_maps select _detIdx) set [_key, _entry] };
    } forEach _changes;
}] call CBA_fnc_addEventHandler;

// A machine whose owner half just started may have missed assignments sent before
// its handler existed (JIP). Forget what it was told, so the next due tick of every
// stream assigns it afresh.
[QGVAR(ownerReady), {
    params ["_ownerId"];
    { _y deleteAt _ownerId } forEach GVAR(ownerWants);
}] call CBA_fnc_addEventHandler;

// Replace-set semantics: the client sends its full selection slices and its full
// active-stream list whenever any of them changes. A payload with nothing in any
// slice unsubscribes.
[QGVAR(watch), {
    // _detailed is type-checked: it arrives over a CLIENT-fired server event, and
    // the per-tick gather memo indexes on it.
    params ["_player", "_units", "_vehs", "_hulls", "_streams", ["_detailed", false, [false]]];
    if (isNull _player) exitWith {};

    private _pk = netId _player;

    if (_units isEqualTo [] && {_vehs isEqualTo []} && {_hulls isEqualTo [] || {_streams isEqualTo []}}) exitWith {
        if (_pk in GVAR(watchers)) then {
            (GVAR(watchers) deleteAt _pk) params ["", "", "", "", "_oldStreams"];
            // Final empty snapshot per overlay stream so the client's overlays
            // clear immediately instead of freezing on their last frame. The unit
            // and vehicle feeds need no equivalent: the client clears those maps
            // itself the moment it stops reporting them (see FUNC(selectionPoll)).
            {
                [QGVAR(update), [_x, [], CBA_missionTime], _player] call CBA_fnc_targetEvent;
            } forEach _oldStreams;
        };
    };

    // A fresh subscription starts with no diff baseline, so the next tick always
    // sends — the client may have just pruned its own data and must not be left
    // waiting for a change that already happened.
    GVAR(watchers) set [_pk, [_player, _units, _vehs, _hulls, _streams, _detailed, createHashMap]];
}] call CBA_fnc_addEventHandler;

// ── Poll loop ────────────────────────────────────────────────────────────────
// Unscheduled per-frame handler rather than a spawned while/sleep: no scheduler
// starvation (docs/Gotchas.md §1). Bails cheaply when nobody is subscribed; no
// suspending commands in the body.
[{
    // _nextRuns: stream id -> the CBA_missionTime it may next run. Lives in the
    // PFH args so it persists across ticks without a global.
    (_this select 0) params ["_nextRuns"];
    if (count GVAR(watchers) == 0) exitWith {
        // Nobody is watching: release every owner from its assignments, once.
        if (count GVAR(ownerWants) == 0) exitWith {};
        {
            private _stream = _x;
            { [QGVAR(assign), [_stream, [], []], _x] call CBA_fnc_ownerEvent } forEach _y;
        } forEach GVAR(ownerWants);
        GVAR(ownerWants)  = createHashMap;
        GVAR(remoteKeys)  = createHashMap;
        GVAR(remoteCache) = createHashMap;
    };

    private _now = CBA_missionTime;

    // Which streams are due THIS tick — evaluated once for the whole server, not
    // once per watcher. A stream with no registered gatherer is skipped outright.
    private _due = [];
    {
        // _x: stream id, _y: [gather, source, intervalVar, defaultInterval, holder]
        _y params ["_gather", "_source", "_intervalVar", "_defaultInterval", "_holder"];
        private _dueAt = _nextRuns getOrDefault [_x, -1];
        if (_now < _dueAt) then { continue };
        // Plain getVariable, NOT the GETMVAR macro: _intervalVar already HOLDS
        // the setting's variable name as a string, and GETMVAR would QUOTE that
        // local's own name and look up the literal "_intervalVar".
        private _interval = (missionNamespace getVariable [_intervalVar, _defaultInterval]) max STREAM_TICK;
        _nextRuns set [_x, STREAM_NEXT_RUN(_dueAt,_now,_interval)];
        _due pushBack [_x, _gather, _source, _holder];
    } forEach GVAR(streams);
    if (_due isEqualTo []) exitWith {};

    // Profiling gate (FUNC(perfSample)), read once per tick that has work. "streamServer"
    // is the whole tick; "gather_<stream>" is the slice build and gather of one stream
    // summed over watchers (the send is only in the whole-tick figure).
    private _perf = GETMVAR(RTZ_perf,false);
    private _t0   = 0;
    private _tS   = 0;
    private _perfMs      = nil;   // stream → ms and entry count, built only under the flag
    private _perfEntries = nil;
    if (_perf) then {
        _t0          = diag_tickTime;
        _perfMs      = createHashMap;
        _perfEntries = createHashMap;
    };

    // CBA_missionTime, not `time`: an entry gathered on another machine carries that
    // machine's timestamps, and only CBA_missionTime agrees across machines.
    private _sendTime = CBA_missionTime;

    // Due streams that can gather remotely: stream id -> (owner id -> [plainKeys,
    // detailedKeys]) as discovered THIS tick. Seeded empty for every such stream, so
    // a stream nobody routes remotely any more still reconciles to "nothing" below.
    private _wantsNow = createHashMap;
    {
        if ((_x select 3) isEqualType {}) then { _wantsNow set [_x select 0, createHashMap] };
    } forEach _due;
    private _stale = [];

    // ── Per-tick gather memo ─────────────────────────────────────────────────
    // stream id -> (slice entry -> gathered entry).
    //
    // Every registered gatherer is a PURE function of its slice entry: it reads
    // the entity and nothing else — not the curator, not the player, not the
    // watcher record. So N curators whose selections overlap were paying N times
    // over for byte-identical answers, and gatherUnitInfo is not cheap (morale,
    // suppression, unit state, current command, life state, seven AI-feature
    // reads, weapon and magazine reads, a LAMBS variable, target resolution, and
    // a full targetsQuery when the dialog is open). Four curators on a shared
    // selection meant four times that per unit per tick.
    //
    // Keyed on the entry's ENTITY, and split into a plain and a detailed map per
    // stream, so a curator with the selection dialog open never receives the
    // cheaper answer built for one without. The entity alone determines the
    // result: for the hull slice the vehicle is `vehicle _unit`, and two curators
    // whose hull entries name different crewmen of the same vehicle genuinely
    // want separate answers, which this gives them.
    //
    // The key is the entity's netId, NOT the object: an Object is not a hashable
    // type, and using one threw "Type Object, expected Number,Bool,Array,String,
    // ..." on EVERY entry of EVERY due stream — the memo never held a thing and
    // the log filled at the stream rate. Each slice therefore carries its own
    // netId as its last element (element 3), so the hot 0.3 s unit and vehicle
    // feeds reuse the netId they were already sent and only the 2 s overlay
    // slices pay a `netId` call.
    //
    // Everything downstream is untouched: each watcher still runs its own send
    // diff and gets its own targeted event. Only the COMPUTATION is shared,
    // turning O(curators x entities) into O(entities).
    //
    // Safe to share the resulting entry arrays by reference: no receiver or
    // renderer mutates one in place — the three overlay renderers' lazy bake
    // builds new arrays with `apply` and writes back to the RECORD, not the entry.
    //
    // Rebuilt every tick and dropped when this scope ends, so it cannot grow —
    // which matters on a multi-hour operation.
    private _memo = createHashMap;

    {
        // _x: player netId (key), _y: the watcher record. ALIAS THE KEY — the
        // inner loops rebind _x and leave it clobbered (docs/Gotchas.md §2).
        private _pk = _x;
        _y params ["_player", "_units", "_vehs", "_hulls", "_streams", "_detailed", "_lastSent"];

        // Disconnected players and ex-curators can't receive targetEvents — drop
        // them here so a vanished watcher can never null-error the send below.
        // isPlayer, not isNull: a departed curator's body can stay in its slot as
        // a server-local non-player that keeps its curator logic, and on a listen
        // server its feed would then land on the host (docs/Gotchas.md §5).
        if (!isPlayer _player || {isNull (getAssignedCuratorLogic _player)}) then {
            _stale pushBack _pk;
            continue;
        };

        // ── Resolve each slice ONCE for every stream that reads it ────────────
        // Built lazily: a curator with only the vehicle tags up never resolves
        // the hull list, and vice versa. nil means "not needed yet".
        private _srcUnits = nil;
        private _srcVehs  = nil;
        private _srcHulls = nil;

        // Virtual Zeus (VirtualMan_F) is the game master, not a PvP officer —
        // exempt from the own-side filter, matching the client poll.
        private _anySide = _player isKindOf "VirtualMan_F";
        private _cSide   = side _player;

        {
            _x params ["_stream", "_gather", "_source", "_holder"];

            // Overlay streams (SRC_HULLS) only run while the curator has them
            // switched on; the unit and vehicle feeds are implied by a non-empty
            // slice. Gated HERE rather than inside the resolve below because
            // `continue` does not reliably escape a `switch do` case block — its
            // scope is the case, not the loop.
            if (_source == SRC_HULLS && {!(_stream in _streams)}) then { continue };

            if (_perf) then { _tS = diag_tickTime };

            private _list = switch (_source) do {
                case SRC_UNITS: {
                    if (isNil "_srcUnits") then {
                        // Re-capped even though the client capped: this list
                        // arrives over a client-fired server event, so the bound
                        // is not the client's to promise.
                        _srcUnits = [];
                        {
                            private _u = objectFromNetId _x;
                            if (!isNull _u && {alive _u}) then { _srcUnits pushBack [_u, _x, _detailed, _x] };
                        } forEach (_units select [0, SEL_MAX_UNITS]);
                    };
                    _srcUnits
                };
                case SRC_VEHS: {
                    if (isNil "_srcVehs") then {
                        _srcVehs = [];
                        {
                            private _v = objectFromNetId _x;
                            if (!isNull _v && {alive _v}
                                && {_anySide || {VEH_SIDE_OK(_v,_cSide)}}) then {
                                _srcVehs pushBack [_v, _x, _detailed, _x];
                            };
                        } forEach (_vehs select [0, SEL_MAX_VEHICLES]);
                    };
                    _srcVehs
                };
                default {
                    if (isNil "_srcHulls") then {
                        // A watched man may have mounted a watched vehicle since
                        // the last selection sync — both resolve to the same hull.
                        // The watched entity rides alongside its hull because it
                        // is what the client matches snapshots against.
                        _srcHulls = [];
                        private _seen = [];
                        {
                            if (isNull _x || {!alive _x}) then { continue };
                            private _veh = vehicle _x;
                            if (_veh in _seen) then { continue };
                            _seen pushBack _veh;
                            _srcHulls pushBack [_x, _veh, _detailed, netId _x];
                        } forEach (_hulls select [0, SEL_MAX_HULLS]);
                    };
                    _srcHulls
                };
            };

            // NOT short-circuited on an empty slice. An empty result still has to
            // reach the diff: a feed whose entities all died or all failed their
            // filter must send [] ONCE so the client clears, and skipping the send
            // would leave the last non-empty snapshot on screen indefinitely. The
            // diff then suppresses every repeat, so the idle cost is one compare.

            // Slice entries are built with the "dialog open" flag and the memo key
            // already appended, so the gatherer's argument list is flat and no
            // array is allocated per entity per tick just to carry it. Every
            // gatherer reads its arguments positionally, so the trailing key is
            // invisible to them.
            // Shared across every watcher this tick — see the memo note above.
            // [plain, detailed]; isEqualTo rather than a bare select so a
            // malformed flag can never throw on the index (it returns false).
            // getOrDefaultCall, NOT getOrDefault: SQF evaluates a getOrDefault
            // default EAGERLY, so the plain form built and immediately discarded
            // two hashmaps on every hit — per stream, per watcher, per tick, for
            // the whole mission. Only the ...Call form defers the allocation to
            // the miss. Same mistake FUNC(spotCheck) documents having fixed for
            // its own per-tick fallbacks.
            private _streamMemo = _memo getOrDefaultCall [_stream, {[createHashMap, createHashMap]}, true];
            private _detIdx     = parseNumber (_detailed isEqualTo true);
            private _entryMemo  = _streamMemo select _detIdx;

            // Remote routing for this stream, or nil when it gathers on the server only.
            // Both detail levels are kept: when a watcher opens or closes the dialog its
            // keys move to the other level, and until the owner reports at the new one
            // the other level's entry is shown rather than nothing.
            private _streamWants = _wantsNow get _stream;
            private _remoteMaps  = if (isNil "_streamWants") then { nil } else {
                GVAR(remoteCache) getOrDefaultCall [_stream, {[createHashMap, createHashMap]}, true]
            };

            private _entries = [];
            {
                // Closed over rather than read from `_this`: getOrDefaultCall
                // runs its default block with _this set to [key, hashMap], not
                // the key (docs/Gotchas.md §3).
                private _sliceEntry = _x;
                // No exitWith anywhere in this block: like `apply`, getOrDefaultCall
                // takes the block's VALUE, and an exitWith leaves it with none — every
                // server-local entry of a holder stream was silently dropped that way
                // (caught by the in-engine test; docs/Gotchas.md §2). An if/else
                // expression always yields its branch's value.
                private _entry = _entryMemo getOrDefaultCall [_sliceEntry select 3, {
                    private _h = if (isNil "_streamWants") then { objNull } else { _sliceEntry call _holder };
                    // Players are never routed: their state is judgement, not AI
                    // brain state, and every gatherer treats them the same anywhere.
                    if (isNull _h || {local _h} || {isPlayer _h}) then {
                        _sliceEntry call _gather
                    } else {
                        // Inside the memo miss, so a key is assigned once per detail
                        // level per tick however many watchers share it. Until the
                        // owner's first report lands the entry is omitted ([]).
                        private _key = _sliceEntry select 3;
                        ((_streamWants getOrDefaultCall [owner _h, {[[], []]}, true]) select _detIdx) pushBack _key;
                        private _hit = (_remoteMaps select _detIdx) get _key;
                        if (isNil "_hit") then {
                            (_remoteMaps select (1 - _detIdx)) getOrDefault [_key, []]
                        } else { _hit }
                    }
                }, true];
                if (_entry isNotEqualTo []) then { _entries pushBack _entry };
            } forEach _list;

            if (_perf) then {
                _perfMs set [_stream, (_perfMs getOrDefault [_stream, 0]) + (diag_tickTime - _tS) * 1000];
                _perfEntries set [_stream, (_perfEntries getOrDefault [_stream, 0]) + count _entries];
            };

            // Nothing changed since the last send — the client's display is
            // already correct, so say nothing. objNull default so a missing
            // baseline never compares equal to any array.
            if (_entries isEqualTo (_lastSent getOrDefault [_stream, objNull])) then { continue };
            _lastSent set [_stream, _entries];

            [QGVAR(update), [_stream, _entries, _sendTime], _player] call CBA_fnc_targetEvent;
        } forEach _due;
    } forEach GVAR(watchers);

    { GVAR(watchers) deleteAt _x } forEach _stale;

    // ── Reconcile remote assignments ─────────────────────────────────────────
    // Per due remote-capable stream: tell each owner whose key set changed, release
    // owners that dropped out, and prune the cache to what is still assigned. Keys
    // are sorted so an unchanged selection compares equal and sends nothing.
    {
        private _stream = _x;
        private _wanted = _y;
        { { _x sort true } forEach _y } forEach _wanted;

        // Compared owner by owner rather than as whole maps: that is the comparison
        // the sends need anyway, and it says plainly what "changed" means.
        private _prev    = GVAR(ownerWants) getOrDefault [_stream, createHashMap];
        private _changed = false;
        {
            if !(_x in _wanted) then {
                [QGVAR(assign), [_stream, [], []], _x] call CBA_fnc_ownerEvent;
                _changed = true;
            };
        } forEach _prev;
        {
            if ((_prev getOrDefault [_x, []]) isNotEqualTo _y) then {
                [QGVAR(assign), [_stream, _y select 0, _y select 1], _x] call CBA_fnc_ownerEvent;
                _changed = true;
            };
        } forEach _wanted;
        if (!_changed) then { continue };

        // Union of every owner's keys per detail level, and the cache cut down to keys
        // still wanted at EITHER level (the lookup above falls back across levels).
        private _sets = [createHashMap, createHashMap];
        {
            {
                private _set = _sets select _forEachIndex;
                { _set set [_x, true] } forEach _x;
            } forEach _y;
        } forEach _wanted;
        _sets params ["_plainSet", "_detSet"];
        private _maps = GVAR(remoteCache) getOrDefaultCall [_stream, {[createHashMap, createHashMap]}, true];
        {
            private _map = _x;
            { _map deleteAt _x } forEach ((keys _map) select { !(_x in _plainSet) && {!(_x in _detSet)} });
        } forEach _maps;

        if (count _wanted == 0) then {
            GVAR(ownerWants) deleteAt _stream;
            GVAR(remoteKeys) deleteAt _stream;
            GVAR(remoteCache) deleteAt _stream;
        } else {
            GVAR(ownerWants) set [_stream, _wanted];
            GVAR(remoteKeys) set [_stream, _sets];
        };
    } forEach _wantsNow;

    if (_perf) then {
        ["streamServer", (diag_tickTime - _t0) * 1000,
            format ["watchers=%1 due=%2", count GVAR(watchers), count _due]
        ] call FUNC(perfSample);
        {
            ["gather_" + _x, _y, format ["entries=%1", _perfEntries get _x]] call FUNC(perfSample);
        } forEach _perfMs;
    };
}, STREAM_TICK, [createHashMap]] call CBA_fnc_addPerFrameHandler;
