#include "script_component.hpp"
/*
 * Author: Maxim
 * Entry point for the spotting system: tracks when one curator's AI units
 * visually detect any hostile units in the mission. Each spotting Zeus sees 3D
 * world icons (drawIcon3D) above detected enemies in the Zeus cursor view; on
 * first contact the spotting group radios a side-channel contact report.
 *
 * Registers the client half (FUNC(spottingClient)) on machines with a screen,
 * then sets up the server side: shared state, the fire-blink class event
 * handler, the resync listener, and a low-rate CBA perFrameHandler that runs
 * one detection pass (FUNC(spotCheck)) every GVAR(spotCheckInterval) seconds
 * (read live each tick so admins can retune a running mission).
 *
 * The pieces live in:
 *   FUNC(spotCheck)       — one full server detection pass
 *   FUNC(spottingClient)  — per-player icon stores, event receivers, resync
 *   FUNC(drawSpots)       — per-frame Zeus-view icon renderer, driven by
 *                           rtz_core's frame loop
 *   FUNC(unitMarker)      — NATO symbol classification for a group leader
 *   FUNC(echelonTex)      — echelon/size amplifier texture
 *   FUNC(emitSpot)        — signature-gated spotDetected/spotLost send
 *   FUNC(spotCallout)     — radio contact-report dispatch
 *   FUNC(contactCategory) — human-readable contact category
 *
 * Arguments:
 * None
 *
 * Return Value:
 * None
 *
 * Example:
 * call rtz_spotting_fnc_spottingSystem
 *
 * Public: No
 */

// ─────────────────────────────────────────────────────────────────────────────
// SERVER — resync listeners (registered BEFORE the client half runs)
// ─────────────────────────────────────────────────────────────────────────────
// Two force-resend channels, both consumed by FUNC(spotCheck):
//
//   GVAR(spotForceResend)   — global one-shot, every curator re-sent next tick.
//     Starts true (the first tick sends everything as new anyway).
//
//   GVAR(spotResendPlayers) — playerNetId → true, a per-destination pending
//     request. Each client fires QGVAR(spotResync) with its own player object once
//     its event handlers are registered. This is the ONLY recovery path for a
//     rejoin into the same slot: the returning player keeps his unit object, so he
//     is neither a new recipient nor a changed payload, and the change-gated send
//     never fires (see FUNC(emitSpot)).
//
// The per-player channel exists because the global flag is consumed on the very
// next tick regardless of who was resolvable. A client fires its request from
// CBA_settingsInitialized, but the mission may not assign it a curator module until
// several ticks later (script-granted Zeus, BIS_fnc_moduleCurator on connect) — the
// global flag would be spent on a pass that did not include that player at all, and
// nothing would ever re-send. A pending per-player entry is instead retired only
// once that player actually resolves to a targetable curator, so the request cannot
// be burned early. A bare QGVAR(spotResync) with no player still sets the global
// flag, so any other caller keeps the old behaviour.
//
// This block sits above the client fork deliberately: on a listen server
// CBA_fnc_serverEvent runs locally and immediately, so the host's own
// QGVAR(spotResync) — fired at the tail of FUNC(spottingClient) — would be dropped
// on the floor if the handler were still registered further down the file.
if (isServer) then {
    GVAR(spotForceResend)   = true;
    GVAR(spotResendPlayers) = createHashMap;

    [QGVAR(spotResync), {
        params [["_player", objNull]];

        if (!isPlayer _player) exitWith { GVAR(spotForceResend) = true };
        GVAR(spotResendPlayers) set [netId _player, true];
    }] call CBA_fnc_addEventHandler;
};

// Runs on every machine with a screen: MP clients, listen-server host, and
// singleplayer (where isServer and hasInterface are both true). Guarded here,
// at the fork — FUNC(spottingClient) carries no guard of its own.
if (hasInterface) then {
    call FUNC(spottingClient);
};

// Every other machine reports what its local AI knows, and forwards its spotted
// units' shots — the server can read neither for AI that is not local to it.
if (!isServer) exitWith {
    call FUNC(spottingOwner);
};

