#include "script_component.hpp"
/*
 * Author: Maxim
 * Starts one server-side spot-detection tick. Called on interval by the CBA
 * perFrameHandler registered in FUNC(spottingSystem); runs unscheduled.
 *
 * SPREAD OVER FRAMES. The whole pass used to run in one frame — about 9 ms every
 * detection interval, which on a listen server is the host's own frame
 * (docs/Performance.md). It now runs as a chain, one stage per frame:
 *   this function   — the remote-knowledge merge and FUNC(collectSides)'s curators;
 *   FUNC(classifyEntities) — the allUnits/vehicles bucketing, a slice per frame;
 *   FUNC(spotSide) + FUNC(spotScore) — two frames per manned-curator side;
 *   FUNC(spotFinish) — retraction, blink lists, pruning; releases the tick.
 * The stages share one state array (TICK_* in script_component.hpp). What the tick
 * computes is unchanged; what the split costs is that objects collected in the first
 * frame can be deleted or players gone by a later one, which the later stages re-test.
 * A tick spans about 2 + ceil(entities / SPOT_CLASSIFY_SLICE) + 2 x sides frames, a
 * small fraction of the detection interval.
 * GVAR(spotTickStarted) marks a tick in flight so FUNC(spottingSystem) does not start
 * another over it.
 *
 * Performance architecture:
 *  - Target knowledge in Arma is stored PER GROUP (every member's knowsAbout returns
 *    the group's value), so the server queries ONE representative unit per local AI
 *    group instead of every unit — the knowsAbout matrix shrinks from units x hostiles
 *    to groups x hostiles.
 *  - Manned curators are resolved FIRST; with none, the tick skips straight to
 *    icon cleanup. Otherwise all units + vehicles are classified into per-side,
 *    per-GROUP buckets once per tick (spotter reps only for sides that actually have a
 *    curator); curators on the same side share one detection pass. That whole
 *    once-per-tick pass lives in FUNC(collectSides).
 *  - NOTHING SIDE-INVARIANT IS COMPUTED IN THE PER-SIDE LOOP. Which group an entity is
 *    in, what symbol and colour that group takes, how many men it holds, what its
 *    echelon amplifier is, its members' netIds and what each member's chevron looks
 *    like are all facts about the SPOTTED, not about the observer — so they are
 *    resolved once per tick and read back by every later curator side.
 *    FUNC(collectSides) does the grouping; FUNC(groupInvariants) fills the per-group
 *    bundle lazily on first use; a tick-scoped memo covers the per-member chevron
 *    tuples. What stays per side is exactly what depends on the observer: the
 *    knowsAbout scores, which members cross the thresholds, the latch and callout
 *    state, and the anchor's officer zone.
 *  - The knowledge matrix is INVERTED via the `targets` command: one engine call
 *    per spotter group returns every enemy that group already has on its target
 *    list (the same group-level store knowsAbout reads), so the per-member
 *    knowsAbout loop only runs over the groups that actually know the member —
 *    O(spotterGroups + contacts) instead of O(spotterGroups × hostiles).
 *  - spotDetected is only sent when the rendered payload actually changes. The change
 *    signature embeds the destination player's netId, so a curator module handed to a
 *    DIFFERENT player re-sends on its own. It does NOT cover a rejoin into the same
 *    slot: Arma hands the returning player the same unit object, so the netId — and
 *    every signature built from it — compares equal and nothing re-sends. JIP and
 *    rejoin recovery therefore rest on the client's QGVAR(spotResync) request, fired
 *    once its handlers are registered; that same request closes the "event sent
 *    before the client registered" race. The request is held per-player in
 *    GVAR(spotResendPlayers) and retired only when that player resolves to a
 *    targetable curator, so it survives a mission that assigns the curator module
 *    some ticks after the client asked (see FUNC(spottingSystem)).
 *  - Per-class config lookups (display names, NCO/HQ name tests, NATO symbol
 *    suffixes) are cached for the whole mission; chevron colours/names are
 *    pre-resolved server-side and shipped in the payload so the client Draw3D
 *    does no config or group traversal per frame.
 *  - Hostile groups NO spotter has any knowledge of are skipped before their members
 *    are ever walked. `targets` above already answers "which entities does any spotter
 *    group know about", so the leader key of each is collected into _activeGroupKeys as
 *    that pass runs — plus the leader of every live chevron latch on this side. A group
 *    outside that set scores _groupKnows = 0, fails the SOFT_THRESHOLD test and produces
 *    nothing, so the skip is behaviour-identical BY CONSTRUCTION; what it saves is the
 *    whole per-member loop (alive + latch lookup, per man) for every enemy group
 *    currently out of contact, which on a 200-500 AI mission is most of them.
 *    The gate is applied by walking _activeGroupKeys — the small set — and looking each
 *    key up in the hostile sides' pre-built group maps, NOT by walking every hostile
 *    entity to rediscover that most of them are out of contact. The `leader group` +
 *    `netId` per entity that used to answer "which group is this hostile in" is gone
 *    from this pass entirely: it is not a question about the observer, so
 *    FUNC(collectSides) answers it once per tick in the loops already walking allUnits
 *    and vehicles.
 *  - Once a member's knowsAbout crosses HARD_THRESHOLD (its chevron is shown),
 *    that result is latched per (spotter side, unit) for CHEVRON_LATCH_DURATION
 *    seconds: the per-spotter knowsAbout loop — the O(spotterReps) part of this
 *    pass — is skipped entirely for that unit while the latch is live, and its
 *    contribution to the group's aggregate knowledge is assumed unchanged. This
 *    trades a short (10s) lag in noticing a spotted unit go fully unknown again
 *    for not re-running the expensive check on every already-confirmed contact
 *    every tick.
 *  - The latch and callout-gate stores are NESTED, side object → HashMap(netId → …),
 *    resolved once per curator side. They used to be flat maps under a
 *    (str side + "_" + netId) key built per member per tick — see the store comments in
 *    FUNC(spottingSystem) for why that had to go.
 *  - HOW OFTEN THE PER-SIDE LOOP REALLY REPEATS WORK, stated exactly because this
 *    comment used to get it wrong (it claimed "two to four times, with curators
 *    typically on opposing sides"). The loop runs once per manned-curator side, but each
 *    pass unions only the sides HOSTILE to that spotter, so a given entity is touched
 *    once per MANNED-CURATOR SIDE HOSTILE TO IT — not once per curator, and not once per
 *    curator side. A straight two-curator-side session therefore touched each entity
 *    exactly once and carried no multiplier at all; a third mutually hostile curator
 *    side makes it twice. Both figures assume a curator is actually manning that side:
 *    AI-only factions never appear in _bySide. That is the number any future
 *    optimisation here has to be weighed against.
 *  - Payload signatures are ARRAYS compared with isEqualTo, not `str` of the same.
 *    They exist purely to answer "did this payload change?", and building a string
 *    to answer it meant one throwaway allocation per group AND per chevron on every
 *    tick — the per-entity-per-tick `str` CLAUDE.md rules out — to express a
 *    comparison the array does natively. Note that ==/!= REJECT arrays outright in
 *    SQF, so every signature comparison must be isEqualTo (see SPOT_SIG_OFF).
 *
 * Tunables (GROUP_CALLOUT_COOLDOWN, SOFT/HARD_THRESHOLD, MKR_PREFIX,
 * WEDGE_TEXTURE, WEDGE_ALPHA) are #defined in script_component.hpp.
 *
 * Arguments:
 * 0: Active-spots map, spotKey → [markerName, spotterPlayer, payloadSignature] — mutated <HASHMAP>
 *    spotKey = "s_"/"w_" + (netId spottedUnit/leader) + "_" + (netId spotterCurator)
 *
 * Return Value:
 * None
 *
 * Example:
 * [_activeSpots] call rtz_spotting_fnc_spotCheck
 *
 * Public: No
 */

