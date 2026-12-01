#include "script_component.hpp"
/*
 * Author: Maxim
 * One curator side's share of a detection tick: the knowledge inversion, the contact
 * gate, the per-group scoring and every spotDetected for that side's curators. Runs on
 * its own frame, one frame per manned-curator side, chained from FUNC(classifyEntities); the
 * frame after the last side runs FUNC(spotFinish). See FUNC(spotCheck) for the design
 * of the pass as a whole — this is its old per-side loop body, unchanged in what it
 * computes.
 *
 * WHY A FRAME PER SIDE. The pass used to run whole in one frame: about 9 ms every
 * detection interval on the server, which on the listen server this mod runs on is
 * the HOST's frame (docs/Performance.md). Split, each frame carries one side's share.
 *
 * The next stage is scheduled FIRST, before any work: an error in this side then
 * costs only this side's spots for one tick (FUNC(spotFinish) retracts what it did
 * not re-confirm), never the tick itself.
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
[FUNC(spotSide), [_state, _i + 1]] call CBA_fnc_execNextFrame;

private _acc  = _state select TICK_PERF;
private _perf = _acc isNotEqualTo [];
private _t0   = 0;
if (_perf) then { _t0 = diag_tickTime };

_state params [
    "_activeSpots", "", "_bySide", "_sideEntities", "_sideSpotterReps", "_remoteKnow",
    "_officerZones", "_currentKeys", "_chevronMemo", "_wedgeByUnit", "_blink"
];

// Read-only sentinels for the "missing" fallbacks, as in FUNC(spotCheck): one each per
// stage, never written into.
private _emptyMap = createHashMap;
private _emptyArr = [];

private _spotterSide = _sides select _i;
// Curators re-tested here: FUNC(collectSides) resolved them on an earlier frame, and a
// player who left since must not be emitted to (FUNC(emitSpot) targets the object).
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
    // _activeGroupKeys rides along: the leader netId of every entity any spotter knows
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
            private _tgtLdr = leader group _tgt;
            if (!isNull _tgtLdr) then { _activeGroupKeys set [netId _tgtLdr, true] };

            if (_tgt isKindOf "CAManBase") then {
                private _hull = objectParent _tgt;
                if (!isNull _hull) then {
                    (_knownBy getOrDefault [netId _hull, [], true]) pushBackUnique _rep;
                    private _hullLdr = leader group _hull;
                    if (!isNull _hullLdr) then { _activeGroupKeys set [netId _hullLdr, true] };
                };
            } else {
                {
                    (_knownBy getOrDefault [netId _x, [], true]) pushBackUnique _rep;
                    private _crewLdr = leader group _x;
                    if (!isNull _crewLdr) then { _activeGroupKeys set [netId _crewLdr, true] };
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
    // already resolved each entity's leader netId, so no object lookup happens here.
    {
        private _ldrId = _y select 2;
        if (_ldrId != "") then { _activeGroupKeys set [_ldrId, true] };
    } forEach _remote;

    // Union in the group of every LIVE chevron latch on this side. Belt and braces: the
    // latch fires at HARD_THRESHOLD and lasts CHEVRON_LATCH_DURATION (10 s), while
    // `targets [true]` returns anything with knowsAbout > 0 at all, so a latched member
    // falling out of every target list inside that window is close to impossible — but
    // if it did, its group would be gated out and its chevron would vanish early, which
    // is a visible regression rather than the invisible one the gate is allowed. The
    // walk is over THIS SIDE's confirmed contacts (the inner map), not over every side's.
    // A stale leaderNetId — the leader died and the group re-formed inside the window —
    // simply matches no bucket below, and the group is rebuilt from _knownBy on the next
    // pass exactly as it is today.
    {
        if ((_y select 0) > CBA_missionTime) then { _activeGroupKeys set [_y select 2, true] };
    } forEach _latchMap;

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

    // Side-level new contact accumulation: one callout per tick fires to all
    // curators on this side when any of them newly spots a group.
    private _sideNewReport = [objNull, [], []];

    {
        private _tuple = _x;
        _tuple params ["", "_members", "_leaderNetId"];

        // ── Side-invariant render facts, resolved at most once per group per TICK ──
        // The anchor resolution, the HQ test, the men count, the NATO symbol, the
        // colour, the echelon amplifier and every member's netId are facts about the
        // spotted group, not about who is looking at it — yet all of them used to be
        // recomputed inside this loop for every curator side that could see the group.
        // FUNC(groupInvariants) answers them once and the tuple carries the answer.
        //
        // The `set` is the ONE sanctioned in-place mutation of a shared tuple: it is an
        // idempotent memo fill, so two sides racing to it (they cannot — this is one
        // unscheduled pass) would write the same bundle. Everything else about a tuple
        // is read-only, because the next curator side is looking at the same array.
        // Stale-object guard: this tuple was built by FUNC(collectSides) on an EARLIER
        // frame, so its leader can have been deleted since — which inside the old
        // single-frame pass could not happen. An error in the invariant build would
        // abort every remaining group on this side, so skip the group for this tick; the
        // next tick rebuilds it from live units. A merely DEAD member is already handled
        // by the alive test in the member loop.
        if (isNull (_tuple select GRP_LEADER)) then { continue };
        private _inv = _tuple select GRP_INV;
        if (_inv isEqualTo []) then {
            _inv = [_tuple] call FUNC(groupInvariants);
            _tuple set [GRP_INV, _inv];
        };
        _inv params [
            "_leader", "_anchorId", "_leaderTex", "_mrkrColor",
            "_sideIdx", "_echelonTex", "_drawGroup", "_memberIds"
        ];
        // The anchor can be a fallback member (FUNC(groupInvariants)), deleted since too.
        if (isNull _leader) then { continue };

        // Team awareness, computed ONCE for all curators on this side, ONE
        // knowsAbout per (spotter group, member):
        //   _groupKnows — best knowsAbout across members (knows the GROUP) → group icon.
        //   _chevrons   — members known individually (knowsAbout the UNIT >= HARD) → chevron each.
        private _groupKnows  = 0;
        private _grpReporter = objNull;   // spotter unit that best knows this group
        private _chevrons    = [];        // [member, memberNetId]
        {
            private _member = _x;
            if !(alive _member) then { continue };
            // Parallel to _members and resolved with the group's other invariants — a
            // netId is fixed for the life of the object, and this used to be an engine
            // call per alive member per curator side.
            private _memberId = _memberIds select _forEachIndex;
            // Sticky chevron latch: a member that crossed HARD_THRESHOLD recently
            // skips the knowsAbout loop entirely for CHEVRON_LATCH_DURATION seconds —
            // that per-spotter loop is the expensive part of this pass, and a unit
            // just confirmed spotted is assumed still known for a short memory window
            // rather than re-verified every tick.
            // The latched spotter must still be alive: it is reused below as the
            // group's callout author (_grpReporter), and a dead unit cannot
            // sideChat — the report would be consumed by the cooldown and never
            // heard. A dead latch falls through to the full knowsAbout scan,
            // which only ever draws from the live _spotterReps.
            // Bare get/set on this side's inner map — no key to build. The stored
            // leaderNetId is what the contact gate above reads; it is this group's key,
            // which is in hand here and nowhere cheaper.
            private _latch  = _latchMap get _memberId;
            private _uKnows = 0;
            private _uBest  = objNull;
            if (!isNil "_latch" && { (_latch select 0) > CBA_missionTime } && { alive (_latch select 1) }) then {
                _uKnows = HARD_THRESHOLD;
                _uBest  = _latch select 1;
            } else {
                // Only reps whose group has this member (or its hull) on their
                // target list can score above zero — everyone else is skipped.
                {
                    private _k = _x knowsAbout _member;
                    if (_k > _uKnows) then { _uKnows = _k; _uBest = _x; };
                } forEach (_knownBy getOrDefault [_memberId, _emptyArr]);
                // A remote machine's group may know the member better. The reporter
                // is resolved only when it wins, and must be alive: it becomes the
                // callout author, as a local rep would.
                private _r = _remote get _memberId;
                if (!isNil "_r" && {(_r select 0) > _uKnows}) then {
                    private _rRep = objectFromNetId (_r select 1);
                    if (alive _rRep) then { _uKnows = _r select 0; _uBest = _rRep; };
                };
                if (_uKnows >= HARD_THRESHOLD) then {
                    _latchMap set [_memberId, [CBA_missionTime + CHEVRON_LATCH_DURATION, _uBest, _leaderNetId]];
                };
            };
            if (_uKnows > _groupKnows) then { _groupKnows = _uKnows; _grpReporter = _uBest; };
            if (_uKnows >= HARD_THRESHOLD && { _member isKindOf "CAManBase" }) then {
                _chevrons pushBack [_member, _memberId];
            };
        } forEach _members;

        // Nothing known about this group → no icon and (since chevrons need a
        // higher bar than the group) no chevrons either.
        if (_groupKnows < SOFT_THRESHOLD) then { continue };

        // The anchor is the man the group icon is drawn over — FUNC(drawSpots) hangs
        // it directly above him and stems it back down to his body — so his own
        // chevron is a second marker on the same soldier. Drop it.
        //
        // Gated on _drawGroup because that is the flag deciding whether the group icon
        // is drawn at all: a lone infantryman, or a squad worn down to one survivor,
        // gets no group icon, and his chevron is then the ONLY thing marking him.
        //
        // His officer zone moves onto the group payload rather than dying with the
        // chevron. The [plantedCenter, radius] pair has only ever ridden the WEDGE
        // payload, so a silently dropped chevron would take an enemy officer's
        // editing-area ring off the Zeus map — and an officer leading his own squad is
        // the ordinary case, not an edge one. Read only when a chevron was actually
        // dropped: an anchor the spotters have not individually identified never had a
        // chevron, so never had a ring to keep.
        private _anchorZone = _emptyArr;
        if (_drawGroup) then {
            private _anchorIdx = _chevrons findIf { (_x select 1) isEqualTo _anchorId };
            if (_anchorIdx > -1) then {
                _chevrons deleteAt _anchorIdx;
                _anchorZone = _officerZones getOrDefault [_anchorId, _emptyArr];
            };
        };

        // The anchor's netId is part of the signature, not just of the spot KEY: the
        // key carries the ORIGINAL leader's netId, while the anchor sent to the client
        // can be a fallback member (see above) that changes as members die. Without it
        // the change-gated send in FUNC(emitSpot) never fires for that swap, and the
        // client keeps drawing on a stale object — whose !alive test then hides the
        // icon of a group that is still very much spotted. _anchorZone rides the
        // signature for the same reason the wedge signature carries its own: planting,
        // re-planting or clearing the area while the anchor stays spotted has to
        // re-send, or the client's ring never updates.
        // An ARRAY, not `str` of one — see the note in the header, and SPOT_SIG_OFF for
        // why that forces isEqualTo on every comparison.
        private _grpBaseSig = [_anchorId, _leaderTex, _mrkrColor, _echelonTex, _anchorZone];

        // Chevron colour and display name — once per member, shared by every curator
        // AND, through _chevronMemo, by every curator SIDE that can see him. Which
        // members reach _chevrons is side-dependent (it comes from _knownBy and this
        // side's latch map); what a chevron for one member LOOKS like is not — the
        // colour, the name, the officer zone and the signature are all properties of the
        // spotted man. A man is in exactly one group, so _mrkrColor and _leaderNetId
        // read inside the block are the same whichever side builds it first.
        //
        // getOrDefaultCall, NOT getOrDefault: SQF evaluates a getOrDefault default
        // EAGERLY, so the plain form would run the whole build on every HIT — which is
        // the opposite of the point. Same trap as the per-tick fallbacks above.
        // The block reads _member/_memberId by CLOSING OVER them, not from `_this`:
        // getOrDefaultCall runs its default with _this set to [key, hashMap]
        // (docs/Gotchas.md §3).
        private _chevronData = _chevrons apply {
            _x params ["_member", "_memberId"];
            _chevronMemo getOrDefaultCall [_memberId, {
                [_member, _memberId, _mrkrColor, _leaderNetId, _officerZones, _emptyArr] call FUNC(chevronEntry)
            }, true]
        };

        // Emit to each curator on this side with their own spot key and target player.
        {
            _x params ["_curator", "_player", "_curId", "_curForce"];

            private _leaderKey = "s_" + _leaderNetId + "_" + _curId;
            _currentKeys set [_leaderKey, true];
            [
                _leaderKey,
                [MKR_PREFIX + _leaderKey, _leader, _leaderTex, _mrkrColor, true, _echelonTex, _sideIdx, _leaderNetId, "", _anchorZone, _anchorId],
                _grpBaseSig,
                _player, _activeSpots, _drawGroup, _curForce
            ] call FUNC(emitSpot);

            // Chevrons: one per individual the team knows well (knowsAbout the unit).
            {
                _x params ["_member", "_memberId", "_wedgeColor", "_memberName", "_zone", "_wedgeBaseSig"];

                private _wedgeKey  = "w_" + _memberId + "_" + _curId;
                private _wedgeMrkr = MKR_PREFIX + _wedgeKey;
                _currentKeys set [_wedgeKey, true];
                [
                    _wedgeKey,
                    [_wedgeMrkr, _member, WEDGE_TEXTURE, _wedgeColor, false, "", _sideIdx, _leaderNetId, _memberName, _zone, _memberId],
                    _wedgeBaseSig,
                    _player, _activeSpots, true, _curForce
                ] call FUNC(emitSpot);

                // Register this wedge so the FiredMan handler can flash it white. Skipped
                // wholesale when the blink is switched off (GVAR(enableFireBlink)) — this
                // is the producing side of that setting and where the cost actually is:
                // one entry per chevron per watching curator, rebuilt every pass, plus a
                // targeted network event per shot for each of them.
                if (_blink) then {
                    (_wedgeByUnit getOrDefault [_memberId, [], true]) pushBack [_wedgeMrkr, _player];
                };
            } forEach _chevronData;

        } forEach _curatorsData;

        if (_perf) then { _acc set [2, (_acc select 2) + count _chevronData] };

        // Radio callout fires when this group is positively identified — best
        // knowsAbout >= HARD, the engine's own "freshly spotted / confirmed" value.
        // GVAR(spotGroupLastSeen) (keyed side+leader) holds the last time this side
        // had this group confirmed and is refreshed on EVERY tick it stays confirmed,
        // so a group under continuous observation is announced exactly once; only a
        // group that drops out of confirmed contact for GROUP_CALLOUT_COOLDOWN and is
        // then re-acquired reports again. Seeded at -1e10 so a group never yet seen
        // fires immediately.
        // Gating at HARD rather than SOFT keeps "Contact!" to genuine sightings: the
        // group icon (SOFT) still appears for merely-heard/decaying contacts, but the
        // audio callout only sounds on confirmation, when the first chevron shows.
        // Refreshing at the same HARD bar is what makes the gap meaningful — a group
        // that decays to heard-only and is later re-confirmed reports again, whereas
        // refreshing at SOFT would let a long-heard group cross HARD in silence.
        // The gap — not new-spot detection — dedupes, so a contact that ramps up
        // gradually (1.0 → 1.5 over several ticks) is still announced when it crosses.
        if (_groupKnows >= HARD_THRESHOLD) then {
            private _lastSeen = _lastSeenMap getOrDefault [_leaderNetId, -1e10];
            _lastSeenMap set [_leaderNetId, CBA_missionTime];
            if (CBA_missionTime - _lastSeen >= GROUP_CALLOUT_COOLDOWN) then {
                (_sideNewReport select 1) pushBackUnique ([_leader] call FUNC(contactCategory));
                // Claim the author slot while it is still unfilled OR holds a unit
                // that has since died (alive objNull is false, so this covers both).
                // Testing `alive` rather than `isNull` keeps one group's casualty
                // from poisoning the whole side's report: a later group with a live
                // spotter takes the slot over, and the position follows the author
                // so the callout always names the group it came from.
                if (!alive (_sideNewReport select 0) && { alive _grpReporter }) then {
                    // Representatives are always men (crew are represented by their
                    // effective commander), so the reporter can sideChat directly.
                    _sideNewReport set [0, _grpReporter];
                    _sideNewReport set [2, getPos _leader];
                };
            };
        };

    } forEach _groups;

    // ── Notify all curators on this side of new contacts ──────────────
    // One call for the whole side: the location lookup and phrasing are
    // computed once, so same-side curators hear the identical report.
    _sideNewReport params ["_reporter", "_reportCats", "_contactPos"];
    // alive, not just !isNull: a corpse is a valid object but sideChat on it is silent.
    // In practice this never fails when _reportCats is non-empty — representatives come
    // from allUnits (alive-only) and the chevron latch verifies `alive` before reusing
    // its spotter — so the case is a guard, not a lost report. Were it to fail, those
    // groups' last-seen stamps have already been refreshed, so they would stay silent
    // until they drop out of confirmed contact for GROUP_CALLOUT_COOLDOWN.
    if (_reportCats isNotEqualTo [] && { alive _reporter }) then {
        [_reporter, _reportCats, _curatorsData apply { _x select 1 }, _contactPos] call FUNC(spotCallout);
    };
};

if (_perf) then {
    private _ms = (diag_tickTime - _t0) * 1000;
    _acc set [6, (_acc select 6) + _ms];
    ["spotSide", _ms, format ["side=%1", _spotterSide]] call EFUNC(core,perfSample);
};
