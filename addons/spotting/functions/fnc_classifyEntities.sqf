#include "script_component.hpp"
/*
 * Author: Maxim
 * Classifies one slice of a detection tick's entities into the side/group buckets and
 * spotter-rep maps FUNC(collectSides) created: up to SPOT_CLASSIFY_SLICE entities of the
 * allUnits snapshot, then of the vehicles snapshot, per frame. Chains itself on the
 * next frame until both are done, then hands the tick to FUNC(spotSide).
 *
 * WHY SLICED. This walk was the largest single piece of the tick once the per-side
 * work moved to frames of its own: about 3 ms in one frame on the load test (370
 * entities), on the listen-server host (docs/Performance.md). It is O(allUnits +
 * vehicles), so it grows with the mission, which the per-side work does not.
 *
 * The lists are SNAPSHOTS taken by FUNC(spotCheck), so the walk sees each entity once
 * even as units spawn or die during it. An entity that dies after its slice ran keeps
 * its place in a bucket for this tick; FUNC(spotSide) tests members for alive, and its
 * stale-object guards cover a deleted leader. One spawned during the walk waits for
 * the next tick, which the 1-10 s detection interval already implies.
 *
 * The bucketing rules, and why each test sits where it does, are documented on the
 * loops below and in FUNC(collectSides)'s header.
 *
 * Arguments:
 * 0: Tick state, TICK_* indices in script_component.hpp <ARRAY>
 * 1: Index into the combined units-then-vehicles list to start at <NUMBER>
 *
 * Return Value:
 * None
 *
 * Example:
 * [_state, 0] call rtz_spotting_fnc_classifyEntities
 *
 * Public: No
 */

params ["_state", "_pos"];

private _acc  = _state select TICK_PERF;
private _perf = _acc isNotEqualTo [];
private _t0   = 0;
if (_perf) then { _t0 = diag_tickTime };

private _bySide          = _state select TICK_BYSIDE;
private _sideEntities    = _state select TICK_ENTITIES;
private _sideSpotterReps = _state select TICK_REPS;
private _units = _state select TICK_UNITS;
private _vehs  = _state select TICK_VEHS;
private _nU    = count _units;
private _total = _nU + count _vehs;
private _end   = (_pos + SPOT_CLASSIFY_SLICE) min _total;

// ── Men ─────────────────────────────────────────────────────────────────────
if (_pos < _nU) then {
    {
        // alive re-tested: allUnits is alive-only, but this is a SNAPSHOT taken frames ago,
        // and a man who died since reads side civilian and would land in the wrong bucket.
        // Also covers a deleted unit (alive objNull is false).
        if (!alive _x || { isPlayer _x }) then { continue };
        if (!simulationEnabled _x) then { continue };

        // The GROUP's side, not the man's: setCaptive (rtz_captive's surrender) makes
        // `side _unit` answer civilian, which no curator side is hostile to, so a man
        // who surrendered dropped out of spotting and the white-flag chevron
        // (FUNC(chevronEntry)) could never show. rtz_captive reads side the same way.
        private _eSide = side group _x;

        // Grouped HERE, once per tick, rather than in FUNC(spotCheck) once per curator side
        // hostile to this entity — see the GRP_* block in script_component.hpp for the exact
        // rule and why the previous comments overstated it. A group with no man leader is
        // dropped for the reason it always was: the grouping keys on `leader group`, and
        // objNull would collapse every such entity into one bucket.
        //
        // Scoped to the BUCKETING only, never `continue`d over the whole iteration: the
        // spotter-rep block below carries its own, weaker guard (`!isNull group _x`) and must
        // keep getting the chance to run. A leaderless unit failing that test as well is the
        // ordinary case, not a guarantee, and coupling the two would silently narrow the
        // spotter pool.
        private _ldr = leader group _x;
        if (!isNull _ldr) then {
            private _groups = _sideEntities get _eSide;
            if (isNil "_groups") then {
                _groups = createHashMap;
                _sideEntities set [_eSide, _groups];
            };
            private _gk    = netId (group _x);
            private _tuple = _groups get _gk;
            if (isNil "_tuple") then {
                // GRP_INV starts [] rather than nil: a nil element read back with `select` is
                // a trap, and an invariant bundle is never empty, so [] is an unambiguous
                // "not built yet".
                _tuple = [_ldr, [], _gk, 0, false, []];
                _groups set [_gk, _tuple];
            };
            (_tuple select GRP_MEMBERS) pushBack _x;
            // allUnits is alive-only and all CAManBase, so every entry here is a MAN — which
            // is what makes the men count free. It must stay men-only: a crewed hull rides in
            // the members alongside its crew, and counting it reads a 3-man tank crew as 4 and
            // skews the echelon amplifier for every mechanised group.
            _tuple set [GRP_MEN, (_tuple select GRP_MEN) + 1];
            // One isEqualTo at push time, replacing an O(members) `in` scan per group per side.
            if (_x isEqualTo _ldr) then { _tuple set [GRP_LDRIN, true] };
        };

        // Never a captive as the rep: bucketed by group side above, he would now
        // qualify, but his own side reads civilian, and `targets [true]` judged from
        // there could blank the whole group's knowledge.
        if (_eSide in _bySide && { local _x } && { !isNull group _x } && { !captive _x }) then {
            private _reps = _sideSpotterReps get _eSide;
            if (isNil "_reps") then {
                _reps = createHashMap;
                _sideSpotterReps set [_eSide, _reps];
            };
            _reps set [netId group _x, _x];
        };
    } forEach (_units select [_pos, (_end min _nU) - _pos]);
};

