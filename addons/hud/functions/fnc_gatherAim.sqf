#include "script_component.hpp"
/*
 * Author: Maxim
 * Aim-stream gatherer: says, for one watched hull, WHICH weapon the Draw Aim overlay
 * follows and where on the model its muzzle is - the slow, config-bound half. The
 * direction itself is NOT gathered: FUNC(drawAim) reads `weaponDirection` live every
 * frame on the curator's client, so the line swings with the barrel instead of
 * stepping once per poll. Runs wherever the holder (FUNC(aimHolder)) is local.
 *
 * Which weapon:
 *   - a man on foot: whatever he holds. Nothing is fixed here; the renderer reads
 *     `currentWeapon` live (argument-global, see rtz_control's needsReload), so a
 *     weapon swap shows at once rather than after the next poll.
 *   - a vehicle: the gunner's turret, failing that the effective commander's seat
 *     (a pilot's or driver's own guns are turret [-1]), and that turret's selected
 *     weapon. One line per hull - the main gun is what "where is it aimed" means.
 *     Selection is locality-bound, so off the vehicle's own machine (a moment after
 *     an ownership change) the turret's first weapon stands in. Weapons with no
 *     magazines (a car's horn) never count, so an unarmed car or truck draws none.
 *
 * The muzzle is the turret's `gunBeg` memory point (the barrel's mouth), or for
 * turret [-1] the vehicle's `memoryPointGun`. Both are class-static, so they are
 * cached per class and turret path for the mission; the cache is bounded by the
 * vehicle classes in play. "" when the config names none: the renderer then draws
 * from above the hull's centre, which is close enough.
 *
 * Arguments:
 * 0: Watched entity <OBJECT>
 * 1: Its hull (vehicle of it) <OBJECT>
 *
 * Return Value:
 * [unit, hull, isMan, weapon, muzzlePoint] or [] <ARRAY>. For a man the weapon and
 * muzzle point are "" (read live by the renderer).
 *
 * Example:
 * [_unit, vehicle _unit] call rtz_hud_fnc_gatherAim
 *
 * Public: No
 */

params ["_unit", "_veh"];

if (!alive _veh) exitWith { [] };

if (_veh isKindOf "CAManBase") exitWith { [_unit, _veh, true, "", ""] };

// An empty hull, or a static nobody mans, aims nowhere
private _shooter = gunner _veh;
if (!alive _shooter) then { _shooter = effectiveCommander _veh };
if (!alive _shooter) exitWith { [] };

private _path = _veh unitTurret _shooter;
if (_path isEqualTo []) then { _path = [-1] };

// A horn is a "weapon" with no magazines (CarHorn, TruckHorn on a driver's [-1]):
// nothing to draw an aim for. Class-static, cached per weapon class.
private _armed = {
    params ["_class"];
    GVAR(aimArmedCache) getOrDefaultCall [_class, {
        private _cfg = configFile >> "CfgWeapons" >> _class;
        getArray (_cfg >> "magazines") isNotEqualTo []
            || { getArray (_cfg >> "magazineWell") isNotEqualTo [] }
    }, true]
};

private _weapon = "";
if (local _veh) then {
    _weapon = _veh currentWeaponTurret _path;
};
if (_weapon isEqualTo "" || { !([_weapon] call _armed) }) then {
    private _weapons = _veh weaponsTurret _path;
    private _i = _weapons findIf { [_x] call _armed };
    _weapon = if (_i == -1) then { "" } else { _weapons select _i };
};
if (_weapon isEqualTo "") exitWith { [] };

// Array key: hashed by value, so no per-tick `format` to build a string key. The
// default block reads _veh and _path from this scope, not from _this (Gotchas §3).
private _point = GVAR(aimPointCache) getOrDefaultCall [[typeOf _veh, _path], {
    private _cfg = configOf _veh;
    if (_path isEqualTo [-1]) then {
        private _entry = _cfg >> "memoryPointGun";
        if (isArray _entry) then { (getArray _entry) param [0, ""] } else { getText _entry }
    } else {
        // Turret path -> config, the walk CBA_fnc_getTurret makes: the Nth child
        // class of Turrets at each level, in config order
        {
            _cfg = ("true" configClasses (_cfg >> "Turrets")) param [_x, configNull];
        } forEach _path;
        getText (_cfg >> "gunBeg")
    }
}, true];

[_unit, _veh, false, _weapon, _point]
