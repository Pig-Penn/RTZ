#include "script_component.hpp"
/*
 * Author: Maxim
 * CLIENT. Aim-stream renderer ("Draw Aim"): a short line along each watched hull's
 * weapon, from where it leaves the body to where it points, so the curator sees
 * where a unit is PHYSICALLY aimed this moment. Draw Targets shows the AI's intent
 * (what it means to shoot and where it thinks that is); this shows the barrel, and
 * the gap between the two is the turn the unit still has to make.
 *
 * Registered as a RENDER_WORLD renderer by EFUNC(core,toggleOverlay) while the
 * overlay is on. The snapshot (FUNC(gatherAim)) only says which weapon to follow
 * and its muzzle memory point; the direction is `weaponDirection`, read here every
 * frame. Weapon orientation is network-synced state the client already renders, so
 * the read needs no locality: the line follows a remote unit's barrel as smoothly
 * as the model does.
 *
 * The origin is the eyes for a man (where his sight line starts) and the gun's
 * muzzle point for a vehicle. The line runs AIM_LEN_MAN / AIM_LEN_VEH metres, cut
 * short where it meets the ground (one terrain intersection per hull per frame,
 * at most SEL_MAX_HULLS of them), and ends in a dot. "Close enough" is the bar:
 * it shows the bore line, not the ballistic path.
 *
 * Arguments:
 * 0: Frame context, see the CTX_* indices in script_component.hpp <ARRAY>
 *
 * Return Value:
 * None
 *
 * Example:
 * _ctx call rtz_hud_fnc_drawAim
 *
 * Public: No
 */

params ["_ctx"];

private _record = EGVAR(core,streamData) get STREAM_AIM;
if (isNil "_record") exitWith {};                       // no snapshot yet

private _entries = _record select 0;
if (_entries isEqualTo []) exitWith {};

private _camPos = _ctx select CTX_CAMPOS;

{
    _x params ["_unit", "_veh", "_isMan", "_weapon", "_point"];
    if (!alive _veh) then { continue };

    private _from = [];
    private _len  = AIM_LEN_VEH;

    if (_isMan) then {
        // Mounted since the snapshot: his hull's entry takes over on the next
        // poll, and until then his own weaponDirection describes a seat
        if (!isNull objectParent _veh) then { continue };
        _weapon = currentWeapon _veh;
        _from = eyePos _veh;
        _len  = AIM_LEN_MAN;
    } else {
        // A memory point the model lacks answers the model origin, [0,0,0]: draw
        // from above the hull's centre then, as for a config that names none
        private _local = if (_point isEqualTo "") then { [0, 0, 0] } else {
            _veh selectionPosition [_point, "Memory"]
        };
        _from = if (_local isEqualTo [0, 0, 0]) then {
            (getPosASLVisual _veh) vectorAdd [0, 0, AIM_HULL_LIFT]
        } else {
            _veh modelToWorldVisualWorld _local
        };
    };
    if (_weapon isEqualTo "") then { continue };

    private _dir = _veh weaponDirection _weapon;
    // A weapon the unit no longer holds answers a zero vector until the next poll
    if (_dir isEqualTo [0, 0, 0]) then { continue };

    private _fromAGL = ASLToAGL _from;
    private _camDist = _camPos distance _fromAGL;
    if (_camDist > MAX_DRAW_DIST) then { continue };

    private _to  = _from vectorAdd (_dir vectorMultiply _len);
    private _hit = terrainIntersectAtASL [_from, _to];
    if (_hit isNotEqualTo [0, 0, 0]) then { _to = _hit };
    private _toAGL = ASLToAGL _to;

    private _color = COLOR_AIM_RGB + [linearConversion [FADE_NEAR, MAX_DRAW_DIST, _camDist, 1, 0.3, true]];

    drawLine3D [_fromAGL, _toAGL, _color];
    drawIcon3D [ICON_AIM_END, _color, _toAGL, AIM_END_SIZE, AIM_END_SIZE, 0];
} forEach _entries;
