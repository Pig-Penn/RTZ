#include "script_component.hpp"
/*
 * Author: Maxim
 * Looks outward from one ground point for something to hide behind, and reports the
 * spot behind the nearest such thing.
 *
 * The direction of the obstacle IS the facing. Nothing here asks where the enemy is:
 * a man put behind a wall faces the wall, which is what Zeus Wargame does too, and it
 * means the curator chooses the threat side simply by choosing which side of the
 * cover he points at.
 *
 * What counts as cover is whatever stops a FIRE-geometry ray at PROBE_HEIGHT, with
 * terrain included — so a trench (rtz_dig's included), ditch or crest qualifies on
 * the same test as a wall, with no special case. Bushes have no fire geometry and are
 * not cover. Men are looked THROUGH, on every ray: a squad must not take cover behind
 * each other, and a man already crouched at a wall must not hide that wall from the
 * probe, read as a blocked eye line, or stand in for the floor. Re-ordering a squad
 * along the wall it already holds is the common case; reading only the first hit
 * threw the whole heading away whenever a soldier was nearest.
 *
 * A spot is kept only if it also leaves a line of fire. Its stance is the lowest eye
 * line the obstacle stays below: blocked at 0.5 m but clear at 0.9 m is crouched,
 * blocked at 0.9 m but clear at 1.5 m is standing. A wall higher than a standing man
 * is tried as a corner instead — a sidestep of LEAN_OFFSET either way that clears it
 * — and refused if neither does: a man facing a blank wall can hide but not fight.
 *
 * Up to seven short rays per heading, each reading up to PROBE_HITS surfaces, and
 * nothing else. The caller bounds how many
 * of these run per plan (PROBE_BUDGET).
 *
 * Arguments:
 * 0: Ground point to probe from, ASL <ARRAY>
 * 1: Headings to probe, degrees <ARRAY>
 *
 * Return Value:
 * Slot [posASL, distance, facing, stance] (layout SLOT_* in script_component.hpp),
 * or [] when there is no usable cover within SEARCH_REACH <ARRAY>
 *
 * Example:
 * [_posASL, [0, 90, 180, 270]] call rtz_cover_fnc_probeCover
 *
 * Public: No
 */

params ["_centre", "_headings"];

// The first surface on a ray that is not a man, or [] when there is none. Terrain
// comes back as objNull, and is solid like anything else. lineIntersectsSurfaces
// returns one hit per object by default, so PROBE_HITS hits are PROBE_HITS objects.
private _fnc_solid = {
    params ["_from", "_to", "_lod"];

    private _hits = lineIntersectsSurfaces [_from, _to, objNull, objNull, true, PROBE_HITS, _lod, "NONE"];
    private _index = _hits findIf {
        private _obj = _x select 2;
        isNull _obj || {!(_obj isKindOf "CAManBase")}
    };

    // Not `[[], _hits select _index] select ...`: both elements are evaluated, and
    // select -1 is an error.
    if (_index == -1) then {[]} else {_hits select _index}
};

private _base = _centre vectorAdd [0, 0, PROBE_HEIGHT];
private _best = [];

{
    private _dir = _x;
    private _step = [sin _dir, cos _dir, 0];

    private _hit = [_base, _base vectorAdd (_step vectorMultiply SEARCH_REACH), "FIRE"] call _fnc_solid;

    if (_hit isEqualTo []) then {continue};

    _hit params ["_hitPos", "", "_hitObj"];

    private _hitDist = _base distance2D _hitPos;

    if (_hitDist < MIN_HIT) then {continue};

    // The nearest obstacle wins; a further one cannot beat what is already held.
    if (_best isNotEqualTo [] && {_hitDist >= (_best select SLOT_DIST)}) then {continue};

    // Stand SLOT_BACK behind the face, or at the probe point itself when the face is
    // nearer than that. Either way the spot lies on the ray just cast, so the probe
    // has already shown nothing solid stands in it at PROBE_HEIGHT.
    private _spot = _base vectorAdd (_step vectorMultiply (_hitDist - (SLOT_BACK min _hitDist)));

    if (surfaceIsWater _spot) then {continue};

    // Terrain is cover only where it has a lip — a trench wall, a ditch side, a crest
    // — not where the ground simply keeps rising. Compared as rise per metre in front
    // of the spot against behind it, so a uniform slope (same gradient both sides) is
    // refused however steep it is. Terrain lookups only, no rays.
    if (isNull _hitObj) then {
        private _here = getTerrainHeightASL _spot;
        private _front = ((getTerrainHeightASL _hitPos) - _here) / ((_spot distance2D _hitPos) max 0.3);
        private _back = (_here - getTerrainHeightASL (_spot vectorAdd (_step vectorMultiply -TERRAIN_BACK))) / TERRAIN_BACK;

        if (_front - _back < TERRAIN_LIP) then {continue};
    };

    // The floor under the spot: terrain, a roof, a bridge deck. None within
    // GROUND_SPAN means a drop or another storey, and the spot is refused.
    private _floor = [
        _spot vectorAdd [0, 0, GROUND_SPAN - PROBE_HEIGHT],
        _spot vectorAdd [0, 0, -GROUND_SPAN - PROBE_HEIGHT],
        "GEOM"
    ] call _fnc_solid;

    if (_floor isEqualTo []) then {continue};

    private _ground = _floor select 0;
    private _reach = _step vectorMultiply ((SLOT_BACK min _hitDist) + LOS_BEYOND);

    // Which eye lines the obstacle blocks, lowest first.
    private _blocked = LOS_HEIGHTS apply {
        private _eye = _ground vectorAdd [0, 0, _x];
        ([_eye, _eye vectorAdd _reach, "FIRE"] call _fnc_solid) isNotEqualTo []
    };

    _blocked params ["_lowBlocked", "_midBlocked", "_highBlocked"];

    // Clear at prone height from the spot itself: whatever the probe hit was thinner
    // or higher than it looked from the probe point. Not cover.
    if (!_lowBlocked) then {continue};

    private _stance = "";

    if (!_midBlocked) then {
        _stance = "MIDDLE";
    } else {
        if (!_highBlocked) then {
            _stance = "UP";
        } else {
            // Taller than a standing man: try it as a corner.
            {
                private _side = [sin (_dir + _x), cos (_dir + _x), 0] vectorMultiply LEAN_OFFSET;
                private _eye = _ground vectorAdd _side vectorAdd [0, 0, LEAN_HEIGHT];

                if (([_eye, _eye vectorAdd _reach, "FIRE"] call _fnc_solid) isEqualTo []) then {
                    _ground = _ground vectorAdd _side;
                    _stance = "UP";
                    break;
                };
            } forEach [90, -90];
        };
    };

    if (_stance isEqualTo "") then {continue};

    _best = [_ground, _hitDist, _dir, _stance];
} forEach _headings;

_best
