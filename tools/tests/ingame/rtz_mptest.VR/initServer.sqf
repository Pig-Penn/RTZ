// Server orchestrator for the RTZ in-engine test.
//
// 1. Waits for the expected number of clients (RTZT_Clients param).
// 2. Makes every player a curator (the stream engine drops watchers without one,
//    and spotting only reports to manned curators).
// 3. Spawns a SERVER-local West control unit far from the fight, so the clients can
//    check the server-side gather path still works, and — in 1-client mode — the
//    East enemy group the West client's AI should spot.
// 4. Releases the clients (RTZT_go), then checks its own remote-gather state.

call compileScript ["rtz_test_lib.sqf"];

[] spawn {
    private _clients = ["RTZT_Clients", 2] call BIS_fnc_getParamValue;
    format ["server start, waiting for %1 client(s)", _clients] call RTZT_log;

    // Mode 2 is one player plus one headless client (see description.ext).
    private _players = { allPlayers - entities "HeadlessClient_F" };
    private _hcs     = { (entities "HeadlessClient_F") select { isPlayer _x } };
    private _needHc  = [0, 1] select (_clients == 2);
    private _joined = [{ count (call _players) >= 1 && {count (call _hcs) >= _needHc} }, 300] call RTZT_waitFor;
    if (!([_joined, "server.clientsJoined", format ["players=%1 headless=%2 (need 1 and %3)", count (call _players), count (call _hcs), _needHc]] call RTZT_check)) exitWith {
        "server" call RTZT_done;
    };

    {
        private _curator = (createGroup sideLogic) createUnit ["ModuleCurator_F", [0, 0, 0], [], 0, "NONE"];
        _x assignCurator _curator;
    } forEach (call _players);

    // Cover course for rtz_cover's visual checks (docs/Testing.md, "Take Cover").
    // VR has no walls or rocks of its own. It sits ~100 m west of the x = 2000 line
    // the West group walks up towards the East group, so it never stands between
    // them and cannot disturb the spotting checks. Everything faces north: approach
    // from the south. Low sandbags (crouched slots), chest-high HESCO (standing), a
    // wall taller than a man (corners only), a wreck and a concrete barrier.
    private _course = [1900, 2100, 0];
    private _built = [];
    {
        _x params ["_cls", "_offset", "_dir"];
        if (!isClass (configFile >> "CfgVehicles" >> _cls)) then { continue };
        private _obj = createVehicle [_cls, [0, 0, 0], [], 0, "CAN_COLLIDE"];
        _obj setDir _dir;
        _obj setPosATL (_course vectorAdd _offset);
        _built pushBack _obj;
    } forEach [
        ["Land_BagFence_Long_F",     [-9,  0, 0],  0],
        ["Land_BagFence_Long_F",     [-6,  0, 0],  0],
        ["Land_BagFence_Long_F",     [-3,  0, 0],  0],
        ["Land_HBarrier_3_F",        [ 3,  0, 0],  0],
        ["Land_HBarrier_3_F",        [ 7,  0, 0],  0],
        ["Land_HBarrier_3_F",        [11,  0, 0],  0],
        ["Land_Mil_WallBig_4m_F",    [-6, 15, 0],  0],
        ["Land_Mil_WallBig_4m_F",    [-2, 15, 0],  0],
        ["Land_Wreck_Car2_F",        [ 8, 15, 0], 30],
        ["Land_CncBarrierMedium4_F", [14, 15, 0],  0]
    ];
    { _x addCuratorEditableObjects [_built, false] } forEach allCurators;
    [count _built == 10, "server.coverCourse", format ["built %1 of 10", count _built]] call RTZT_check;

    private _control = (createGroup [west, true]) createUnit ["B_Soldier_F", [6000, 6000, 0], [], 0, "NONE"];
    _control allowDamage false;
    RTZT_serverUnit = netId _control;
    publicVariable "RTZT_serverUnit";

    if (_clients == 1) then {
        [east, ["O_Soldier_F", "O_Soldier_F", "O_Soldier_AR_F", "O_Soldier_LAT_F"], [2000, 2300, 0]] call RTZT_spawnGroup;
        "server spawned East enemies (1-client mode)" call RTZT_log;
    };

    // Let the curator assignment settle before the clients start.
    sleep 3;
    RTZT_go = true;
    publicVariable "RTZT_go";
    "server released clients" call RTZT_log;

    // The clients' checks run for ~40 s. Sample the server's view in the middle.
    sleep 25;
    private _wants = missionNamespace getVariable ["rtz_core_ownerWants", createHashMap];
    [count _wants > 0, "server.remoteGatherAssigned", format ["streams=%1", keys _wants]] call RTZT_check;

    private _cache = missionNamespace getVariable ["rtz_core_remoteCache", createHashMap];
    private _cached = 0;
    { { _cached = _cached + count _x } forEach _y } forEach _cache;
    [_cached > 0, "server.remoteReportsReceived", format ["entries=%1", _cached]] call RTZT_check;

    private _know = missionNamespace getVariable ["rtz_spotting_remoteKnowledge", createHashMap];
    [count _know > 0, "server.remoteKnowledgeReceived", format ["machines=%1", count _know]] call RTZT_check;

    "server" call RTZT_done;
};
