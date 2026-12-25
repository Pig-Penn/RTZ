#include "script_component.hpp"
/*
 * Author: Maxim
 * Whether ordering this unit to reload would actually do anything: it holds a
 * weapon whose loaded magazine is beaten by a spare it is carrying. That is
 * exactly what the `reload` command does — swap the magazine in the weapon for
 * the best compatible one in the inventory — so a unit failing this test would
 * ignore the order, and there is no point offering it.
 *
 * Read on the CURATOR'S CLIENT, about units that are almost never local to it.
 * That is safe here and nowhere near universal — `expectedDestination` and
 * friends return stale nonsense off the owning machine (docs/Gotchas.md §4).
 * Weapon and inventory state is argument-global: ACE3's "Check Ammo"
 * interaction reads `_target ammo`, `magazinesAmmoFull _target` and
 * `currentWeapon _target` on the interacting player's machine with no locality
 * guard and no remoteExec, on targets that are routinely remote.
 *
 * MOUNTED UNITS take the vehicle branch. `currentWeapon` of a man in a turret
 * reports the turret's weapon while his `magazinesAmmoFull` still reports what
 * is in his uniform, so the infantry test below would compare a cannon against
 * rifle magazines and answer nonsense. The question is the same, asked of the
 * turret HE sits in: does any weapon there have a fuller spare of the magazine
 * it is loaded with? A partly used magazine is not enough on its own — with no
 * spare, the order does nothing. Only the same magazine class counts, so a
 * fuller belt of another ammo type never reads as a reload. Passengers and the
 * driver of an unarmed vehicle answer false: nothing there can be reloaded.
 *
 * Both config reads are memoized per weapon class for the mission, because the
 * same handful of classes recur across every unit in every selection.
 *
 * Arguments:
 * 0: Unit <OBJECT>
 *
 * Return Value:
 * Reloading would change something <BOOL>
 *
 * Example:
 * private _worthIt = [_unit] call rtz_control_fnc_needsReload
 *
 * Public: No
 */

params ["_unit"];

private _veh = objectParent _unit;

if (!isNull _veh) exitWith {
    private _turret = _veh unitTurret _unit;
    if (_turret isEqualTo []) exitWith {false};

    private _magazines = magazinesAllTurrets _veh select {(_x select 1) isEqualTo _turret};

    // `reload` acts on the first muzzle that needs it, so every muzzle is asked
    // rather than the selected one: a cannon's shell types are separate muzzles.
    ((_veh weaponsTurret _turret) findIf {
        private _weapon = _x;
        private _muzzles = GVAR(weaponMuzzles) getOrDefaultCall [_weapon, {
            (getArray (configFile >> "CfgWeapons" >> _weapon >> "muzzles")) apply {
                [_x, _weapon] select (_x == "this")
            }
        }, true];

        (_muzzles findIf {
            private _state = weaponState [_veh, _turret, _x];
            private _magazine = _state param [3, ""];
            private _loaded = _state param [4, 0];

            // The loaded magazine is in the list too, but is never fuller than itself
            _magazine != "" && {
                (_magazines findIf {(_x select 0) == _magazine && {(_x select 2) > _loaded}}) > -1
            }
        }) > -1
    }) > -1
};

private _weapon = currentWeapon _unit;
if (_weapon isEqualTo "") exitWith {false};

// Compatible magazines rather than "same class as the loaded one": a rifle fed
// a 20-round mag when it also takes 30s should still see the 30 as an upgrade.
private _compatible = GVAR(weaponMagazines) getOrDefaultCall [_weapon, {
    compatibleMagazines _weapon
}, true];
if (_compatible isEqualTo []) exitWith {false};

// Rounds in the weapon right now. `ammo` is read rather than picking the
// loaded entry out of the list below, because a unit carrying a rifle AND a
// handgun that share a magazine class has two entries flagged loaded and only
// this one answers for the weapon in his hands.
private _loaded = _unit ammo _weapon;

(magazinesAmmoFull _unit findIf {
    _x params ["_magazine", "_rounds", "_isLoaded"];

    !_isLoaded && _rounds > _loaded && {_magazine in _compatible}
}) > -1