params ["_activeSpots"];

// Profiling gate (EFUNC(core,perfSample)), read ONCE per pass. This is the largest
// server-side cost in the mod and the first thing anyone tuning it needs a number for;
// the counters gathered under this flag also separate "scales with unit count" from
// "scales with curator sides x hostiles", which is the question the shape of a drop
// turns on. Everything it guards is skipped outright when off.
private _perf = GETMVAR(RTZ_perf,false);
private _t0   = 0;
if (_perf) then { _t0 = diag_tickTime };
GVAR(spotTickStarted) = CBA_missionTime;

// The next fire-blink lookup, built from scratch each tick by FUNC(spotSide) for units
// still wedge-spotted and swapped in whole by FUNC(spotFinish) — unless the blink is
// switched off, in which case it stays empty and the FiredMan handler in
// FUNC(spottingSystem) finds nothing to send. The createHashMap itself is
// unconditional: it is one allocation per TICK, and leaving a stale map behind when the
// setting is flipped off mid-mission would keep flashing icons for units that have since
// stopped being spotted.
private _wedgeByUnit = createHashMap;
private _blink = GETGVAR(enableFireBlink,true);

// Consume the GLOBAL force-resend flag (set at mission start, and by any bare
// QGVAR(spotResync)). The per-player pending requests in GVAR(spotResendPlayers)
// are NOT consumed here — FUNC(collectSides) retires each one individually, at the
// moment its player resolves to a targetable curator, so a request that arrived before
// the mission assigned that curator's module survives until it can be honoured.
private _forceResend = GVAR(spotForceResend);
GVAR(spotForceResend) = false;

