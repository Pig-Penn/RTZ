#include "script_component.hpp"
/*
 * Author: Maxim
 * SERVER: send one or more units walking to a spot, then run a completion hook.
 * Shared walk engine behind the mine-laying errand (rtz_mine) and the static-weapon
 * assemble/disassemble errands (rtz_assemble), which previously each carried their
 * own copy.
 *
 * The lead unit (first entry) is watched: on arrival FUNC onArrive runs, on the
 * lead's death, the loss of its ownership or the timeout FUNC onFail runs — so the
 * errand always resolves and nothing pathfinds forever. Each new order on the same
 * lead supersedes the last (a stale order's hooks never fire). Fully unscheduled
 * (CBA_fnc_waitUntilAndExecute, no spawn/sleep). Must run where the lead is local.
 *
 * Ownership is re-checked every tick, not merely assumed from that last sentence.
 * The doMove is issued ONCE, here, and an AI order does not survive its unit moving
 * to another machine — so an errand whose lead is handed to a headless client (or to
 * a client by rtz_control's transfer) silently stops walking. It used to sit there
 * until the full timeout elapsed and then report that the unit had been too slow,
 * which is the wrong cause and the wrong wait. It now fails on the spot and says so.
 *
 * Arguments:
 * 0: Units <ARRAY, or OBJECT> — an entry is a unit, which walks to Position, or
 *    [unit, destination] for a unit given a stand-point of its own. The first entry
 *    is the watched lead, and arrival is measured on the lead against Position — so
 *    the lead is the unit whose destination that is
 * 1: Position <ARRAY>
 * 2: Arrival Distance <NUMBER>
 * 3: Timeout <NUMBER> — seconds before the errand expires
 * 4: On Arrive <CODE> — run with _args when the lead reaches the spot alive
 * 5: On Fail <CODE> — run with _args on the lead's death or the timeout (default {})
 * 6: Arguments <ARRAY> — passed to onArrive/onFail as _this (default [])
 * 7: Force Move <BOOL> — LAMBS force-move + stance UP on all units during the walk (default false)
 * 8: Curator <OBJECT> — toast target on timeout (default objNull)
 * 9: Timeout Message <STRING> — toast on timeout, a stringtable key (LSTRING) so
 *    the curator's own client localizes it (FUNC(notifyCurator)) (default "")
 *
 * Return Value:
 * None
 *
 * Example:
 * [[_unit], _pos, 2, 20, {_this call fnc_plant}, {}, [_unit]] call rtz_common_fnc_approach
 *
 * Public: No
 */

params ["_units", "_pos", "_arriveDistance", "_timeout", "_onArrive", ["_onFail", {}], ["_args", []], ["_forceMove", false], ["_curator", objNull], ["_timeoutMsg", ""]];

if (_units isEqualType objNull) then { _units = [_units] };

// Normalized to [unit, destination] pairs once, so the walk loop below is a plain
// read. Everything an errand sends along follows the lead to the same spot unless it
// says otherwise — which the static-weapon assemble does, because two men ordered onto
// the same square shove each other and the engine refuses to raise a weapon through
// the man standing where it goes.
private _walkers = _units apply {
    if (_x isEqualType objNull) then {[_x, _pos]} else {[_x select 0, _x param [1, _pos]]}
};

private _lead = (_walkers param [0, []]) param [0, objNull];
if (isNull _lead) exitWith {};

// Supersede any pending order on the lead so only the newest one can resolve.
private _order = (_lead getVariable [QGVAR(approachOrder), 0]) + 1;
// Server-side repair jobs also use this token to discard re-tasked workers.
_lead setVariable [QGVAR(approachOrder), _order, true];

// lambs_danger_forceMove (inert without LAMBS) keeps the danger FSM from seizing
// the units mid-errand; setUnitPosWeak requests the pose without hard-locking it.
{
    _x params ["_unit", "_unitPos"];

    if (!isNull _unit && {alive _unit}) then {
        // Before the walk is ordered: whatever still moves him by hand lets go now, not
        // on its next tick. See FUNC(endErrand).
        if (local _unit) then {[QGVAR(errandTakeover), [_unit]] call CBA_fnc_localEvent};

        if (_forceMove) then {
            _unit setVariable ["lambs_danger_forceMove", true];
            _unit setUnitPosWeak "UP";
        };
        _unit doMove _unitPos;
    };
} forEach _walkers;

