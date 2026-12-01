// Headless client side of the load test: owns part of the AI on both sides.
"hc joined" call RTZT_log;

private _ready = [{ !isNil "RTZT_go" }, 300] call RTZT_waitFor;
if (!([_ready, "hc.ready", "released by server"] call RTZT_check)) exitWith { "hc" call RTZT_done };

RTZL_selH = [["H"]] call RTZL_spawn;
publicVariableServer "RTZL_selH";
"hc spawned its share" call RTZT_log;

private _started = [{ !isNil "RTZL_start" }, 300] call RTZT_waitFor;
if (!([_started, "hc.started", ""] call RTZT_check)) exitWith { "hc" call RTZT_done };

[(["RTZT_Minutes", 12] call BIS_fnc_getParamValue) * 60] call RTZL_run;
"hc" call RTZT_done;