// Curator logic modules are not units — alive always returns true even after
// the module is removed. Use !isNull to detect genuinely deleted curators.
private _curators = allCurators select { !isNull _x };

// Diagnostic toggle, read once per tick. FUNC(collectSides) both logs under it and
// forces its classification pass to run when it is set, so the logged spotter-group
// count is real even with no curator resolved.
private _dbg = GETMVAR(RTZ_debug,false);

// One shared empty map / empty array for every "missing" fallback in this stage. SQF
// evaluates getVariable / getOrDefault arguments EAGERLY, so spelling `createHashMap` or
// `[]` inline allocated and immediately discarded one per call — on the array cases below
// that is once per member and once per chevron, every tick, which is exactly the kind of
// per-entity-per-tick allocation the rest of this component is written to avoid.
// Safe to share because every use only ever READS the result (a getOrDefault, a count, a
// values, an isNotEqualTo, or a verbatim ride along a network payload), so no caller can
// write into either sentinel. Treat both as strictly read-only.
private _emptyMap = createHashMap;
private _emptyArr = [];

// ── Remote knowledge, merged once per tick ─────────────────────────────────
// side → (entityNetId → [knowsAbout, repNetId, leaderNetId]), the best answer across
// every machine's latest report (FUNC(spottingOwner)). Reports older than
// SPOT_REPORT_TTL are dropped here — a machine that disconnected or stopped reporting
// must not keep its last picture alive. Bounded by the connected machines, and each
// report by what that machine's groups currently know.
private _remoteKnow = createHashMap;
private _ttl        = SPOT_REPORT_TTL((GETGVAR(spotCheckInterval,3)) max 1);
private _expired    = [];
{
    _y params ["_receivedAt", "_bySide"];
    if (CBA_missionTime - _receivedAt > _ttl) then { _expired pushBack _x; continue };
    {
        private _merged = _remoteKnow get _x;
        if (isNil "_merged") then {
            _merged = createHashMap;
            _remoteKnow set [_x, _merged];
        };
        {
            private _prev = _merged get _x;
            if (isNil "_prev" || {(_y select 0) > (_prev select 0)}) then { _merged set [_x, _y] };
        } forEach _y;
    } forEach _bySide;
} forEach GVAR(remoteKnowledge);
{ GVAR(remoteKnowledge) deleteAt _x } forEach _expired;

