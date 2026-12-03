#include "script_component.hpp"
/*
 * Author: Maxim
 * RENDER_WORLD renderer for the Take Cover session: re-plans the slots under the
 * cursor on PLAN_INTERVAL and draws them every frame.
 *
 * A slot is drawn as the stance its man will take there, with a short tick toward the
 * cover he will face. The label rides on the first slot only and is composed inside
 * the throttle, never per frame. With no cover in reach, a red marker at the cursor
 * says so.
 *
 * A re-plan is skipped while the cursor has moved less than REPLAN_MOVE, so a curator
 * holding still costs nothing beyond the draw calls; Alt forces one.
 *
 * Arguments:
 * 0: Frame context (CTX_* in rtz_core's script_macros_core.hpp) <ARRAY>
 *
 * Return Value:
 * None
 *
 * Example:
 * [_ctx] call rtz_cover_fnc_drawAim
 *
 * Public: No
 */

params ["_ctx"];

if (GVAR(aiming) isEqualTo []) exitWith {};

GVAR(aiming) params ["_units", "", "", "_plan", "_planAt", "_lastCentre", "_spacingIndex"];

private _now = _ctx select CTX_NOW;

// On the plan throttle, and before anything that can skip the re-plan (a still
// cursor, the cursor over a panel): units that died, mounted or were taken over are
// dropped — the same test FUNC(orderCover) applies at the click — and a smaller squad
// forces a fresh plan.
if (_now >= _planAt) then {
    private _alive = _units select {IS_COVER_UNIT(_x)};

    if (count _alive != count _units) then {
        _units = _alive;
        _lastCentre = [];
        GVAR(aiming) set [AIM_UNITS, _units];
        GVAR(aiming) set [AIM_CENTRE, []];
    };
};

// Nobody left to send: close the session rather than go on previewing slots for no
// one. Safe from inside a renderer — EFUNC(core,unregisterRenderer) swaps in a new
// array and the frame loop finishes the old one.
if (_units isEqualTo []) exitWith {
    call FUNC(endAiming);
};

// Over a panel the cursor projects onto whatever lies behind it, so the last plan is
// kept instead of chasing that point.
if (_now >= _planAt && {call zen_common_fnc_isCursorOnMouseArea}) then {
    GVAR(aiming) set [AIM_PLANAT, _now + PLAN_INTERVAL];

    // [] call, not a bare call: a bare call hands on this renderer's own _this
    // ([_ctx]), which cursorSurface's typed params would reject every tick.
    private _centre = ([] call EFUNC(common,cursorSurface)) select 0;

    if (_lastCentre isNotEqualTo [] && {(_centre distance _lastCentre) < REPLAN_MOVE}) exitWith {};

    private _spacing = SPACINGS select _spacingIndex;
    private _slots = [_centre, count _units, _spacing, _units] call FUNC(findSlots);

    private _label = if (_slots isEqualTo []) then {
        LLSTRING(HintNoCover)
    } else {
        format ["%1  %2/%3    %4 %5 m", LLSTRING(HintCover), count _slots, count _units, LLSTRING(HintSpacing), _spacing]
    };

    _plan = [_slots, _label, _centre];

    GVAR(aiming) set [AIM_PLAN, _plan];
    GVAR(aiming) set [AIM_CENTRE, _centre];
};

if (_plan isEqualTo []) exitWith {};

_plan params ["_slots", "_label", "_centre"];

if (_slots isEqualTo []) exitWith {
    drawIcon3D [ICON_NO_COVER, COLOR_INVALID, ASLToAGL _centre, MARKER_SIZE, MARKER_SIZE, 0, _label, 1, HINT_TEXT_SIZE, "RobotoCondensed"];
};

{
    _x params ["_pos", "", "_dir", "_stance"];

    private _at = ASLToAGL _pos;
    private _icon = [ICON_STANCE_MIDDLE, ICON_STANCE_UP] select (_stance isEqualTo "UP");

    drawIcon3D [
        _icon, COLOR_SLOT, _at vectorAdd [0, 0, 0.3],
        MARKER_SIZE, MARKER_SIZE, 0,
        ["", _label] select (_forEachIndex == 0),
        1, HINT_TEXT_SIZE, "RobotoCondensed"
    ];

    drawLine3D [
        _at vectorAdd [0, 0, 0.1],
        _at vectorAdd [(sin _dir) * FACING_LENGTH, (cos _dir) * FACING_LENGTH, 0.1],
        COLOR_SLOT
    ];
} forEach _slots;
