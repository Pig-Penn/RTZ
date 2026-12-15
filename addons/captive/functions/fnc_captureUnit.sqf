#include "script_component.hpp"
/*
 * Author: Maxim
 * SERVER: take one surrendered unit prisoner (called by FUNC(captureTick) when
 * an enemy closes inside the capture radius). Capture is permanent:
 * QGVAR(captured) is broadcast so every machine's eligibility test locks the unit
 * out of the surrender toggle for good.
 *
 * Four things happen to the prisoner, in an order that matters:
 *
 *  1. Flagged captured, before anything else can re-enter this function.
 *  2. Disarmed — on his own machine, over QGVAR(captureApply); inventory
 *     commands belong where the unit is local and this function is pinned to the
 *     server by the curator lookups below.
 *  3. Handed to the capturing unit's group. The prisoner is his captor's problem
 *     now, and his old squad stops counting him as strength. He stays frozen:
 *     joining a group does not re-enable the AI that FUNC(surrenderApply)
 *     disabled, so his new leader can order him about all he likes.
 *  4. Handed to the capturing side's CURATORS.
 *
 * Both sides are paid from the economy price list (EFUNC(economy,getCost) — the
 * same table placement charges from): the CAPTURING curators split half the
 * unit's value, the OWNING curators split the other half. Curator ownership is
 * resolved through EFUNC(common,curatorsOf); curator modules are server-local,
 * so that lookup and the direct EFUNC(economy,addPoints) / add-remove editable
 * calls are all valid here. A curator who somehow owns both units (an admin Zeus
 * who can edit everything) sits in both lists and simply collects both halves.
 *
 * Arguments:
 * 0: The surrendered unit being captured <OBJECT>
 * 1: The enemy man who closed within the capture radius <OBJECT>
 *
 * Return Value:
 * None
 *
 * Example:
 * [_unit, _capturer] call rtz_captive_fnc_captureUnit
 *
 * Public: No
 */

params ["_unit", "_capturer"];

if (_unit getVariable [QGVAR(captured), false]) exitWith {};

SETPVAR(_unit,GVAR(captured),true);

// The capture IS his refund: both sides are paid a share of his value below. Left
// marked as paid, he still passed rtz_economy's refund test (alive and paid), so the
// captors — who are made his editors below — could delete him for a second share,
// and with no captor curator his old owner could do the same after "taken prisoner".
_unit setVariable [QEGVAR(economy,paid), nil, true];

// Resolved BEFORE the group move, so "who owned him" still means the side that
// lost him rather than the side that just took him.
private _owners = [_unit] call EFUNC(common,curatorsOf);
private _captors = [_capturer] call EFUNC(common,curatorsOf);

[_unit] joinSilent (group _capturer);

// Disarmed AFTER the join, not before it. A unit that joins a group local to
// another machine BECOMES local to that machine, so a targetEvent addressed
// here is addressed to whoever owns the prisoner AT THIS INSTANT — and sending
// it first meant addressing the machine that was about to stop owning him. The
// inventory commands in FUNC(captureApply) are argument-local, so the copy that
// arrived after the handover was four silent no-ops and the prisoner kept his
// rifle, his launcher and his grenades.
//
// This is only observable when the prisoner and his captor's group are owned by
// different machines — the server and a headless client, or a player leading the
// capturing squad — which is why it survived singleplayer testing, where there
// is only ever one machine and the ordering cannot matter.
//
// Ordering alone is not the whole fix: ownership can move for reasons that have
// nothing to do with this function (an HC rebalancing, rtz_control's transfer, a
// JIP handover) in the window between the send and its arrival. FUNC(captureApply)
// re-tests locality on the far side and re-routes once for that case. Both halves
// are wanted: this one makes the ordinary split deterministic instead of a race,
// that one catches everything else.
//
// Nothing above depends on the old ownership: QGVAR(captured) is already stamped
// and public, and both curator lists were resolved before the join.
[QGVAR(captureApply), [_unit], _unit] call CBA_fnc_targetEvent;

// Zeus ownership only moves when there is somewhere to move it TO. A capturer
// belonging to no curator at all — mission-placed AI, or one whose curator lost
// editability — used to strip every previous owner and grant nobody, leaving a
// prisoner that no Zeus on the server could edit again. QGVAR(captured) locks him
// out of the toggle permanently, so nothing could undo it either. Leaving him
// with his old curator is the strictly better failure: the capture still
// happened, the points still paid, only the transfer had no destination.
if (_captors isNotEqualTo []) then {
    {_x addCuratorEditableObjects [[_unit], false]} forEach _captors;
    {_x removeCuratorEditableObjects [[_unit], false]} forEach (_owners - _captors);
};

private _value = (typeOf _unit) call EFUNC(economy,getCost);
private _name = ([_unit] call EFUNC(common,classInfo)) select 0;

private _fnc_payOut = {
    params ["_curators", "_msgKey"];
    if (_curators isEqualTo []) exitWith {};

    // _value is in economy points, not the engine's normalized curator scale —
    // addPoints does that conversion (and the full-bar cap) for us.
    private _share = (_value * 0.5) / count _curators;

    {
        [_x, _share] call EFUNC(economy,addPoints);

        private _player = getAssignedCuratorUnit _x;
        // isPlayer, not isNull: a curator module bound to a departed player keeps
        // returning that player's leftover AI body (a playable Zeus slot whose AI
        // is not disabled leaves the object behind). That body is server-local, so
        // `owner` is 2 and the message would be delivered to the server — silently
        // dropped on a dedicated server, but rendered by a listen-server host as its
        // own payout notification. `isPlayer objNull` is false, so this still covers
        // the null case. Same guard as rtz_spotting's curator resolution.
        if (isPlayer _player) then {
            [_player, [_msgKey, _name, round _share]] call EFUNC(common,notifyCurator);
        };
    } forEach _curators;
};

[_captors, LSTRING(MsgCaptured)] call _fnc_payOut;
[_owners, LSTRING(MsgTakenPrisoner)] call _fnc_payOut;
