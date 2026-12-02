#include "script_component.hpp"
/*
 * Author: Maxim
 * Raise the static weapon at the gunner's current position using the real
 * engine assemble action (the authentic kneel-and-assemble animation, lifted from
 * the vanilla / LAMBS flow). The engine fires "WeaponAssembled" when the animation
 * completes, the event handler claims the build and hands off to FUNC(finishBuild).
 *
 * Two of the ways the engine action silently no-ops are headed off before it is even
 * issued: both men are asked to kneel and the action waits for the animation to reach
 * CROUCH (an AI still settling out of his walk is not ready), and the wait also
 * checks the assistant is inside ASSIST_REACH, which is the only place his arrival is
 * checked at all - EFUNC(common,approach) watches the gunner alone. Vanilla's
 * BIS_fnc_unpackStaticWeapon makes the same settle before its own action ["Assemble"].
 *
 * The action can still no-op (indoors, on steep ground), so a deterministic fallback
 * fires after BUILD_TIMEOUT: if the weapon never appeared it is built directly (a plain
 * createVehicle + moveInGunner) so a Zeus order never fails quietly. The state slot
 * of the shared QGVAR(buildCtx) on the gunner makes the event handler and the
 * fallback mutually exclusive - whichever fires first claims "done" and the other
 * bails. BUILD_TIMEOUT sits comfortably past a normal assemble (~3-4s) so a valid
 * engine build always wins the race, the fallback only runs when the engine truly
 * didn't - and it aborts, rather than building off a corpse, if the gunner died
 * inside the animation window.
 *
 * The fallback also has to clean up after a HALF finished engine run, which is the
 * messy case: the engine consumes each bag as it goes, so the fallback compares what
 * the two men carry against what they carried when the action was issued. A weapon
 * bag that is gone means the engine did raise the static and merely never reported
 * it, so that static is adopted instead of a second one being stacked on top of it;
 * a support bag that is gone was dropped by the "PutBag" half, so the loose bag
 * object is removed rather than left on the ground as a free duplicate.
 *
 * Called by FUNC(assembleWeapon) on arrival at, or timeout walking to, the picked
 * spot. Must be executed where the gunner is local.
 *
 * Arguments:
 * 0: Gunner <OBJECT> - on foot at the build spot, carrying the weapon bag
 * 1: Static Class <STRING> - assembleInfo >> assembleTo
 * 2: Assistant <OBJECT> - carries the support bag, objNull for single bag weapons
 * 3: Direction <NUMBER> - facing chosen in the placement preview, -1 auto-faces the
 *    nearest known enemy (default: -1)
 * 4: Curator's Player <OBJECT> - feedback toasts (default: objNull)
 * 5: Crew errand tokens, [[unit, token], ...] <ARRAY> (default: current tokens)
 *
 * Return Value:
 * None
 *
 * Example:
 * [_gunner, "B_HMG_01_F", _assistant, 180, player, _tokens] call rtz_assemble_fnc_buildWeapon
 *
 * Public: No
 */

params ["_gunner", "_staticClass", "_assistant", ["_direction", -1], ["_curator", objNull], ["_tokens", []]];

if (_tokens isEqualTo []) then {
    _tokens = [
        [_gunner, [_gunner] call EFUNC(common,errandToken)],
        [_assistant, if (isNull _assistant) then {-1} else {[_assistant] call EFUNC(common,errandToken)}]
    ];
};

private _fnc_tokensCurrent = {
    _this findIf {
        _x params ["_unit", "_token"];
        !isNull _unit && _token >= 0 && {([_unit] call EFUNC(common,errandToken)) != _token}
    } == -1
};

// The walk may have completed because only the lead is watched while the assistant
// was re-tasked independently.  In that case this old order owns nothing any more.
if !(_tokens call _fnc_tokensCurrent) exitWith {
    private _release = _tokens select {
        _x params ["_unit", "_token"];
        !isNull _unit && _token >= 0 && {([_unit] call EFUNC(common,errandToken)) == _token}
    } apply {_x select 0};
    [_release] call EFUNC(common,clearErrand);
    SETPVAR(_gunner,GVAR(assembling),nil);
};

