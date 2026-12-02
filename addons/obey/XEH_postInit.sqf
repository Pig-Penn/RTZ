#include "script_component.hpp"

// Registered unconditionally on every machine, not behind GVAR(enabled): the
// handler is inert until something sends to it, and the toggle targets each
// unit's OWNER (disableAI only works where the unit is local) — the server, a
// curator's client, or a headless client. rtz_control's Reset and rtz_captive's
// stand-down also raise this event by name, without depending on this component.
[QGVAR(apply), LINKFUNC(apply)] call CBA_fnc_addEventHandler;

// disableAI is stored per machine and does not travel with the unit, so whoever
// gains a Tight Control unit re-applies it (same reasoning, and the same class
// handler, as rtz_captive's surrender). A class handler because a per-unit
// "Local" handler exists only on the machine that just LOST the unit. Fires on
// ownership transitions only, never on a clock.
["CAManBase", "Local", {
    params ["_unit", "_local"];
    if (!_local) exitWith {};
    if !(_unit getVariable [QGVAR(on), false]) exitWith {};
    [[_unit], true, true] call FUNC(apply);
}] call CBA_fnc_addClassEventHandler;
