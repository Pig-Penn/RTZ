#include "script_component.hpp"
/*
 * Author: Maxim
 * First half of one curator side's share of a detection tick: the knowledge inversion
 * and the contact gate, ending in the list of hostile groups in contact. The frame
 * after, FUNC(spotScore) scores those groups and emits; it then starts the next side
 * here, or FUNC(spotFinish) after the last. Chained from FUNC(classifyEntities). See
 * FUNC(spotCheck) for the design of the pass as a whole — together the two halves are
 * its old per-side loop body, unchanged in what they compute.
 *
 * WHY TWO FRAMES PER SIDE. The pass used to run whole in one frame: about 9 ms every
 * detection interval on the server, which on the listen server this mod runs on is
 * the HOST's frame (docs/Performance.md). With one frame per side, the side frame was
 * still the peak (about 3 ms), half of it the inversion below.
 *
 * FUNC(spotScore) is scheduled FIRST, before any work, with a hand-off array this
 * frame fills in at the end: an error here leaves it empty, so that side emits nothing
 * this tick (FUNC(spotFinish) retracts what it did not re-confirm) and the chain goes
 * on to the next side instead of stalling.
 *
 * Arguments:
 * 0: Tick state, TICK_* indices in script_component.hpp <ARRAY>
 * 1: Index into TICK_SIDES of the side to run <NUMBER>
 *
 * Return Value:
 * None
 *
 * Example:
 * [_state, 0] call rtz_spotting_fnc_spotSide
 *
 * Public: No
 */

params ["_state", "_i"];

private _sides = _state select TICK_SIDES;
if (_i >= count _sides) exitWith { _state call FUNC(spotFinish) };
// SIDE_* in script_component.hpp; stays [] unless this frame completes with groups.
private _handoff = [];
[FUNC(spotScore), [_state, _i, _handoff]] call CBA_fnc_execNextFrame;

private _acc  = _state select TICK_PERF;
private _perf = _acc isNotEqualTo [];
private _t0   = 0;
if (_perf) then { _t0 = diag_tickTime };

_state params ["", "", "_bySide", "_sideEntities", "_sideSpotterReps", "_remoteKnow"];

// Read-only sentinel for the "missing" fallbacks, as in FUNC(spotCheck): never written into.
private _emptyMap = createHashMap;

private _spotterSide = _sides select _i;
// A side whose curators have all left since FUNC(collectSides) has no one to emit to.
// FUNC(spotScore) re-tests them per player on its own frame.
private _curatorsData = (_bySide get _spotterSide) select { isPlayer (_x select 1) };