// ─────────────────────────────────────────────────────────────────────────────
// SERVER — state
// ─────────────────────────────────────────────────────────────────────────────

// Fire-blink lookup, rebuilt by every detection tick and swapped in whole at its end:
// netId(spottedUnit) → [[wedgeMarker, spotterPlayer], …] for units currently
// wedge-spotted. The FiredMan handler reads it to know who, if anyone, is
// watching the shooter.
GVAR(wedgeByUnit)        = createHashMap;
GVAR(blinkThrottle)      = createHashMap;   // netId → last blink-send time (rate limiter)
GVAR(spotDebugLast)      = createHashMap;   // curatorNetId → last-logged resolution sig (diagnostic, on-change only)
GVAR(markerSuffixCache)  = createHashMap;   // "m"/"v" + class → NATO symbol suffix, mission-lifetime (fnc_unitMarker)
// (sidePrefix + suffix) → finished NATO texture path, mission-lifetime. The
// SUFFIX lookup above was already cached, but the `format` that turns it into a
// path was not, so every spotted group rebuilt the same handful of strings on
// every detection pass. There are only ~3 prefixes × ~13 suffixes, so this
// saturates within seconds and never grows again (fnc_unitMarker).
GVAR(markerTexCache)     = createHashMap;

// Remote knowledge (FUNC(spottingOwner)), merged into the detection pass by
// FUNC(spotCheck):
//   GVAR(remoteKnowledge) — ownerId → [receivedAt, side → (entityNetId →
//                           [knowsAbout, repNetId, leaderNetId])]. One entry per
//                           reporting machine, replaced on every report and dropped
//                           once older than SPOT_REPORT_TTL, so it is bounded by the
//                           number of connected machines.
//   GVAR(blinkWatchSent)  — ownerId → the sorted netIds last pushed to it for the
//                           fire-blink (QGVAR(blinkWatch)).
// GVAR(spotterSides), the sides that have a manned curator, is published by
// FUNC(collectSides) so reporters know which of their groups to read.
GVAR(remoteKnowledge) = createHashMap;
GVAR(blinkWatchSent)  = createHashMap;
missionNamespace setVariable [QGVAR(spotterSides), [], true];

[QGVAR(knowledgeReport), {
    params ["_ownerId", "_payload"];
    private _bySide = createHashMap;
    {
        _x params ["_side", "_entries"];
        private _known = createHashMap;
        { _known set [_x select 0, [_x select 1, _x select 2, _x select 3]] } forEach _entries;
        _bySide set [_side, _known];
    } forEach _payload;
    GVAR(remoteKnowledge) set [_ownerId, [CBA_missionTime, _bySide]];
}] call CBA_fnc_addEventHandler;

[QGVAR(remoteFired), {
    if !(GETGVAR(enableFireBlink,true)) exitWith {};
    _this call FUNC(fireBlink);
}] call CBA_fnc_addEventHandler;

// The two per-(curator side, entity) stores, both NESTED: side OBJECT → HashMap.
//   GVAR(chevronLatch)      — memberNetId → [expiryTime, lastBestSpotter, leaderNetId]
//   GVAR(spotGroupLastSeen) — leaderNetId → last time that side had the group confirmed
//
// They were flat maps keyed on (str side + "_" + netId). Building that key ran once per
// MEMBER of every hostile group on every detection pass — and with curators typically on
// OPPOSING sides (see CLAUDE.md, Deployment profile) an entity is visited once per
// manned-curator side hostile to it, so it was several hundred string
// concatenations per tick for the mission's whole length. That is the per-entity-per-tick
// allocation CLAUDE.md rules out, and the same one FUNC(collectSides) was rewritten to
// remove; Side is a legal HashMap key (Gotchas §3) and always was.
//
// Nesting rather than keying on [side, netId]: FUNC(spotCheck) resolves the inner map
// ONCE per curator side, outside the group loop, so the member loop does a bare get/set
// with no key construction at all. The latch also carries its member's leaderNetId, which
// is what lets that pass skip hostile groups nobody has any knowledge of — see the
// contact gate there.
//
// FUNC(pruneStores) walks BOTH levels; its caps are per inner map, i.e. per side.
GVAR(chevronLatch)       = createHashMap;
GVAR(spotGroupLastSeen)  = createHashMap;