// Officer editing-area zones (officerNetId → [plantedCenter, radius]),
// published by rtz_officer (see fnc_applyArea) — a plain cross-addon global,
// not a GVAR, since rtz_spotting has no dependency on rtz_officer. Read once
// per tick (not per member) and looked up per already-iterated chevron below;
// defaults to an empty map when rtz_officer isn't loaded or its zoning
// system is off, so this costs one hashmap read and is otherwise a no-op.
// The stored center is where the area was PLANTED — rtz_officer areas never
// move once placed (see EFUNC(officer,monitorAreas)) — so the ring the client
// draws from it marks the ground the enemy Zeus can actually edit, not
// wherever the officer has since wandered.
//
// The [center, radius] pairs read out of this map ride into the payload signatures
// below BY REFERENCE, so this pass depends on rtz_officer never mutating one in place.
// It does not: EFUNC(officer,applyArea) always `set`s a freshly built array and
// `deleteAt`s to clear it, so a re-plant produces a NEW array and the isEqualTo
// comparison in FUNC(emitSpot) sees the change. Were that ever to become an in-place
// write, every signature holding the pair would silently track the mutation, compare
// equal to itself, and the client's ring would never update — the one non-obvious
// invariant the array signatures rest on.
private _officerZones = GETMVAR(RTZ_officerZoneMap,_emptyMap);

// ── The tick's side picture ───────────────────────────────────────────────
// Manned curators grouped by side, hostile candidates bucketed by side, and one
// representative spotter per local AI group on each side that has a curator. All three
// maps are keyed on the SIDE OBJECT — see FUNC(collectSides) for why that matters.
([_curators, _forceResend, _dbg] call FUNC(collectSides))
    params ["_bySide", "_sideEntities", "_sideSpotterReps"];

// HashMap used as a set for O(1) "is this spot still active?" checks.
// Declared before the detection pass so the cleanup always runs, even when
// there are no spotters this tick (all killed) — stale icons must be cleared.
private _currentKeys = createHashMap;

// memberNetId → that member's finished chevron tuple, for THIS TICK only. A chevron's
// look is a property of the spotted man, so a member visible to two hostile curator
// sides is built once instead of once each. Scoped to the pass and dropped with it, so
// unlike the mission-lifetime stores it needs no entry in FUNC(pruneStores).
private _chevronMemo = createHashMap;

// ── Hand the tick on ───────────────────────────────────────────────────────
// Sides by index over a snapshot of the keys, one per frame (FUNC(spotSide)); with no
// manned side the next frame goes straight to FUNC(spotFinish), which still retracts.
private _state = [
    _activeSpots, keys _bySide, _bySide, _sideEntities, _sideSpotterReps, _remoteKnow,
    _officerZones, _currentKeys, _chevronMemo, _wedgeByUnit, _blink,
    // TICK_PERF: [hostile, groups, chevrons, invertMs, reps, known, totalMs, classifyMs]
    if (_perf) then { [0, 0, 0, 0, 0, 0, 0, 0] } else { [] },
    // TICK_UNITS / TICK_VEHS: what FUNC(classifyEntities) walks, snapshotted now so the
    // slices see each entity once. Left empty with no manned curator — nothing would
    // read the buckets — unless RTZ_debug wants the real spotter-group count.
    if (count _bySide > 0 || _dbg) then { allUnits } else { [] },
    if (count _bySide > 0 || _dbg) then { vehicles } else { [] },
    _dbg
];
if (_perf) then {
    private _ms = (diag_tickTime - _t0) * 1000;
    (_state select TICK_PERF) set [6, _ms];
    ["spotStart", _ms] call EFUNC(core,perfSample);
};
[FUNC(classifyEntities), [_state, 0]] call CBA_fnc_execNextFrame;
