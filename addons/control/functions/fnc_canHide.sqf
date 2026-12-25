#include "script_component.hpp"
/*
 * Author: Maxim
 * Whether Squad Hide may hide and freeze this unit: an AI that is not sharing a
 * vehicle with a player. Hiding the crew around a player would leave him in a
 * vehicle that nobody drives.
 *
 * Asked by FUNC(collectHideEntities), so the action is only offered where it
 * would do something, and by FUNC(squadHideApply), which does it.
 *
 * Arguments:
 * 0: Unit <OBJECT>
 *
 * Return Value:
 * The unit may be hidden <BOOL>
 *
 * Example:
 * [_unit] call rtz_control_fnc_canHide
 *
 * Public: No
 */

params ["_unit"];

!isPlayer _unit && {crew objectParent _unit findIf {isPlayer _x} == -1}
