#include "script_component.hpp"
/*
 * Author: Maxim
 * Installs the Take Cover session's input handlers on the curator display.
 *
 * Left click sends the squad to the slots on show; it does nothing while none are
 * shown, so a click in open ground leaves the session open rather than ordering
 * nobody. Right click and Escape cancel. Alt cycles the slot spacing.
 *
 * The cursor is NOT read here. Every plan is made in FUNC(drawAim) on PLAN_INTERVAL;
 * MouseMoving fires per pixel of travel and a plan is up to PROBE_BUDGET probes.
 *
 * Arguments:
 * 0: Curator display <DISPLAY>
 *
 * Return Value:
 * [[type, id], ...] for FUNC(endAiming) to remove <ARRAY>
 *
 * Example:
 * [_display] call rtz_cover_fnc_handleAimInput
 *
 * Public: No
 */

params ["_display"];

private _handlers = [];

_handlers pushBack ["MouseButtonDown", _display displayAddEventHandler ["MouseButtonDown", {
    params ["", "_button"];

    if (GVAR(aiming) isEqualTo []) exitWith {false};

    if (_button == 1) exitWith {
        call FUNC(endAiming);
        true
    };

    if (_button != 0) exitWith {false};

    // Frame guard, not a one-shot flag: the press that opened this session may or may
    // not reach this handler too, depending on engine ordering (rtz_airstrike's
    // FUNC(beginAiming)).
    if (diag_frameNo <= (GVAR(aiming) select AIM_FRAME)) exitWith {true};

    // A press over the curator's panels belongs to the panel. After the frame guard,
    // never before — see EFUNC(common,placementPreview).
    if (!call zen_common_fnc_isCursorOnMouseArea) exitWith {false};

    GVAR(aiming) params ["_units", "", "", "_plan"];

    private _slots = _plan param [0, []];

    // Nothing on show — swallow the press and keep the session open.
    if (_slots isEqualTo []) exitWith {true};

    call FUNC(endAiming);

    [_units, _slots] call FUNC(orderCover);

    true
}]];

_handlers pushBack ["KeyDown", _display displayAddEventHandler ["KeyDown", {
    params ["", "_key"];

    if (GVAR(aiming) isEqualTo []) exitWith {false};

    if (_key == DIK_ESCAPE) exitWith {
        call FUNC(endAiming);
        true
    };

    if (_key == DIK_LALT) exitWith {
        // KeyDown auto-repeats while the key is held, so one press is latched here
        // and released by the KeyUp handler below — otherwise holding Alt spins
        // through every spacing.
        if (GVAR(aiming) select AIM_ALTHELD) exitWith {true};
        GVAR(aiming) set [AIM_ALTHELD, true];

        private _next = ((GVAR(aiming) select AIM_SPACING) + 1) mod (count SPACINGS);
        GVAR(aiming) set [AIM_SPACING, _next];

        // Re-plan on the next frame rather than waiting for the cursor to move.
        GVAR(aiming) set [AIM_PLANAT, 0];
        GVAR(aiming) set [AIM_CENTRE, []];

        true
    };

    false
}]];

_handlers pushBack ["KeyUp", _display displayAddEventHandler ["KeyUp", {
    params ["", "_key"];

    if (_key != DIK_LALT || {GVAR(aiming) isEqualTo []}) exitWith {false};

    GVAR(aiming) set [AIM_ALTHELD, false];

    true
}]];

_handlers