// Gunner down mid-errand, abort and clear any errand state
if (isNull _gunner || {!alive _gunner} || {lifeState _gunner isEqualTo "INCAPACITATED"}) exitWith {
    [objNull, _gunner, _assistant] call FUNC(finishBuild);
    [_curator, LLSTRING(Aborted)] call EFUNC(common,notifyCurator);
};

// Gunner moved to another machine mid-walk. EFUNC(common,approach) reaches this hook
// as its onFail too, and has already told the curator. Building from here would
// strip both bags and leave an unmanned static, since moveInGunner does nothing on
// a remote unit, so abort exactly as for a downed gunner.
if (!local _gunner) exitWith {
    [objNull, _gunner, _assistant] call FUNC(finishBuild);
};

_gunner doWatch objNull;
doStop _gunner;

if (!isNull _assistant && {alive _assistant}) then {
    doStop _assistant;
};

// Noted before the action is issued: what the two men carry now is how the fallback
// later tells an untouched errand from a half finished engine run
private _bags = [backpack _gunner, ""];

if (!isNull _assistant) then {
    _bags set [1, backpack _assistant];
};

// One transient context var on the gunner: [state, assistant, curator, facing, EH id].
// SQF arrays are by reference, so the EH id slot set below is seen by the stored
// copy. "pending" until the event handler or the fallback claims the build, the
// finalize arguments ride along because the event handler's own scope can't capture
// them from here
private _ctx = ["pending", _assistant, _curator, _direction, -1, _tokens];
_gunner setVariable [QGVAR(buildCtx), _ctx];

// Deterministic build: consume the bags and place the static in front of the gunner
// directly, no engine animation. Shared by the instant path below and the timeout
// fallback - the ctx state slot keeps it mutually exclusive with the
// "WeaponAssembled" handler, so whichever fires first claims "done"
private _fnc_directBuild = {
    params ["_gunner", "_staticClass", "_assistant", "_direction", "_bags", "_tokens"];

    if (isNull _gunner) exitWith {};

    private _ctx = _gunner getVariable [QGVAR(buildCtx), []];
    if ((_ctx param [0, ""]) isNotEqualTo "pending") exitWith {};
    // A later assembly may have replaced the context while this timeout was queued.
    // Never remove its handler or clear its claim from the old callback.
    if ((_ctx param [5, []]) isNotEqualTo _tokens) exitWith {};

    if (_tokens findIf {
        _x params ["_unit", "_token"];
        !isNull _unit && _token >= 0 && {([_unit] call EFUNC(common,errandToken)) != _token}
    } != -1) exitWith {
        private _eh = _ctx param [4, -1];
        if (_eh >= 0) then {_gunner removeEventHandler ["WeaponAssembled", _eh]};
        private _release = _tokens select {
            _x params ["_unit", "_token"];
            !isNull _unit && _token >= 0 && {([_unit] call EFUNC(common,errandToken)) == _token}
        } apply {_x select 0};
        [_release] call EFUNC(common,clearErrand);
        _gunner setVariable [QGVAR(buildCtx), nil];
        SETPVAR(_gunner,GVAR(assembling),nil);
    };

    _ctx set [0, "done"];

    private _eh = _ctx param [4, -1];

    if (_eh >= 0) then {
        _gunner removeEventHandler ["WeaponAssembled", _eh];
    };

    // Gunner died inside the animation window, don't build off a corpse
    if (!alive _gunner) exitWith {
        [objNull, _gunner, _assistant, _tokens] call FUNC(finishBuild);
        [_ctx param [2, objNull], LLSTRING(Aborted)] call EFUNC(common,notifyCurator);
    };

    _bags params ["_gunnerBag", "_assistantBag"];

    private _weapon = objNull;

    // Weapon bag gone means the engine did raise the static, it just never reported
    // it - adopt that one rather than raise a second
    if (backpack _gunner isNotEqualTo _gunnerBag) then {
        private _existing = nearestObjects [_gunner, [_staticClass], ADOPT_RADIUS];

        if (_existing isNotEqualTo []) then {
            _weapon = _existing select 0;
        };
    };

    if (isNull _weapon) then {
        // Honour the preview facing when one was chosen, otherwise face where the
        // gunner does
        private _buildDirection = if (_direction >= 0) then {_direction} else {getDir _gunner};
        private _position = getPosATL _gunner;

        removeBackpackGlobal _gunner;

        if (!isNull _assistant) then {
            if (backpack _assistant isEqualTo _assistantBag) then {
                removeBackpackGlobal _assistant;
            } else {
                // The engine's "PutBag" half already dropped it. Delete the loose bag
                // object, or this build hands out a free second support bag
                private _loose = nearestObjects [_assistant, [_assistantBag], BAG_SWEEP_RADIUS];

                if (_loose isNotEqualTo []) then {
                    deleteVehicle (_loose select 0);
                };
            };
        };

        _weapon = createVehicle [_staticClass, [0, 0, 0], [], 0, "CAN_COLLIDE"];
        _weapon setDir _buildDirection;
        _weapon setPosATL (_position vectorAdd [sin _buildDirection, cos _buildDirection, 0]);
    };

    _gunner assignAsGunner _weapon;
    _gunner moveInGunner _weapon;

    [_weapon, _gunner, _assistant, _tokens] call FUNC(finishBuild);
};

