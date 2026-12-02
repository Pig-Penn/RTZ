#include "script_component.hpp"
/*
 * Author: Maxim
 * Sends each soldier to his cover slot. Runs on the ordering curator's client; the
 * walk itself runs wherever each soldier is local, one targeted event per soldier.
 *
 * Only the first soldier carries the curator to toast if he times out. Every soldier
 * resolves on his own, so threading the curator through all of them would turn one
 * blocked squad into a toast per man.
 *
 * Arguments:
 * 0: Soldiers <ARRAY of OBJECT>
 * 1: Slots (layout SLOT_* in script_component.hpp) <ARRAY>
 *
 * Return Value:
 * None
 *
 * Example:
 * [_units, _slots] call rtz_cover_fnc_orderCover
 *
 * Public: No
 */

params ["_units", "_slots"];

if (!GVAR(enabled)) exitWith {};

// Re-checked at the click: the session can stay open for a while.
_units = _units select {IS_COVER_UNIT(_x)};

private _pairs = [_units, _slots] call FUNC(assignSlots);

if (_pairs isEqualTo []) exitWith {};

{
    _x params ["_unit", "_slot"];

    [QGVAR(take), [
        _unit,
        _slot select SLOT_POS,
        _slot select SLOT_DIR,
        _slot select SLOT_STANCE,
        [objNull, player] select (_forEachIndex == 0)
    ], _unit] call CBA_fnc_targetEvent;
} forEach _pairs;

[LLSTRING(MsgTakingCover), count _pairs] call EFUNC(common,showCountMessage);
