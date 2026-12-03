#include "script_component.hpp"
/*
 * Author: Maxim
 * Keybind handler for the stance keybinds (unbound by default): toggles the
 * stance on the curator's current selection.
 *
 * Arguments:
 * 0: Stance, STANCE_HOLD or STANCE_DEFENSIVE <NUMBER>
 *
 * Return Value:
 * Press was handled (consumed) <BOOL>
 *
 * Example:
 * [1] call rtz_discipline_fnc_stanceKeybind
 *
 * Public: No
 */

params ["_stance"];

// Zeus open, and not typing in ZEN's search box
CHECK_CURATOR_INPUT;

if (!GVAR(enabled)) exitWith { false };

[SELECTED_OBJECTS, SELECTED_GROUPS, _stance] call FUNC(stanceToggle)
