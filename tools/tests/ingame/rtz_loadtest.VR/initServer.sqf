// Server side of the load test: curator, synchronised spawn, supply lines, telemetry.
call compileScript ["rtz_test_lib.sqf"];
call compileScript ["rtz_load_lib.sqf"];

[] spawn {
    private _clients = ["RTZT_Clients", 2] call BIS_fnc_getParamValue;
    private _minutes = ["RTZT_Minutes", 12] call BIS_fnc_getParamValue;
    format ["load server start: %1 client(s), %2 min", _clients, _minutes] call RTZT_log;

    private _players = { allPlayers - entities "HeadlessClient_F" };
    private _hcs     = { (entities "HeadlessClient_F") select { isPlayer _x } };
    private _needHc  = [0, 1] select (_clients == 2);
    private _joined = [{ count (call _players) >= 1 && {count (call _hcs) >= _needHc} }, 300] call RTZT_waitFor;
    if (!([_joined, "server.clientsJoined", format ["players=%1 headless=%2", count (call _players), count (call _hcs)]] call RTZT_check)) exitWith {
        "server" call RTZT_done;
    };

    {
        private _curator = (createGroup sideLogic) createUnit ["ModuleCurator_F", [0, 0, 0], [], 0, "NONE"];
        _x assignCurator _curator;
    } forEach (call _players);

    sleep 3;
    RTZT_go = true;
    publicVariable "RTZT_go";

    private _selS = [[["S"], ["S", "H"]] select (_needHc == 0)] call RTZL_spawn;
    "server spawned its share" call RTZT_log;

    private _all = [{ !isNil "RTZL_selC" && {_needHc == 0 || {!isNil "RTZL_selH"}} }, 300] call RTZT_waitFor;
    if (!([_all, "server.allSpawned", format ["units=%1", count allUnits]] call RTZT_check)) exitWith {
        "server" call RTZT_done;
    };

    // The curator's selection: three 8-man groups and four vehicles, one share per machine.
    private _shares = [_selS, RTZL_selC];
    if (_needHc == 1) then { _shares pushBack RTZL_selH };
    private _men  = [];
    private _vehs = [];
    {
        _men  append (_x select 0);
        _vehs append (_x select 1);
    } forEach _shares;
    RTZL_selection = [_men, _vehs];
    publicVariable "RTZL_selection";

    // Supply lines: give the server's ammo truck a servicing record, the same shape
    // rtz_supply_fnc_serviceVehicles writes, with a duration longer than the run.
    private _objs  = _vehs apply { objectFromNetId _x };
    private _truck = _objs param [_objs findIf { typeOf _x == "B_Truck_01_ammo_F" }, objNull];
    private _served = (_objs - [_truck]) select [0, 3];
    _truck setVariable ["rtz_supply_servicing", [_served, CBA_missionTime, 7200]];
    [!isNull _truck, "server.supplyRecord", format ["targets=%1", count _served]] call RTZT_check;

    RTZL_start = true;
    publicVariable "RTZL_start";
    format ["INFO units=%1 groups=%2 vehicles=%3 serverLocal=%4 selection=%5+%6",
        count allUnits, count allGroups, count vehicles, { local _x } count allUnits,
        count _men, count _vehs] call RTZT_log;

    [_minutes * 60] call RTZL_run;
    "server" call RTZT_done;
};
