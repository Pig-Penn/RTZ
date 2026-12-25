#include "script_component.hpp"
/*
 * Author: Maxim
 * Whether an assembly still owns its crew: false once any man in it has been given a
 * newer errand, a Reset or a Discipline stance since the order was taken. Every
 * delayed step of the assembly asks this before it touches a man or his bag.
 *
 * Arguments:
 * 0: Crew tokens, [unit, errand token] pairs; a null unit or a token of -1 is an empty
 *    slot and never counts as superseded <ARRAY>
 *
 * Return Value:
 * Still current <BOOL>
 *
 * Example:
 * [_tokens] call rtz_assemble_fnc_tokensCurrent
 *
 * Public: No
 */

params ["_tokens"];

_tokens findIf {
    _x params ["_unit", "_token"];
    !isNull _unit && {_token >= 0} && {([_unit] call EFUNC(common,errandToken)) != _token}
} == -1
