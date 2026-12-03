#include "script_component.hpp"
/*
 * Author: Maxim
 * Opens the Take Cover session: the selected squad's cover slots follow the cursor,
 * a left click sends them, right click or Escape cancels, and Alt cycles the spacing.
 *
 * A context action rather than a takeover of Zeus's own right-click move (which is
 * what Zeus Wargame does): it costs nothing while it is closed, and the vanilla move
 * stays exactly as the curator knows it.
 *
 * Entirely client-local until the click. Same guards and frame-guard recipe as
 * rtz_dig's session, which carries the reasoning for each.
 *
 * Arguments:
 * 0: Context position ASL <ARRAY> (unused; ZEN's context signature)
 * 1: Selected objects <ARRAY>
 *
 * Return Value:
 * A session was opened <BOOL>
 *
 * Example:
 * [_position, _objects] call rtz_cover_fnc_beginAiming
 *
 * Public: No
 */

params ["", "_objects"];

private _display = findDisplay IDD_RSCDISPLAYCURATOR;
if (isNull _display) exitWith {false};

// Another modal picker already owns the mouse — see EFUNC(common,pickerActive).
if (call EFUNC(common,pickerActive)) exitWith {false};

// Normally unreachable: an open session holds zen_common_selectPositionActive, so the
// test above refuses. Kept as a guard for a ZEN picker that cleared that flag on its
// own way out while this session was open; opening over a live session would orphan
// its display handlers.
if (GVAR(aiming) isNotEqualTo []) then {
    call FUNC(endAiming);
};

// Resolved once, here. Capped so a huge selection cannot ask the search for more
// slots than the setting allows; the rest stay with their squads.
private _units = _objects select {IS_COVER_UNIT(_x)};
_units resize ((count _units) min GVAR(maxUnits));

if (_units isEqualTo []) exitWith {false};

GVAR(aiming) = [_units, [], diag_frameNo, [], 0, [], 0, false];

// Stand ZEN's pickers down for the session's lifetime. Set after the endAiming call
// above, which clears it.
zen_common_selectPositionActive = true;

GVAR(aiming) set [AIM_HANDLERS, [_display] call FUNC(handleAimInput)];

[QGVAR(aim), LINKFUNC(drawAim), RENDER_WORLD, 60] call EFUNC(core,registerRenderer);

true
