#include "script_component.hpp"
/*
 * Author: Maxim
 * Failure hook for one soldier's walk to cover (EFUNC(common,approach)'s onFail: the
 * timeout, his death, or his ownership moving): ends any rush, then returns him to
 * his squad with common's clearErrand.
 *
 * The rush ends without the standing animation — he is about to rejoin formation, and
 * his own AI picks the next move.
 *
 * Arguments:
 * 0: Soldier <OBJECT>
 * (further arguments are approach's payload, ignored)
 *
 * Return Value:
 * None
 *
 * Example:
 * [_unit] call rtz_cover_fnc_failCover
 *
 * Public: No
 */

params ["_unit"];

[_unit, false] call FUNC(rushEnd);

[_unit] call EFUNC(common,clearErrand);
