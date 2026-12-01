#include "script_component.hpp"
/*
 * Author: Maxim
 * Last stage of a detection tick, on the frame after the last curator side
 * (FUNC(spotScore)): retracts every spot no side re-confirmed, publishes the tick's
 * fire-blink lookup and watch lists, prunes the long-lived stores, and releases the
 * tick so FUNC(spottingSystem) can start the next.
 *
 * The retraction has to wait for this stage: a spot is "still live" only once EVERY
 * side has run, and retracting after each side would flicker the icons of every side
 * not yet processed. It runs even when no side ran at all (no manned curator, or all
 * spotters dead) — then every active spot is cleared, as before.
 *
 * Arguments:
 * 0: Tick state, TICK_* indices in script_component.hpp <ARRAY>
 *
 * Return Value:
 * None
 *
 * Example:
 * _state call rtz_spotting_fnc_spotFinish
 *
 * Public: No
 */

private _state = _this;
private _acc   = _state select TICK_PERF;
private _perf  = _acc isNotEqualTo [];
private _t0    = 0;
if (_perf) then { _t0 = diag_tickTime };

private _activeSpots = _state select TICK_ACTIVE;
private _currentKeys = _state select TICK_KEYS;

// ── Cleanup: remove icons for spots that are no longer active ─────────
// Always runs — even when no side produced spots this tick (all spotters dead),
// _currentKeys is empty so every active spot is collected and cleared.
// HashMap forEach: _x is the key (spotKey string), _y is the value (array).
// _forEachIndex is only a sequential counter — never use it as the map key.
private _toRemove = [];
{
    if !(_x in _currentKeys) then { _toRemove pushBack _x; };
} forEach _activeSpots;

{
    private _spotData = _activeSpots get _x;
    _spotData params ["_mrkrName", "_spotterPlayer", "_spotSig"];
    // Don't re-send spotLost for entries already marked off — the client cleared
    // the icon when _draw = false first fired; a second event is a no-op but wastes
    // a targeted network message per stale-off entry per cleanup pass. The player
    // may have disconnected since the spot was emitted — isPlayer, not isNull, since
    // a departed player's body can persist as server-local AI (owner 2), which would
    // route the retraction to the server/host instead. See FUNC(collectSides) for the
    // full reasoning.
    // isNotEqualTo, not !=: a live signature is an ARRAY and SQF's equality operators
    // throw on those rather than comparing them (see SPOT_SIG_OFF).
    if (_spotSig isNotEqualTo SPOT_SIG_OFF && { isPlayer _spotterPlayer }) then {
        [QGVAR(spotLost), [_mrkrName], _spotterPlayer] call CBA_fnc_targetEvent;
    };
    _activeSpots deleteAt _x;
} forEach _toRemove;

// ── Publish this tick's fire-blink lookup ──────────────────────────────
// Built in the tick state and swapped in only now, whole: the FiredMan handler reads
// GVAR(wedgeByUnit) at any moment, and clearing it at the start of a tick that spans
// several frames would leave it empty or half-built for those frames, dropping blinks.
GVAR(wedgeByUnit) = _state select TICK_WEDGES;

// ── Fire-blink watch lists for remote shooters ─────────────────────────
// FiredMan fires only where the shooter is local, so each machine that owns a
// wedge-spotted unit is told which of its units to forward shots for
// (FUNC(spottingOwner)). Sent only when a machine's list changes, and an empty list
// releases a machine that no longer owns any. Bounded by the live chevrons, since
// GVAR(wedgeByUnit) was rebuilt by this tick (and is empty while the blink is off).
private _watchByOwner = createHashMap;
{
    private _shooter = objectFromNetId _x;
    if (!isNull _shooter && {!local _shooter}) then {
        (_watchByOwner getOrDefaultCall [owner _shooter, {[]}, true]) pushBack _x;
    };
} forEach GVAR(wedgeByUnit);
{ _y sort true } forEach _watchByOwner;
{
    if !(_x in _watchByOwner) then { [QGVAR(blinkWatch), [[]], _x] call CBA_fnc_ownerEvent };
} forEach GVAR(blinkWatchSent);
{
    if ((GVAR(blinkWatchSent) getOrDefault [_x, []]) isNotEqualTo _y) then {
        [QGVAR(blinkWatch), [_y], _x] call CBA_fnc_ownerEvent;
    };
} forEach _watchByOwner;
GVAR(blinkWatchSent) = _watchByOwner;

// ── Housekeeping: keep the long-lived rate-limit maps bounded ──────────
// Entries for dead/deleted units would otherwise accumulate for the whole mission.
call FUNC(pruneStores);

GVAR(spotTickStarted) = -1e10;

// ── Profiling ──────────────────────────────────────────────────────────
// spotFinish is this stage alone. spotCheck is the WHOLE tick summed over its stages,
// FUNC(collectSides) included, so it stays comparable with the single-frame figures in
// docs/Performance.md; it is no longer one frame's cost, which spotStart / spotSide /
// spotFinish give. Counters as before: this scales with CURATOR SIDES x HOSTILES, and
// `grps` (what survived the contact gate) read against `hostile` says how much of the
// enemy force is in contact.
if (_perf) then {
    private _ms = (diag_tickTime - _t0) * 1000;
    ["spotFinish", _ms] call EFUNC(core,perfSample);
    _acc params ["_hostile", "_groups", "_chevrons", "_invert", "_reps", "_known", "_total"];
    ["spotCheck", _total + _ms,
        format ["sides=%1 hostile=%2 grps=%3 chev=%4 invert=%5ms reps=%6 known=%7",
            count (_state select TICK_SIDES), _hostile, _groups, _chevrons,
            _invert toFixed 2, _reps, _known]
    ] call EFUNC(core,perfSample);
};
