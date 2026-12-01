#include "script_component.hpp"
/*
 * Author: Maxim
 * Resolves one detection tick's SIDE picture for FUNC(spotCheck): which sides have a
 * manned curator, every spottable hostile candidate bucketed by side AND BY GROUP, and
 * one representative spotter per local AI group on each side that has a curator.
 *
 * Only the curator half runs here. The bucketing walks over allUnits and vehicles run
 * in FUNC(classifyEntities), a slice per frame, filling the two maps this returns
 * empty; the comments below on the classification describe that function's loops.
 *
 * Split out of FUNC(spotCheck) because it runs exactly ONCE per tick, whereas the
 * detection loop it feeds runs per group per curator side — so the extra `call` is
 * free here, and it keeps the hot loop readable. Everything in this file is
 * O(curators + allUnits + vehicles); nothing in it is per-contact.
 *
 * THE GROUP BUCKETING IS THE POINT OF THAT SPLIT, not a convenience. FUNC(spotCheck)
 * used to union the hostile side buckets into one flat array and then walk it doing
 * `leader group` + `netId` per entity — once per curator side hostile to that entity.
 * Which group an entity is in is not a question about the observer, so it is answered
 * here, once, in the loops that were already walking those two engine lists. The
 * per-side pass then selects ready-made tuples out of these maps by key. See the GRP_*
 * block in script_component.hpp for the tuple layout, the sharing rule, and the exact
 * statement of how often the old shape paid — the previous comments overstated it.
 *
 * Every map returned is keyed on the SIDE OBJECT, not on `str side`. Side is a legal
 * HashMap key (Gotchas §3 lists it among Number/Bool/Array/String/Namespace/NaN/Code/
 * Side/Config entry), and the string form cost one `str` allocation per entity per
 * tick across both engine lists below — squarely the per-entity-per-tick `str` that
 * CLAUDE.md rules out on a mission running for hours. FUNC(spotCheck) still derives
 * one string per curator SIDE for its latch and callout keys, which is a handful per
 * tick rather than one per unit.
 *
 * Mutates GVAR(spotResendPlayers): a player's pending resync request is retired HERE,
 * on the first tick that player resolves to a targetable curator, and folded into that
 * destination's own force flag. Retiring at the point of resolution — rather than
 * consuming a global flag at the top of the pass — is what lets a request that arrived
 * before the mission assigned the curator module still be honoured (FUNC(spottingSystem)).
 *
 * Arguments:
 * 0: Curator logic modules to consider (already null-filtered) <ARRAY>
 * 1: Global force-resend flag for this tick, folded into each curator's own flag <BOOL>
 * 2: Diagnostic logging on (RTZ_debug) — also forces the classification pass to run
 *    with no curator resolved, so the logged spotter-group count is real <BOOL>
 *
 * Return Value:
 * [
 *   0: side → curator tuples [curator, player, curatorNetId, forceResend] <HASHMAP>,
 *   1: side → HashMap(group netId → group tuple, GRP_* indices) <HASHMAP>,
 *   2: side → HashMap(group netId → representative spotter unit) <HASHMAP>
 * ] <ARRAY>
 *
 * Example:
 * ([_curators, _forceResend, _dbg] call rtz_spotting_fnc_collectSides) params ["_bySide", "_sideEntities", "_sideSpotterReps"];
 *
 * Public: No
 */

params ["_curators", "_forceResend", "_dbg"];


// ── Group manned curators by side ────────────────────────────────────────────
// Resolved BEFORE the unit/vehicle classification so a tick with no manned curator —
// vacant Zeus slots, a headless-only setup — skips the O(allUnits + vehicles)
// bucketing entirely.
// Only PLAYER-manned curators can be spotters — a live player object is required as
// the CBA_fnc_targetEvent destination. Headless curators are skipped entirely, and so
// are curator modules still bound to a departed player: a playable Zeus slot whose AI
// is not disabled leaves the unit object behind, so getAssignedCuratorUnit keeps
// returning a non-null, server-local, NON-player body. `owner` of that body is 2, so an
// isNull-only guard would route every one of that curator's spots to the server — a
// silent no-op on a dedicated server (whose keys then never age out of the active-spot
// map), but on a listen server the host has the receivers registered and would render a
// departed curator's entire contact picture as its own. isPlayer is the same test
// FUNC(remoteControlIndicator) already uses, and `isPlayer objNull` is false, so it
// subsumes the null check.
// Same-side curators share the same spotter pool and see the same hostiles, so the
// entire knowsAbout matrix is computed once per side and emitted to each.
// The player's netId is resolved here for the pending-resync lookup but is NOT carried:
// it used to ride along so every signature could be suffixed with it, which
// FUNC(emitSpot) now detects directly as a recipient change instead.
private _bySide = createHashMap;
{
    private _player = getAssignedCuratorUnit _x;
    if (!isPlayer _player) then { continue };
    private _curatorSide = side _player;
    private _playerId    = netId _player;

    private _pending = _playerId in GVAR(spotResendPlayers);
    if (_pending) then { GVAR(spotResendPlayers) deleteAt _playerId };

    (_bySide getOrDefault [_curatorSide, [], true])
        pushBack [_x, _player, netId _x, _forceResend || _pending];
} forEach _curators;

