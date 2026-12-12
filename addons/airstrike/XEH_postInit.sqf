#include "script_component.hpp"

// The aim session's other three exits — commit, right-click, Escape — are all
// handlers on the curator display itself, so none of them fire if the display
// goes away out from under an open session: the curator exits Zeus, is kicked
// from curation, disconnects, or the display closes some other way mid-drag.
// This is the only exit that catches the display going away underneath it.
// FUNC(endAiming) already early-exits when GVAR(aiming) isEqualTo [], so calling
// it unconditionally on every display close costs nothing when no session is open.
["zen_curatorDisplayUnloaded", {call FUNC(endAiming)}] call CBA_fnc_addEventHandler;

// Sent by FUNC(orderStrike) on the curator's client, targeted at the machine that owns
// the aircraft.
[QGVAR(execute), LINKFUNC(executeStrike)] call CBA_fnc_addEventHandler;

// Sent by FUNC(endStrike) when a strike ends with its aircraft and driver on different
// machines. The receiving copy re-runs the same teardown and picks out whatever is
// local to it; _reroute is false so a split pair cannot bounce the event back and
// forth between two owners forever.
[QGVAR(release), {
    params ["_record", "_reroute"];
    [_record, _reroute] call FUNC(endStrike);
}] call CBA_fnc_addEventHandler;

// A strike whose machine left mid-run. The record and its PFH lived only there, so
// the machine that gains the aircraft (the server, when a curator's client drops)
// finds QGVAR(strike) still published and no record of its own: it tears the strike
// down from what FUNC(executeStrike) published, restoring the group's behaviour and
// combat mode (group state travels; the disableAI flags do not, Gotchas §4) and
// deleting the laser mark. A class handler, as rtz_captive's, because a per-object
// "Local" handler exists only on the machine that just lost the object. On an
// ordinary transfer the old owner's tick tears down as well; both restore the same
// captured values, so the second is harmless.
["Plane", "Local", {
    params ["_vehicle", "_local"];
    if (!_local) exitWith {};
    private _published = _vehicle getVariable QGVAR(strike);
    if (isNil "_published") exitWith {};
    if (GVAR(active) findIf {(_x select STRIKE_PLANE) isEqualTo _vehicle} != -1) exitWith {};

    _published params [["_driver", objNull], ["_restore", []], ["_laser", objNull]];
    private _record = [];
    _record resize (STRIKE_EGRESS + 1);
    _record set [STRIKE_PLANE, _vehicle];
    _record set [STRIKE_DRIVER, _driver];
    _record set [STRIKE_RESTORE, _restore];
    _record set [STRIKE_LASER, _laser];
    [_record] call FUNC(endStrike);
}] call CBA_fnc_addClassEventHandler;
