#include "script_component.hpp"
/*
 * Author: Maxim
 * Cancel whatever RTZ errand a unit is on, from outside it: an order that takes the
 * man away from his errand (rtz_control's Reset, an rtz_discipline stance) calls this
 * so the errand ends instead of carrying on underneath the new order.
 *
 * Supersedes the errand by advancing its token (QGVAR(approachOrder)), which is the one
 * signal every errand already watches: FUNC(approach)'s wait exits silently, the job
 * steps and rtz_cover's sprint and hold stop on it. Then undoes what FUNC(approach)
 * forced for the walk and stamps the new token ended, exactly as FUNC(clearErrand)
 * does, so rtz_discipline's sweep sees an errand that is over rather than one that
 * still owns him.
 *
 * Also raises the local event QGVAR(errandTakeover) [unit], as FUNC(approach) does: the
 * components that move a man by hand let go of him on it at once.
 *
 * Unlike FUNC(clearErrand) it does NOT doFollow: the caller is about to give its own
 * order (a Reset's taskReset, a stance's doStop), and a formation move here would
 * only fight it. Without that, an errand interrupted this way used to run on: the
 * walk timed out with a failure toast and ran its fail hook (an assemble then built
 * the weapon in place after the Reset), and a cover sprint kept running and re-sent
 * its own walk.
 *
 * Arguments:
 * 0: Units <ARRAY of OBJECT, or OBJECT> - objNull entries are skipped
 *
 * Return Value:
 * None
 *
 * Example:
 * [units _grp] call rtz_common_fnc_endErrand
 *
 * Public: No
 */

params ["_units"];

if (_units isEqualType objNull) then {_units = [_units]};

{
    if (isNull _x) then { continue };

    // Public, like every write of this token: server-side jobs read it too.
    private _token = ([_x] call FUNC(errandToken)) + 1;
    _x setVariable [QGVAR(approachOrder), _token, true];
    _x setVariable [QGVAR(errandEnded), _token, true];

    // At once, on the machine that moves him: a puppet (rtz_cover's sprint, an rtz_path
    // walk) has to give MOVE and ANIM back before the caller's own order touches them.
    if (local _x) then {[QGVAR(errandTakeover), [_x]] call CBA_fnc_localEvent};

    _x setVariable ["lambs_danger_forceMove", nil];
    // setUnitPosWeak is argument-local; the token writes above are public and need no owner.
    if (alive _x && {local _x} && {isNull objectParent _x}) then {
        _x setUnitPosWeak "AUTO";
    };
} forEach _units;