// Wrapped in a call so the side body's early exits still reach the perf sample below.
call {
    if (_curatorsData isEqualTo []) exitWith {};
    // One representative per server-local AI group on this side — the spotter set —
    // plus what other machines reported their own groups on this side know.
    private _spotterReps = values (_sideSpotterReps getOrDefault [_spotterSide, _emptyMap]);
    private _remote      = _remoteKnow getOrDefault [_spotterSide, _emptyMap];
    if (_spotterReps isEqualTo [] && {count _remote == 0}) exitWith {};

    // This side's two inner stores, resolved ONCE here rather than by building a
    // composite key per member below (see FUNC(spottingSystem)'s store comments). Both
    // are created on first touch and live for the mission — FUNC(pruneStores) bounds
    // them per side.
    // get + isNil, not getOrDefault with a createHashMap default: SQF evaluates that
    // default EAGERLY, so it would allocate and discard a fresh map on every hit. Same
    // reasoning as the bucket lookups in FUNC(collectSides).
    // AFTER the spotter test, not before: a side with no living AI to see with can never
    // write to either store, and creating them anyway would leave an empty map that the
    // prune's cap gate — a `count > CAP` test — can by definition never collect.
    private _latchMap = GVAR(chevronLatch) get _spotterSide;
    if (isNil "_latchMap") then {
        _latchMap = createHashMap;
        GVAR(chevronLatch) set [_spotterSide, _latchMap];
    };
    private _lastSeenMap = GVAR(spotGroupLastSeen) get _spotterSide;
    if (isNil "_lastSeenMap") then {
        _lastSeenMap = createHashMap;
        GVAR(spotGroupLastSeen) set [_spotterSide, _lastSeenMap];
    };

    // ── Invert the knowledge matrix ───────────────────────────────────
    // `targets [true]` returns every enemy this rep's GROUP has on its target
    // list — anything with knowsAbout > 0, including stale/heard contacts, so
    // SOFT_THRESHOLD graduation below is unaffected. Building targetNetId →
    // [candidate reps] here means the member loop below runs knowsAbout only
    // against groups that genuinely know the member; every other rep×member
    // pair — the overwhelming majority on a big mission — is never touched.
    // Knowledge crosses the hull both ways (the engine's target list may carry
    // either object for a crewed vehicle, but knowsAbout answers for both): a
    // known enemy VEHICLE also credits its crew, and a known MAN who has since
    // mounted also credits his vehicle — the member loop below walks men and
    // hulls as separate entries.
    // pushBackUnique, not pushBack: that cross-crediting means one rep can reach
    // the same entry by two routes (its target list holding both a crewed vehicle
    // AND one of its occupants), and a duplicate rep only re-runs the knowsAbout
    // test below for a group that has already answered. The lists hold just the
    // groups that know the entry, so the uniqueness scan is over a handful.
    // _activeGroupKeys rides along: the group key of every entity any spotter knows
    // about. It is the "is this group in contact at all?" gate for the grouping walk
    // below, and it is built HERE because this loop already holds the target OBJECTS —
    // deriving it later from _knownBy's keys would mean an objectFromNetId per entry.
    // Recorded for the hull and crew cross-credits too, not just the target itself: they
    // are what put a mounted man (or a UAV's absent crew) into _knownBy, and a group
    // reachable only by that route must not be gated out.
    // Timed separately under the perf gate. This block is the one large piece of the
    // per-side pass that is NOT per group: it is O(spotter reps x their target lists),
    // paid once per curator side. Without its own line the pass reports a single figure
    // that mixes a fixed per-side cost with a per-in-contact-group one, and the first
    // real RTZ_perf run could not tell them apart — the regression it supported put the
    // fixed term at a physically impossible NEGATIVE value, which is what an
    // unidentifiable split looks like. It also matters more than its size suggests:
    // being per SIDE, this is one of the few costs that genuinely does multiply with the
    // number of manned-curator sides hostile to a given entity.
    private _tInv = 0;
    if (_perf) then { _tInv = diag_tickTime };

    private _knownBy         = createHashMap;
    private _activeGroupKeys = createHashMap;
    {
        private _rep = _x;
        {
            private _tgt = _x;
            (_knownBy getOrDefault [netId _tgt, [], true]) pushBackUnique _rep;
            // Keyed like the buckets (GRP_KEY): the group's own netId. A group with no
            // leader has no bucket, so its key here simply matches nothing.
            private _tgtGrp = group _tgt;
            if (!isNull _tgtGrp) then { _activeGroupKeys set [netId _tgtGrp, true] };

            if (_tgt isKindOf "CAManBase") then {
                private _hull = objectParent _tgt;
                if (!isNull _hull) then {
                    (_knownBy getOrDefault [netId _hull, [], true]) pushBackUnique _rep;
                    private _hullGrp = group _hull;
                    if (!isNull _hullGrp) then { _activeGroupKeys set [netId _hullGrp, true] };
                };
            } else {
                {
                    (_knownBy getOrDefault [netId _x, [], true]) pushBackUnique _rep;
                    private _crewGrp = group _x;
                    if (!isNull _crewGrp) then { _activeGroupKeys set [netId _crewGrp, true] };
                } forEach crew _tgt;
            };
        } forEach (_rep targets [true]);
    } forEach _spotterReps;

    if (_perf) then {
        _acc set [3, (_acc select 3) + (diag_tickTime - _tInv) * 1000];
        _acc set [4, (_acc select 4) + count _spotterReps];
        _acc set [5, (_acc select 5) + count _knownBy];
    };

    // Remote knowledge gates groups in exactly as a local target list does. The reporter
    // already resolved each entity's group key, so no object lookup happens here.
    {
        private _groupKey = _y select 2;
        if (_groupKey != "") then { _activeGroupKeys set [_groupKey, true] };
    } forEach _remote;

    // Union in the group of every LIVE chevron latch on this side. Belt and braces: the
    // latch fires at HARD_THRESHOLD and lasts CHEVRON_LATCH_DURATION (10 s), while
    // `targets [true]` returns anything with knowsAbout > 0 at all, so a latched member
    // falling out of every target list inside that window is close to impossible — but
    // if it did, its group would be gated out and its chevron would vanish early, which
    // is a visible regression rather than the invisible one the gate is allowed. The
    // walk is over THIS SIDE's confirmed contacts (the inner map), not over every side's.
    // A stale groupKey — the group was deleted or emptied inside the window —
    // simply matches no bucket below, and the group is rebuilt from _knownBy on the next
    // pass exactly as it is today.
    //
    // Expired latches are dropped during the same walk. Nothing reads one (FUNC(spotScore)
    // tests the expiry first), and FUNC(pruneStores) only sweeps a side past
    // CHEVRON_LATCH_CAP, so over hours of churn this walk otherwise grew toward that cap
    // every tick. The cap stays as a backstop.
    private _expiredLatches = [];
    {
        if ((_y select 0) > CBA_missionTime) then {
            _activeGroupKeys set [_y select 2, true];
        } else {
            _expiredLatches pushBack _x;
        };
    } forEach _latchMap;
    { _latchMap deleteAt _x } forEach _expiredLatches;

    // The group maps of every side hostile to us, pre-built once per tick by
    // FUNC(collectSides) (GRP_* in script_component.hpp).
    private _hostileGroups = [];
    {
        if ((_spotterSide getFriend _x) < 0.5) then { _hostileGroups pushBack _y };
    } forEach _sideEntities;
    if (_hostileGroups isEqualTo []) exitWith {};

    // ── Select the groups in contact ──────────────────────────────────────
    // The contact gate is applied at GROUP granularity, by walking the (small) set of
    // groups some spotter knows about and looking each key up, instead of walking every
    // hostile ENTITY to rediscover that most of them are out of contact. Groups nobody
    // knows anything about used to be bucketed and then have EVERY member walked
    // (alive, netId, latch lookup) only to score _groupKnows = 0 and produce nothing.
    // `_activeGroupKeys` holds exactly the groups that can score above zero, so the
    // output is identical by construction.
    //
    // The `leader group` + `netId` per hostile entity that used to run here is gone
    // entirely: it is not a question about the observer, so FUNC(collectSides) answers
    // it once per tick in the loops already walking allUnits and vehicles. It was paid
    // once per manned-curator side hostile to the entity — once in a two-curator-side
    // session, twice with a third mutually hostile curator side.
    //
    // ALIAS THE KEY: the inner loop rebinds _x to a side's group map (docs/Knowledge
    // Base/Gotchas.md §2).
    private _groups   = [];
    private _seenKeys = createHashMap;
    {
        private _gk = _x;
        {
            private _tuple = _x get _gk;
            if (isNil "_tuple") then { continue };

            private _prevIdx = _seenKeys get _gk;
            if (isNil "_prevIdx") then {
                _seenKeys set [_gk, count _groups];
                _groups pushBack _tuple;
                continue;
            };

            // Same group reached through TWO hostile side buckets. Real, not defensive:
            // `setCaptive true` (EFUNC(captive,surrenderApply)) makes `side` answer
            // civilian while `group` still answers the unit's real group, so a
            // surrendered man sits in the civilian bucket under his squad's key. The
            // flat union this replaced merged them implicitly; without this a squad with
            // one surrendered member would draw as TWO groups with different anchors,
            // but only for a spotter hostile to both buckets.
            //
            // A NEW tuple, never an in-place append: these tuples are shared across
            // curator sides within the tick, so mutating one would leak this side's
            // merged member list into every later side's pass. GRP_INV resets to []
            // because a different member list is a different anchor, HQ test, men count
            // and echelon amplifier.
            private _prev = _groups select _prevIdx;
            _groups set [_prevIdx, [
                _prev select GRP_LEADER,
                (_prev select GRP_MEMBERS) + (_tuple select GRP_MEMBERS),
                _gk,
                (_prev select GRP_MEN) + (_tuple select GRP_MEN),
                (_prev select GRP_LDRIN) || {_tuple select GRP_LDRIN},
                []
            ]];
        } forEach _hostileGroups;
    } forEach _activeGroupKeys;

    if (_perf) then {
        // `hostile` still means "spottable entities hostile to this side", but it is now
        // summed off the group buckets rather than off a flat union that no longer
        // exists. Same population: everything in a bucket reached it through a group.
        private _hostile = 0;
        { { _hostile = _hostile + count (_y select GRP_MEMBERS) } forEach _x } forEach _hostileGroups;
        _acc set [0, (_acc select 0) + _hostile];
        _acc set [1, (_acc select 1) + count _groups];
    };

    _handoff append [_remote, _knownBy, _groups, _latchMap, _lastSeenMap];
};

if (_perf) then {
    private _ms = (diag_tickTime - _t0) * 1000;
    _acc set [6, (_acc select 6) + _ms];
    ["spotSide", _ms, format ["side=%1", _spotterSide]] call EFUNC(core,perfSample);
};
