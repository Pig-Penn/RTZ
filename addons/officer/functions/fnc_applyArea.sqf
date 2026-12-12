#include "script_component.hpp"
/*
 * Author: Maxim
 * SERVER handler for QGVAR(applyArea) (registered in XEH_postInit). The BIS
 * curator logic is local to the server and add/removeCuratorEditingArea
 * require the curator to be local, so every engine call runs here — clients
 * dispatch via CBA_fnc_serverEvent (FUNC(setArea), FUNC(monitorAreas)).
 *
 * Alongside the engine calls it maintains GVAR(areasByCurator) — curatorNetId
 * -> HashMap(areaId -> [officerNetId, plantedCenter, radius]) — a registry of every RTZ-added area per
 * module. The registry is what makes "clear" possible: the engine has no
 * getter for a module's editing areas, and the per-CLIENT tracking map is
 * lost on disconnect, so without it a rejoined (or newly assigned) curator
 * would inherit orphaned areas that confine them with no way to remove them.
 * Area IDs are only unique per client, so the registry is always scoped by
 * curator — never keyed by areaId alone.
 *
 * It also keeps RTZ_officerZoneMap (officerNetId -> [plantedCenter, radius])
 * in sync — the cross-addon contract rtz_spotting reads to draw an enemy
 * officer's zone ring, at the planted position, once that officer is
 * individually spotted. Where two curators each planted an area on one
 * officer, the map follows the latest add, and a removal falls back to the
 * other curator's area rather than dropping the officer's entry.
 *
 * Modes:
 *   "add"    args [areaId, pos, radius, officerNetId] — create an area and
 *            register it. Areas never move once planted (see
 *            FUNC(monitorAreas)), so an id is only ever added once; the
 *            leading removeCuratorEditingArea and the "" officerNetId
 *            fallback below are defensive against a repeated add, not a
 *            move/follow path.
 *   "remove" args [areaId] — remove one area, unregister it, and drop its
 *            officer's published radius
 *   "clear"  args [] — remove EVERY registered area on the module. Fired by a
 *            client when its assigned curator changes: for the module it lost
 *            (normal cleanup) and the module it gained (orphan wipe after
 *            rejoin / reassignment).
 *
 * Arguments:
 * 0: Mode — "add", "remove" or "clear" <STRING>
 * 1: Curator logic module <OBJECT>
 * 2: Mode arguments (see above) <ARRAY>
 *
 * Return Value:
 * None
 *
 * Example:
 * ["add", _curator, [1000, [0, 0, 0], 150, "2:5"]] call rtz_officer_fnc_applyArea
 *
 * Public: No
 */

params ["_mode", "_curator", ["_args", []]];

if (isNull _curator) exitWith {};

private _curatorId = netId _curator;

// RTZ_officerZoneMap is keyed by the officer alone, but two curators can both edit
// one officer (an admin Zeus, or grantCurators' every-curator fallback) and both
// plant an area on him. So the registry keeps each area's own centre and radius,
// and an officer whose entry is dropped is re-pointed at any other curator's area
// on him still standing, rather than losing his zone ring (and his bar on an
// aura) while that area lasts. Cold path: a handful of curators and areas.
private _refreshZone = {
    params ["_officerId"];
    private _found = [];
    {
        {
            if ((_y select 0) isEqualTo _officerId) then {
                _found = [_y select 1, _y select 2];
                break;
            };
        } forEach _y;
        if (_found isNotEqualTo []) then { break };
    } forEach GVAR(areasByCurator);
    if (_found isEqualTo []) then {
        RTZ_officerZoneMap deleteAt _officerId;
    } else {
        RTZ_officerZoneMap set [_officerId, _found];
    };
};

switch (_mode) do {
    case "add": {
        _args params ["_areaId", "_pos", "_radius", ["_officerId", ""]];

        // Only the add path may create the per-curator registry — the read
        // paths below must not, or every "remove"/"clear" against a curator
        // that has no RTZ areas would leave an empty map behind for good
        // getOrDefaultCall, not getOrDefault: SQF evaluates a getOrDefault default
        // EAGERLY, so the plain form allocated a hashmap on every hit and threw it
        // away. Cold path — a curator planting an area — so the cost is nothing;
        // it is spelled the same as the hot-path fixes in EFUNC(core,streamServer)
        // and FUNC(spotCheck) so the pattern reads one way everywhere.
        private _areas = GVAR(areasByCurator) getOrDefaultCall [_curatorId, {createHashMap}, true];

        _curator removeCuratorEditingArea _areaId;
        _curator addCuratorEditingArea [_areaId, _pos, _radius];

        // Defensive: a re-add carrying no officerNetId keeps the registered owner
        if (_officerId isEqualTo "") then {
            _officerId = (_areas getOrDefault [_areaId, [""]]) select 0;
        };
        _areas set [_areaId, [_officerId, _pos, _radius]];

        if (_officerId isNotEqualTo "") then {
            RTZ_officerZoneMap set [_officerId, [_pos, _radius]];
        };
    };
    case "remove": {
        _args params ["_areaId"];

        _curator removeCuratorEditingArea _areaId;

        // Deliberately WITHOUT the insert flag — a remove against a curator that
        // has no RTZ areas must not create a registry for it. getOrDefaultCall for
        // the same reason as the add path above.
        private _areas = GVAR(areasByCurator) getOrDefaultCall [_curatorId, {createHashMap}];

        private _entry = _areas deleteAt _areaId;
        if (!isNil "_entry" && {(_entry select 0) isNotEqualTo ""}) then {
            [_entry select 0] call _refreshZone;
        };

        // Last area gone — drop the curator's registry rather than keep an
        // empty map keyed by a module that may never be used again
        if (count _areas == 0) then {
            GVAR(areasByCurator) deleteAt _curatorId;
        };
    };
    case "clear": {
        // deleteAt returns the registry and unregisters the curator in one step;
        // nil means this module never had an RTZ area, so there is nothing to do
        private _areas = GVAR(areasByCurator) deleteAt _curatorId;

        if (!isNil "_areas") then {
            {
                _curator removeCuratorEditingArea _x;
                if ((_y select 0) isNotEqualTo "") then {
                    [_y select 0] call _refreshZone;
                };
            } forEach _areas;
        };
    };
};
