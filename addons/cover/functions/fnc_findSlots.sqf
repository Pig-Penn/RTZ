#include "script_component.hpp"
/*
 * Author: Maxim
 * Finds up to N cover slots around the cursor, spaced apart and facing one way.
 *
 * The first slot is the nearest cover in any of eight directions from the cursor, and
 * its facing becomes the line's. The rest are searched for along that line — the
 * cursor's own row first, then a row SEARCH_REACH nearer the cover and one SEARCH_REACH
 * further back — walking outward left and right alternately, so the nearest
 * candidates are tried first and a squad lines up along one face rather than wrapping
 * round a rock. This is Zeus Wargame's search pattern.
 *
 * Bounded by PROBE_BUDGET probes per call. In open ground every candidate fails, and
 * without a budget a plan would walk all 150 of them on every refresh.
 *
 * A slot a soldier already stands in (within OCCUPIED_RADIUS) is skipped, so a second
 * squad sent to a wall the first one holds fills the gaps instead of being stacked on
 * top of it. The probe looks through men, so without this it would hand out exactly
 * those spots. The soldiers being ordered do not count — re-ordering a squad along
 * its own wall must offer it the wall — and only men of a side friendly to the
 * curator do: curators are usually enemies, and a slot that vanished for no visible
 * reason would give away an enemy the curator has not spotted. One nearEntities
 * query per plan. An occupied first slot still sets the line's facing.
 *
 * Arguments:
 * 0: Cursor ground point, ASL <ARRAY>
 * 1: Slots wanted <NUMBER>
 * 2: Least distance between two slots, m <NUMBER>
 * 3: Soldiers being ordered, never treated as occupants <ARRAY> (default: [])
 *
 * Return Value:
 * Slots, nearest-to-cursor first (layout SLOT_* in script_component.hpp); [] when the
 * cursor has no cover near it <ARRAY>
 *
 * Example:
 * [_posASL, 6, 1.5, _units] call rtz_cover_fnc_findSlots
 *
 * Public: No
 */

params ["_centre", "_wanted", "_spacing", ["_ordered", []]];

private _first = [_centre, HEADINGS] call FUNC(probeCover);

if (_first isEqualTo []) exitWith {[]};

// Where friendly soldiers already stand, taken once for the whole plan. The radius
// reaches the furthest candidate the search below can try.
// The side is the ordered squad's, falling back to the curator's own: a curator's
// body can be a virtual entity whose logic side is friendly to everyone.
private _side = side group (_ordered param [0, player]);
private _occupied = (
    (ASLToAGL _centre) nearEntities ["CAManBase", LATERAL_STEPS * LATERAL_STEP + SEARCH_REACH * 2]
) select {
    alive _x && {!(_x in _ordered)} && {((side group _x) getFriend _side) >= 0.6}
} apply {getPosASL _x};

private _fnc_free = {
    private _at = _this select SLOT_POS;
    _occupied findIf {(_x distance2D _at) < OCCUPIED_RADIUS} == -1
};

private _slots = [[], [_first]] select (_first call _fnc_free);

if (_wanted <= count _slots) exitWith {_slots};

private _dir = _first select SLOT_DIR;
private _forward = [sin _dir, cos _dir, 0];
private _right = [sin (_dir + 90), cos (_dir + 90), 0];

// A candidate on open terrain sits on the terrain under it, so a slope along the cover
// line does not drive the probe ray into the hillside (which would read as cover) or
// lift it clear of a low wall. A cursor over a floor or a roof keeps that floor's
// height instead: terrain under a building is no guide to its storeys.
private _onTerrain = abs ((_centre select 2) - getTerrainHeightASL _centre) < 0.3;

private _budget = PROBE_BUDGET;

scopeName "search";

{
    private _row = _centre vectorAdd (_forward vectorMultiply _x);

    for "_i" from 1 to LATERAL_STEPS do {
        {
            private _candidate = _row vectorAdd (_right vectorMultiply (_x * _i * LATERAL_STEP));

            if (_onTerrain) then {
                _candidate set [2, getTerrainHeightASL _candidate];
            };

            // Spaced off every slot already taken before spending a probe on it, and
            // again after, because the slot a probe returns is not the candidate point.
            if (_slots findIf {((_x select SLOT_POS) distance2D _candidate) < _spacing} == -1) then {
                _budget = _budget - 1;

                private _slot = [_candidate, [_dir]] call FUNC(probeCover);

                if (_slot isNotEqualTo []
                    && {_slots findIf {((_x select SLOT_POS) distance2D (_slot select SLOT_POS)) < _spacing} == -1}
                    && {_slot call _fnc_free}
                ) then {
                    _slots pushBack _slot;
                };
            };

            // "search" names the FUNCTION's own scope, so breakOut leaves the function:
            // the value has to ride on it, or the trailing _slots never runs and the
            // caller gets nil.
            if (count _slots >= _wanted || _budget <= 0) then {_slots breakOut "search"};
        } forEach [1, -1];
    };
} forEach [0, SEARCH_REACH, -SEARCH_REACH];

_slots