// Publish the manned-curator sides whenever the set changes: FUNC(spottingOwner) on
// every other machine reads only its groups on these sides. Compared as sets, since
// HashMap key order is not stable.
private _sides = keys _bySide;
// setVariable with the public flag, not publicVariable: it persists for late joiners
// (docs/Gotchas.md §4), and a curator who joins mid-mission must still get the list.
if ((_sides - GVAR(spotterSides)) isNotEqualTo [] || {(GVAR(spotterSides) - _sides) isNotEqualTo []}) then {
    missionNamespace setVariable [QGVAR(spotterSides), _sides, true];
};

// ── Classify every unit and vehicle ONCE per tick ────────────────────────────
// _sideEntities:    side → HashMap(group netId → group tuple) over that side's spottable
//                   candidates (alive, non-player; locality NOT filtered: knowsAbout only
//                   requires the SPOTTER to be local, and targets may sit on a client,
//                   e.g. under curator remote control).
//
//                   A GROUP CAN STRADDLE TWO SIDE BUCKETS, and in this mod routinely
//                   does. The buckets key on `side _x` while the grouping keys on
//                   `netId (leader group _x)`, and `setCaptive true` — which
//                   EFUNC(captive,surrenderApply) calls on every surrender — makes
//                   `side` answer CIVILIAN while `group` still answers the unit's real
//                   group. So a surrendered rifleman lands in the civilian bucket under
//                   his OPFOR squad's key. FUNC(spotCheck) therefore merges by key when
//                   it selects, rather than assuming one bucket per group; the flat
//                   union it replaced merged them implicitly, and dropping that would
//                   have split one squad into two group icons with different anchors.
// _sideSpotterReps: side → HashMap(group netId → representative unit), collected ONLY
//                   for sides that actually have a manned curator (_bySide keys) — no
//                   other side's knowledge is ever queried, so building its rep map
//                   would be pure waste.
//                   Target knowledge is stored per GROUP, so one member answers
//                   knowsAbout for the whole group; crewed vehicles are covered by their
//                   effective commander (a vehicle's knowledge IS its crew group's), and
//                   empty vehicles — which know nothing — drop out. `local` keeps the
//                   knowsAbout source server-local, because knowsAbout answers only
//                   where the spotter is; AI local to any other machine (curator-
//                   spawned, or in a player-led group) is reported by that machine's
//                   FUNC(spottingOwner) and merged in FUNC(spotCheck). Spotter units
//                   are drawn from ALL server-local AI (not just
//                   curatorEditableObjects) so that dynamically-spawned units are
//                   never missed due to editable-object list lag.
// Men and vehicles are looped separately — allUnits is all CAManBase, so the men's loop
// needs no kind checks and no merged array is allocated (it does re-test alive: it walks
// a snapshot, see FUNC(classifyEntities)). Buckets are
// fetched with get + isNil (not getOrDefault) so the default array/hashmap isn't
// allocated per entity on the hit path. Units with simulation disabled are skipped
// entirely — neither spottable (they present no meaningful target) nor usable as a
// spotter rep.
private _sideEntities    = createHashMap;
private _sideSpotterReps = createHashMap;

// The walks over allUnits and vehicles that fill these two maps run in FUNC(classifyEntities),
// a slice per frame (see there). A tick with no manned curator skips them: with _bySide
// empty nothing downstream would ever read the result. RTZ_debug forces them so the
// per-curator resolution log can report a real spotter-group count.
[_bySide, _sideEntities, _sideSpotterReps]