// ── Vehicles ────────────────────────────────────────────────────────────────
if (_end > _nU) then {
    private _vFrom = (_pos max _nU) - _nU;
    {
        if (!alive _x || { isPlayer _x }) then { continue };
        if (!simulationEnabled _x) then { continue };
        if !(_x isKindOf "LandVehicle"
            || { _x isKindOf "Air" }
            || { _x isKindOf "Ship" }) then { continue };
        private _eSide = side _x;

        // Spottable only when the hull's group has a man leader. The grouping keys on
        // `leader group` and discards anything answering objNull, so a hull without one
        // never produced an icon anyway. `vehicles` is every vehicle on the map, which on a
        // populated terrain means hundreds of alive ambient cars, so testing it here keeps
        // them out of the group buckets entirely.
        private _ldr = leader group _x;
        if (!isNull _ldr) then {
            private _groups = _sideEntities get _eSide;
            if (isNil "_groups") then {
                _groups = createHashMap;
                _sideEntities set [_eSide, _groups];
            };
            private _gk    = netId (group _x);
            private _tuple = _groups get _gk;
            if (isNil "_tuple") then {
                _tuple = [_ldr, [], _gk, 0, false, []];
                _groups set [_gk, _tuple];
            };
            // GRP_MEN is deliberately NOT incremented and GRP_LDRIN cannot be set here: a
            // hull is not a man, and a hull is never its own group's leader — that is always
            // a crewman. Both facts are what keep the echelon amplifier honest.
            (_tuple select GRP_MEMBERS) pushBack _x;
        };

        // Spotter rep regardless of the above: UAV crew are absent from allUnits (see
        // allUnitsUAV), so a UAV's knowledge is only reachable via its hull's effective
        // commander here.
        if (_eSide in _bySide && { local _x }) then {
            private _rep = effectiveCommander _x;
            if (!isNull _rep && { !isPlayer _rep } && { !isNull group _rep }) then {
                private _reps = _sideSpotterReps get _eSide;
                if (isNil "_reps") then {
                    _reps = createHashMap;
                    _sideSpotterReps set [_eSide, _reps];
                };
                _reps set [netId group _rep, _rep];
            };
        };
    } forEach (_vehs select [_vFrom, _end - _nU - _vFrom]);
};

if (_perf) then {
    private _ms = (diag_tickTime - _t0) * 1000;
    _acc set [6, (_acc select 6) + _ms];
    _acc set [7, (_acc select 7) + _ms];
    ["spotClassify", _ms] call EFUNC(core,perfSample);
};

if (_end < _total) exitWith {
    [FUNC(classifyEntities), [_state, _end]] call CBA_fnc_execNextFrame;
};

// ── Walk complete ───────────────────────────────────────────────────────────
// Diagnostic: each curator's resolution is logged the first time it changes — THE check
// for "does the server resolve joined/JIP clients' curators to a targetable player?". A
// curator that logs owner=-1, or never logs at all, is being silently skipped; the logged
// player object is the raw getAssignedCuratorUnit result, so a curator held by a departed
// player shows a non-null body next to owner=-1. Runs after the classification (which
// RTZ_debug forces on even with no curator resolved) so spotterGroups is the real rep count for
// the curator's side — an unresolved curator reads side sideUnknown, whose bucket is
// always empty, matching its true picture.
if (_state select TICK_DBG) then {
    private _emptyMap = createHashMap;
    {
        private _player = getAssignedCuratorUnit _x;
        private _curatorSide = if (!isPlayer _player) then { sideUnknown } else { side _player };
        private _repCount = count (_sideSpotterReps getOrDefault [_curatorSide, _emptyMap]);
        private _sig = format ["%1|%2|%3", _player, _curatorSide, _repCount];

        if (_sig != (GVAR(spotDebugLast) getOrDefault [netId _x, ""])) then {
            GVAR(spotDebugLast) set [netId _x, _sig];
            diag_log text format ["[RTZ] server curator %1: player=%2 owner=%3 side=%4 spotterGroups=%5",
                netId _x, _player, (if (!isPlayer _player) then {-1} else {owner _player}), _curatorSide, _repCount];
        };
    } forEach (allCurators select { !isNull _x });
};

if (_perf) then {
    // The whole classification, summed over its slices — the figure collectSides always
    // reported, so it stays comparable. units + vehicles are the two lists walked and
    // reps is what came out of them: the trio that says whether this line moves with
    // mission size. sides is the curator-side count, which multiplies everything in
    // FUNC(spotSide) but almost nothing here.
    private _reps = 0;
    { _reps = _reps + count _y } forEach _sideSpotterReps;
    ["collectSides", _acc select 7,
        format ["units=%1 vehs=%2 sides=%3 reps=%4", _nU, count _vehs, count _bySide, _reps]
    ] call EFUNC(core,perfSample);
};

[FUNC(spotSide), [_state, 0]] call CBA_fnc_execNextFrame;
