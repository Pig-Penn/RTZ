// Runs on every machine; only the headless client acts on it. (initServer.sqf and
// initPlayerLocal.sqf cover the server and the player client.)
if (hasInterface || {isServer}) exitWith {};
call compileScript ["rtz_test_lib.sqf"];
call compileScript ["rtz_load_lib.sqf"];
[] execVM "rtz_load_hc.sqf";