// The other walkers, each with the token it holds NOW. Only the lead is watched, so when
// a newer order supersedes the lead, nothing else would ever release them: the hooks
// that normally do (onArrive / onFail) are exactly what a superseded errand must not
// run. An rtz_assemble assistant kept the force-move and the "UP" request, and was never
// stamped ended, so rtz_discipline read him as away for good. A companion whose own
// token has moved on since has a newer order of his own, and is left to it.
private _companions = (_walkers select [1, count _walkers]) apply {
    private _unit = _x select 0;
    [_unit, [_unit] call FUNC(errandToken)]
};

[
    {
        params ["_lead", "_pos", "_arriveDistance", "_order"];
        !alive _lead
        // Ownership moved mid-walk. Tested HERE, not just at the end: the doMove
        // below was issued on this machine and does not survive a handover, so
        // every tick past it is spent waiting for an arrival that can no longer
        // happen. Without this the errand burned its whole timeout and then blamed
        // the walk. Same test rtz_path's followTick and rtz_slide's slideTick
        // each make for their own long-running orders.
        || {!local _lead}
        || {_lead getVariable [QGVAR(approachOrder), 0] != _order}
        || {_lead distance2D _pos <= _arriveDistance}
    },
    {
        params ["_lead", "_pos", "_arriveDistance", "_order", "_onArrive", "_onFail", "_args", "_curator", "", "_companions"];
        // Superseded by a newer order — that order now owns the lead. A DELETED lead
        // is not superseded: getVariable on objNull answers the default, and reading
        // that as a newer order skipped onFail, which stranded the rest of the
        // errand's crew (an assemble assistant kept lambs_danger_forceMove all
        // mission). Deletion falls through to onFail, as progressJob treats it.
        if (!isNull _lead && {_lead getVariable [QGVAR(approachOrder), 0] != _order}) exitWith {
            {
                _x params ["_unit", "_token"];
                if (!isNull _unit && {([_unit] call FUNC(errandToken)) == _token}) then { [_unit] call FUNC(clearErrand) };
            } forEach _companions;
        };

        // Lost to another machine (rtz_control's transfer, a headless client
        // rebalancing, a JIP handover). Checked before the arrival test rather
        // than folded into it, because the two outcomes are not the same thing:
        // every onArrive hook in the mod does work that requires the unit to be
        // local — planting a mine, assembling a weapon, taking gear — so an
        // errand that ends this way must fail rather than run them against a unit
        // this machine no longer owns. Death still wins: a dead lead falls through
        // to the ordinary failure path below, which is silent by design.
        if (alive _lead && {!local _lead}) exitWith {
            [_curator, LSTRING(ErrandOwnershipLost)] call FUNC(notifyCurator);
            _args call _onFail;
        };

        if (alive _lead && {_lead distance2D _pos <= _arriveDistance}) then {
            _args call _onArrive;
        } else {
            _args call _onFail;
        };
    },
    [_lead, _pos, _arriveDistance, _order, _onArrive, _onFail, _args, _curator, _timeoutMsg, _companions],
    _timeout,
    {
        params ["_lead", "_pos", "_arriveDistance", "_order", "_onArrive", "_onFail", "_args", "_curator", "_timeoutMsg", "_companions"];
        // Superseded by a newer order — stay silent, that order owns the lead. Its
        // companions are released as in the arrival branch above.
        if (!isNull _lead && {_lead getVariable [QGVAR(approachOrder), 0] != _order}) exitWith {
            {
                _x params ["_unit", "_token"];
                if (!isNull _unit && {([_unit] call FUNC(errandToken)) == _token}) then { [_unit] call FUNC(clearErrand) };
            } forEach _companions;
        };

        [_curator, _timeoutMsg] call FUNC(notifyCurator);
        _args call _onFail;
    }
] call CBA_fnc_waitUntilAndExecute;
