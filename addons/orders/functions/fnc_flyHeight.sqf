#include "script_component.hpp"
/*
 * Author: Maxim
 * Keybind handler: raises or lowers the AI fly-in height of the Zeus-selected
 * aircraft, RTS-style, without opening a context-menu action first. Each
 * press nudges the height by GVAR(heliHeightStep) metres in the given
 * direction; only AI-piloted aircraft actually obey flyInHeight, so a
 * player-flown or empty helicopter is a harmless no-op.
 *
 * Applies to whole aircraft from the current selection (an individually
 * selected crew member is skipped; select the aircraft to order it).
 * flyInHeight is a local-effect command, so each helicopter gets a
 * QGVAR(adjustHeliHeight) event targeted at the aircraft itself — CBA
 * delivers it to whatever machine the vehicle is local to (server, headless
 * client, or a remote-controlling player), so no locality checks or server
 * round-trip are needed; handler registered on
 * every machine in XEH_postInit).
 *
 * Arguments:
 * 0: Direction: 1 to raise, -1 to lower <NUMBER>
 *
 * Return Value:
 * Press was handled (consumed) <BOOL>
 *
 * Example:
 * [1] call rtz_orders_fnc_flyHeight
 *
 * Public: No
 */

params [["_dir", 0, [0]]];

// Zeus open, and not typing in ZEN's search box
CHECK_CURATOR_INPUT;

// Whole aircraft from the current Zeus selection. A crewed-in man fails the
// objectParent test and is skipped. Helicopter + Plane rather than the broader
// "Air", which also catches ParachuteBase — flyInHeight is meaningful on both
// rotary and fixed wing (VTOLs are Plane), but not on a canopy.
//
// A group picked by its icon arrives as its men, so its pilot stands for his aircraft.
// The pilot only: a squad riding as passengers does not get to move the helicopter.
private _candidates = +SELECTED_OBJECTS;
{
    if (_x isEqualType grpNull) then {
        {
            private _hull = objectParent _x;
            if (!isNull _hull && {driver _hull isEqualTo _x}) then {_candidates pushBackUnique _hull};
        } forEach units _x;
    };
} forEach SELECTED_GROUPS;

private _aircraft = _candidates select {
    (_x isKindOf "Helicopter" || {_x isKindOf "Plane"})
    && {alive _x}
    && {isNull objectParent _x}
};
if (_aircraft isEqualTo []) exitWith {false};

private _delta = _dir * GETGVAR(heliHeightStep,5);

{
    [QGVAR(adjustHeliHeight), [_x, _delta], _x] call CBA_fnc_targetEvent;
} forEach _aircraft;

[LSTRING(MsgFlyHeight), ["", "+"] select (_delta > 0), _delta] call zen_common_fnc_showMessage;

true
