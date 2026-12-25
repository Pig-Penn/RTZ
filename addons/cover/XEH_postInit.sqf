#include "script_component.hpp"

// The aim session's other exits (click, right-click, Escape) are handlers on the
// curator display itself, so none of them fire if the display goes away under an
// open session. FUNC(endAiming) early-exits when no session is open.
["zen_curatorDisplayUnloaded", {call FUNC(endAiming)}] call CBA_fnc_addEventHandler;

// Sent by FUNC(orderCover) from the ordering curator's client, targeted at the
// machine the unit is local to — AI orders do nothing anywhere else (Gotchas §4).
[QGVAR(take), LINKFUNC(takeCover)] call CBA_fnc_addEventHandler;

// Another order has taken the man (EFUNC(common,endErrand), EFUNC(common,approach)). End
// the sprint in the same step rather than on the next frame: an rtz_path walk saves and
// clears the same MOVE and ANIM, and reading them mid-sprint it would "restore" them off
// for the rest of the mission.
[QEGVAR(common,errandTakeover), {[_this select 0, false] call FUNC(rushEnd)}] call CBA_fnc_addEventHandler;