// Instant assembly: skip the engine animation, build immediately
if (GVAR(instant)) exitWith {
    [_gunner, _staticClass, _assistant, _direction, _bags, _tokens] call _fnc_directBuild;
};

// The engine finished the animation and spawned the (empty) weapon
private _eh = _gunner addEventHandler ["WeaponAssembled", {
    params ["_unit", "_weapon"];

    private _ctx = _unit getVariable [QGVAR(buildCtx), []];

    if ((_ctx param [0, ""]) isEqualTo "pending" && {(_ctx param [4, -1]) == _thisEventHandler}) then {
        _ctx set [0, "done"];
        _unit removeEventHandler ["WeaponAssembled", _thisEventHandler];
        [_weapon, _unit, _ctx param [1, objNull], _ctx param [5, []]] call FUNC(finishBuild);
    };
}];
_ctx set [4, _eh];

// Issue the real assemble action, once the settle below says both men are ready
private _fnc_issueAssemble = {
    params ["_gunner", "_staticClass", "_assistant", "_direction", "_bags", "_tokens", "_fnc_directBuild"];

    // Gunner lost inside the settle window - resolve the errand now rather than idle
    // out the whole build window first. _fnc_directBuild aborts on a dead gunner
    if (isNull _gunner || {!alive _gunner}) exitWith {
        [_gunner, _staticClass, _assistant, _direction, _bags, _tokens] call _fnc_directBuild;
    };

    if (isNull _assistant) then {
        // Single bag weapon such as the Mk6 mortar, the gunner assembles his own bag
        _gunner action ["Assemble", unitBackpack _gunner];
    } else {
        // Two bag: drop the assistant's support bag, then assemble it
        _gunner action ["PutBag", _assistant];
        _gunner action ["Assemble", unitBackpack _assistant];
    };

    // Deterministic fallback: if the engine never fired, build it directly. Started
    // here rather than at the bottom of this file so the settle above can't eat into
    // the window the engine gets to report back
    [_fnc_directBuild, [_gunner, _staticClass, _assistant, _direction, _bags, _tokens], BUILD_TIMEOUT] call CBA_fnc_waitAndExecute;
};

// Ask both men to kneel. setUnitPosWeak rather than a hard setUnitPos, so
// EFUNC(common,clearErrand)'s weak "AUTO" releases it again at the end of the errand
// exactly as it releases the "UP" the walk set
{
    if (!isNull _x && {alive _x} && {isNull objectParent _x}) then {
        _x setUnitPosWeak "MIDDLE";
    };
} forEach [_gunner, _assistant];

// Wait for that to actually take before issuing the action - an AI mid-transition is
// one of the states the engine assemble refuses. A weak stance is a request, not an
// order, so SETTLE_TIMEOUT issues the action regardless: a man who never kneels still
// gets his weapon built, he just doesn't get the settle
[
    {
        params ["_gunner", "_staticClass", "_assistant"];

        !alive _gunner
        || {
            stance _gunner isEqualTo "CROUCH"
            && {
                isNull _assistant
                || {!alive _assistant}
                || {stance _assistant isEqualTo "CROUCH" && {_assistant distance _gunner < ASSIST_REACH}}
            }
        }
    },
    _fnc_issueAssemble,
    [_gunner, _staticClass, _assistant, _direction, _bags, _tokens, _fnc_directBuild],
    SETTLE_TIMEOUT,
    _fnc_issueAssemble
] call CBA_fnc_waitUntilAndExecute;
