#include "script_component.hpp"
/*
 * Author: Maxim
 * ZEN context condition for Take Cover: the feature is on and the selection holds at
 * least one soldier who can be ordered into cover.
 *
 * Evaluated on every context-menu open, so it stops at the first match (findIf).
 *
 * Arguments:
 * 0: Context position ASL <ARRAY> (unused; ZEN's context signature)
 * 1: Selected objects <ARRAY>
 *
 * Return Value:
 * Action available <BOOL>
 *
 * Example:
 * [_position, _objects] call rtz_cover_fnc_canTakeCover
 *
 * Public: No
 */

params ["", "_objects"];

GVAR(enabled) && {(_objects findIf {IS_COVER_UNIT(_x)}) != -1}
