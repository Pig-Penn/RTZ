#include "script_component.hpp"
/*
 * Author: Maxim
 * Keybind handler: toggles Discipline on the curator's current selection.
 *
 * Arguments:
 * None
 *
 * Return Value:
 * Press was handled (consumed) <BOOL>
 *
 * Example:
 * call rtz_discipline_fnc_keybind
 *
 * Public: No
 */

// Zeus open, and not typing in ZEN's search box
CHECK_CURATOR_INPUT;

if (!GVAR(enabled)) exitWith { false };

// SELECTED_OBJECTS and SELECTED_GROUPS are disjoint (a group-icon pick lands
// only in the second); FUNC(collectUnits) takes both.
[SELECTED_OBJECTS, SELECTED_GROUPS] call FUNC(toggle)