// The eight radio contact-report phrasings (fnc_spotCallout picks one at random per
// report). Localized ONCE here rather than rebuilt per callout: they are mission
// constants, and the server is the only machine that formats a report — the finished
// string is what travels to each curator's client, so resolving them here does not
// change which language a player sees compared with the previous per-call build.
GVAR(calloutPhrases) = [
    LLSTRING(CalloutPhrase1),
    LLSTRING(CalloutPhrase2),
    LLSTRING(CalloutPhrase3),
    LLSTRING(CalloutPhrase4),
    LLSTRING(CalloutPhrase5),
    LLSTRING(CalloutPhrase6),
    LLSTRING(CalloutPhrase7),
    LLSTRING(CalloutPhrase8)
];

// ─────────────────────────────────────────────────────────────────────────────
// SERVER — fire-blink (white flash on the wedge when a spotted unit shoots)
// ─────────────────────────────────────────────────────────────────────────────
// One class event handler covers every infantryman's shot (current and future units),
// firing where the unit is local — so this one sees server-local shooters only.
// Curator-owned shooters are forwarded by FUNC(spottingOwner) as QGVAR(remoteFired).
// Cheap early-out for the common case: a shot nobody is watching costs two variable
// reads and no engine call at all.
//
// Gated on GVAR(enableFireBlink), read live so it can be switched off mid-mission. The
// test is the FIRST thing in the body, above the `netId` — that is an engine call paid on
// every infantry shot ANYWHERE on the map, by every unit in the mission, whether or not
// anything is spotted, so it is the one line worth putting a variable read in front of.
// A class event handler cannot be removed once added, which is why this is a gate here
// rather than a conditional registration; the matching gate on the producing side (the
// GVAR(wedgeByUnit) population in FUNC(spotSide)) is what actually saves the work.
//
// The EMPTY-MAP test earns its place for the same reason and sits in the same position.
// GVAR(wedgeByUnit) is rebuilt from scratch by every detection tick (FUNC(spotFinish)) and
// holds nothing whenever no chevron is live on any side — a quiet mission, and the whole
// time the blink setting is off, since the producing side then skips populating it. A
// `count` on a hashmap is not an engine call; `netId` is, and it used to run first.
["CAManBase", "FiredMan", {
    if !(GETGVAR(enableFireBlink,true)) exitWith {};
    private _map = GVAR(wedgeByUnit);
    if (count _map == 0) exitWith {};
    [_this select 0] call FUNC(fireBlink);
}, true, []] call CBA_fnc_addClassEventHandler;

// ─────────────────────────────────────────────────────────────────────────────
// SERVER — detection loop (unscheduled CBA per-frame handler)
// ─────────────────────────────────────────────────────────────────────────────
// The PFH fires once per second (the setting's minimum) and self-gates on the
// live GVAR(spotCheckInterval) value, so the interval can be retuned mid-mission.
// Unscheduled — immune to script-scheduler starvation, unlike a spawned sleep
// loop. PFH args carry the active-spots map (spotKey → [markerName,
// spotterPlayer, payloadSignature]) and the next-run time, mutated in place.
// A tick spans several frames (FUNC(spotCheck)), so one still in flight is waited for
// rather than started over — unless it has stalled for SPOT_TICK_STALL, i.e. a stage
// threw before handing on, which must not stop detection for the rest of the mission.
GVAR(spotTickStarted) = -1e10;
[{
    (_this select 0) params ["_activeSpots", "_nextRun"];
    if (CBA_missionTime < _nextRun) exitWith {};
    if (CBA_missionTime - GVAR(spotTickStarted) < SPOT_TICK_STALL) exitWith {};
    (_this select 0) set [1, CBA_missionTime + ((GETGVAR(spotCheckInterval,3)) max 1)];
    [_activeSpots] call FUNC(spotCheck);
}, 1, [createHashMap, 0]] call CBA_fnc_addPerFrameHandler;
