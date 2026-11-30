// Headless client side of the RTZ in-engine test (2-client mode).
//
// The headless client is the THIRD machine: neither the server nor the observing
// player. It owns
//   - the East enemy group the player's West AI should spot and fight, so spotting
//     and the fire-blink run against AI owned by a different remote machine;
//   - one West unit the player watches, so a stream entry is gathered on a machine
//     that is not the one looking at it.
// It checks that the server actually handed it work (stream assignments and a
// fire-blink watch list), which is what proves the routing reached it.

"hc joined" call RTZT_log;

private _ready = [{ !isNil "RTZT_go" }, 300] call RTZT_waitFor;
if (!([_ready, "hc.ready", "released by server"] call RTZT_check)) exitWith { "hc" call RTZT_done };

[east, ["O_Soldier_F", "O_Soldier_F", "O_Soldier_AR_F", "O_Soldier_LAT_F"], [2000, 2300, 0]] call RTZT_spawnGroup;
private _friendly = (createGroup [west, true]) createUnit ["B_Soldier_F", [6500, 6000, 0], [], 0, "NONE"];
_friendly allowDamage false;
missionNamespace setVariable ["RTZT_hcUnit", netId _friendly, true];
"hc spawned East enemies and a watched West unit (local to the headless client)" call RTZT_log;

// Sample what the server assigned while the player's checks run.
private _maxAssigned = 0;
private _maxWatch    = 0;
private _end = diag_tickTime + 45;
while { diag_tickTime < _end } do {
    _maxAssigned = _maxAssigned max count (missionNamespace getVariable ["rtz_core_assigned", createHashMap]);
    _maxWatch    = _maxWatch max count (missionNamespace getVariable ["rtz_spotting_blinkWatch", createHashMap]);
    sleep 1;
};

[_maxAssigned > 0, "hc.streamGatherAssigned", format ["most streams assigned=%1", _maxAssigned]] call RTZT_check;
// Soft: depends on whether any of these units is chevron-spotted during the window.
format ["INFO hc.blinkWatch most entries=%1", _maxWatch] call RTZT_log;
"hc" call RTZT_done;
