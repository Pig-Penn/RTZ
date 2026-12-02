#include "script_component.hpp"
/*
 * Author: Maxim
 * Names the sprint animation a soldier can be run on, and the standing animation to
 * stop him with, for the weapon he has in hand.
 *
 * Assembled from Arma's naming convention (AmovPerc + pace + holding + weapon + Df)
 * and checked against the soldier's OWN move set, so a modded man class is asked about
 * its animations rather than about CfgMovesMaleSdr's. Sprint (Meva) is preferred, run
 * (Mrun) taken where a set has no sprint; rtz_path's FUNC(moveAnimation) builds its
 * names the same way and carries the full argument.
 *
 * Memoised per move set and weapon, the only two things that vary the answer — a few
 * entries per mission, including the misses, cached as [] so a set without any of
 * these is asked about once.
 *
 * Arguments:
 * 0: Soldier <OBJECT>
 *
 * Return Value:
 * [sprint, stop] animation names, or [] when his set has no sprint for that weapon <ARRAY>
 *
 * Example:
 * ([_unit] call rtz_cover_fnc_rushAnim) params [["_run", ""], ["_stop", ""]]
 *
 * Public: No
 */

params ["_unit"];

private _current = currentWeapon _unit;
private _slot = [primaryWeapon _unit, handgunWeapon _unit, secondaryWeapon _unit] findIf {_x != "" && _x == _current};
private _weapon = ["Wnon", ["Wrfl", "Wpst", "Wlnr"] select _slot] select (_slot != -1);

private _movesName = getText (configOf _unit >> "moves");
private _key = _movesName + _weapon;

private _cached = GVAR(rushAnims) get _key;
if (!isNil "_cached") exitWith {_cached};

private _moves = configFile >> _movesName >> "States";
private _found = [];

// `break` tested at the TOP of the body (CLAUDE.md, Gotchas §2): inside a loop
// exitWith is only a continue, and the last match would overwrite the best one.
{
    if (_found isNotEqualTo []) then {break};

    private _pace = _x;
    {
        if (_found isNotEqualTo []) then {break};

        private _run = format ["AmovPerc%1%2%3Df", _pace, _x, _weapon];

        if (isClass (_moves >> _run)) then {
            private _stop = format ["AmovPercMstp%1%2Dnon", _x, _weapon];
            _found = [_run, ["", _stop] select (isClass (_moves >> _stop))];
        };
    } forEach RUSH_HOLDINGS;
} forEach RUSH_PACES;

GVAR(rushAnims) set [_key, _found];

_found
