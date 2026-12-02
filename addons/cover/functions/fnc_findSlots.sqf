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
 * Arguments:
 * 0: Cursor ground point, ASL <ARRAY>
 * 1: Slots wanted <NUMBER>
 * 2: Least distance between two slots, m <NUMBER>
 *
 * Return Value:
 * Slots, nearest-to-cursor first (layout SLOT_* in script_component.hpp); [] when the
 * cursor has no cover near it <ARRAY>
 *
 * Example:
 * [_posASL, 6, 1.5] call rtz_cover_fnc_findSlots
 *
 * Public: No
 */

params ["_centre", "_wanted", "_spacing"];

private _first = [_centre, HEADINGS] call FUNC(probeCover);

if (_first isEqualTo []) exitWith {[]};

private _slots = [_first];

if (_wanted <= 1) exitWith {_slots};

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
