#include "script_component.hpp"
/*
 * Author: Maxim
 * Hands an officer's editing area and placement cooldown to the unit that replaced
 * him. Releasing an officer from remote control rebuilds him as a new unit with a new
 * netId (rtz_control's rcRebuild), and every record here is keyed by netId, so
 * without this FUNC(monitorAreas) took him for deleted and removed his area.
 *
 * Receiver of QEGVAR(control,rcReplaced), on every machine: the server re-points its
 * registry, and the curator who planted the area re-points his own tracking map. The
 * area itself does not move, and its id is unchanged.
 *
 * Arguments:
 * 0: netId of the unit that was replaced <STRING>
 * 1: netId of his replacement <STRING>
 *
 * Return Value:
 * None
 *
 * Example:
 * [_oldId, _newId] call rtz_officer_fnc_moveArea
 *
 * Public: No
 */

params [["_oldId", "", [""]], ["_newId", "", [""]]];

if (_oldId isEqualTo "" || {_newId isEqualTo ""}) exitWith {};

if (isServer) then {
    {
        {
            // _y: [officerNetId, plantedCenter, radius], edited in place
            if ((_y select 0) isEqualTo _oldId) then {_y set [0, _newId]};
        } forEach _y;
    } forEach GVAR(areasByCurator);

    private _zone = RTZ_officerZoneMap deleteAt _oldId;
    if (!isNil "_zone") then {RTZ_officerZoneMap set [_newId, _zone]};
};

{
    private _entry = _x deleteAt _oldId;
    if (!isNil "_entry") then {_x set [_newId, _entry]};
} forEach [GVAR(areas), GVAR(cooldowns)];
