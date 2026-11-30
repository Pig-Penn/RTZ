// Runs on every machine; only the headless client acts on it. (initServer.sqf and
// initPlayerLocal.sqf cover the server and the player client.)
if (hasInterface || {isServer}) exitWith {};
call compileScript ["rtz_test_lib.sqf"];
[] execVM "rtz_test_hc.sqf";
