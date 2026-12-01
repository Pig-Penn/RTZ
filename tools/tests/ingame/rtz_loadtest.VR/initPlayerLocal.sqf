// Player client of the load test: the curator. Spawns its own AI, opens Zeus (the
// world renderers only run while the curator display is up), parks the camera over the
// contact area, holds a 24-man + 4-vehicle selection and subscribes to what the
// always-on displays need (unit and vehicle streams, supply lines). Spot chevrons
// arrive by themselves once the server sees this curator's side spot something.

// Arma runs this file on the headless client too, which has its own script (init.sqf).
if (!hasInterface) exitWith {};

call compileScript ["rtz_test_lib.sqf"];
call compileScript ["rtz_load_lib.sqf"];
call compileScript ["rtz_load_bench.sqf"];

[] spawn {
    waitUntil { !isNull player };
    player allowDamage false;

    private _ready = [{ !isNil "RTZT_go" && {!isNull getAssignedCuratorLogic player} }, 300] call RTZT_waitFor;
    if (!([_ready, "client.ready", "curator assigned and released"] call RTZT_check)) exitWith { "client" call RTZT_done };

    RTZL_updates = createHashMap;
    RTZL_totals  = createHashMap;
    ["rtz_core_update", {
        params ["_stream", "_entries"];
        RTZL_updates set [_stream, (RTZL_updates getOrDefault [_stream, 0]) + 1];
        RTZL_totals set [_stream, (RTZL_totals getOrDefault [_stream, 0]) max count _entries];
    }] call CBA_fnc_addEventHandler;
    RTZL_spots = 0;
    ["rtz_spotting_spotDetected", { RTZL_spots = RTZL_spots + 1 }] call CBA_fnc_addEventHandler;

    RTZL_selC = [["C"]] call RTZL_spawn;
    publicVariableServer "RTZL_selC";
    "client spawned its share" call RTZT_log;

    private _started = [{ !isNil "RTZL_start" && {!isNil "RTZL_selection"} }, 300] call RTZT_waitFor;
    if (!([_started, "client.started", ""] call RTZT_check)) exitWith { "client" call RTZT_done };

    openCuratorInterface;
    private _open = [{ !isNull findDisplay 312 }, 30] call RTZT_waitFor;
    [_open, "client.zeusOpen", ""] call RTZT_check;
    sleep 2;
    openMap false;
    curatorCamera setPosATL [1980, 1890, 28];
    curatorCamera setVectorDirAndUp [vectorNormalized [0, 1, -0.2], vectorNormalized [0, 0.2, 1]];

    RTZL_selection params ["_menIds", "_vehIds"];
    RTZL_men   = _menIds apply { objectFromNetId _x };
    RTZL_vehs  = _vehIds apply { objectFromNetId _x };
    RTZL_hulls = RTZL_men + RTZL_vehs;

    // There is no script command that selects objects in Zeus, so the selection is
    // written where the selection poll writes it. A PFH registered after the poll's
    // runs after it in the same frame, so the renderers see it.
    [{
        (_this select 0) params ["_menIds", "_vehIds"];
        rtz_core_selUnits    = _menIds;
        rtz_core_selVehicles = _vehIds;
        rtz_core_selHulls    = RTZL_hulls;
    }, 0, [_menIds, _vehIds]] call CBA_fnc_addPerFrameHandler;

    ["rtz_core_watch", [player, _menIds, _vehIds, RTZL_hulls, ["sup"], false]] call CBA_fnc_serverEvent;
    format ["client subscribed: %1 men, %2 vehicles", count _menIds, count _vehIds] call RTZT_log;

    // Sanity checks, once the first snapshots and detection passes are in.
    [] spawn {
        sleep 45;
        {
            private _n = RTZL_totals getOrDefault [_x, 0];
            [_n > 0, format ["client.%1.received", _x], format ["most entries=%1", _n]] call RTZT_check;
        } forEach ["unit", "veh", "sup"];
        [RTZL_spots > 0, "client.spot.detected", format ["spotDetected events=%1", RTZL_spots]] call RTZT_check;
        [!isNull findDisplay 312, "client.zeusStillOpen", ""] call RTZT_check;
        private _renderers = (missionNamespace getVariable ["rtz_core_worldRenderers", []]) apply { _x select 0 };
        format ["INFO renderers=%1 camera=%2 onScreen=%3", _renderers, getPosATL curatorCamera,
            { worldToScreen (ASLToAGL getPosASL _x) isNotEqualTo [] } count RTZL_hulls] call RTZT_log;
        // Proof the displays draw (the harness cannot see the window): saved under the
        // client's profile folder, Screenshots\.
        screenshot "rtzload.png";
    };

    [(["RTZT_Minutes", 12] call BIS_fnc_getParamValue) * 60] call RTZL_run;

    // After the measured period: what the per-frame cost is made of.
    RTZ_perf = false;
    call RTZL_benchAll;
    "client" call RTZT_done;
};
