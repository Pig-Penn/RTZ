#include "script_component.hpp"
/*
 * Author: Maxim
 * Gate in front of ZEN's Heal module, installed the same way as FUNC(moduleArsenal)
 * and for the same reasons; see that function. It answers to the servicing setting
 * rather than the arsenal one.
 *
 * Arguments:
 * 0: Logic <OBJECT>
 *
 * Return Value:
 * None
 *
 * Example:
 * [_logic] call rtz_restrict_fnc_moduleHeal
 *
 * Public: No
 */

params ["_logic"];

private _unit = attachedTo _logic;

if (GVAR(enabled) && {!isNull _unit} && {!([_unit] call FUNC(canEditEntity))}) exitWith {
    deleteVehicle _logic;

    [LSTRING(MsgOutsideZone)] call zen_common_fnc_showMessage;
};

_this call zen_modules_fnc_moduleHeal
