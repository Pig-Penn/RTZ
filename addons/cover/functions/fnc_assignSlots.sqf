#include "script_component.hpp"
/*
 * Author: Maxim
 * Pairs soldiers with cover slots so that nobody crosses anybody else's path.
 *
 * When there are more soldiers than slots, the ones nearest the line go, and the rest
 * are left out and stay with their squad. Both sides are then ordered left to right
 * along the cover line and paired in that order: the leftmost man takes the leftmost
 * slot. Pairing by nearest slot instead sends the man on the end diagonally through
 * the whole squad whenever the line is offset from them.
 *
 * Pure: positions in, pairs out. No engine state is read beyond each unit's position,
 * so it can be exercised in SQF-VM with plain arrays standing in for units.
 *
 * Arguments:
 * 0: Soldiers <ARRAY of OBJECT>
 * 1: Slots (layout SLOT_* in script_component.hpp) <ARRAY>
 * 2: Position getter, called with a soldier as _this <CODE> (default: getPosASL)
 *
 * Return Value:
 * [[soldier, slot], ...], at most as many as there are slots <ARRAY>
 *
 * Example:
 * [_units, _slots] call rtz_cover_fnc_assignSlots
 *
 * Public: No
 */

params ["_units", "_slots", ["_posOf", {getPosASL _this}]];

if (_units isEqualTo [] || {_slots isEqualTo []}) exitWith {[]};

private _first = (_slots select 0) select SLOT_POS;
private _dir = (_slots select 0) select SLOT_DIR;
private _right = [sin (_dir + 90), cos (_dir + 90), 0];

// Sorted as [key, index] pairs, never [key, item]: on a tied key `sort` goes on to
// compare the second element, and two units cannot be compared.
private _byDistance = [];
{_byDistance pushBack [(_x call _posOf) distance2D _first, _forEachIndex]} forEach _units;
_byDistance sort true;

private _going = (_byDistance select [0, count _slots]) apply {
    private _unit = _units select (_x select 1);
    [(_unit call _posOf) vectorDotProduct _right, _x select 1]
};
_going sort true;

private _places = [];
{_places pushBack [(_x select SLOT_POS) vectorDotProduct _right, _forEachIndex]} forEach (_slots select [0, count _going]);
_places sort true;

private _pairs = [];

{
    _pairs pushBack [_units select (_x select 1), _slots select ((_places select _forEachIndex) select 1)];
} forEach _going;

_pairs
