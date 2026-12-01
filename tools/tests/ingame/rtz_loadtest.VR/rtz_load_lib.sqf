// Shared load-test code: the scenario plan, the per-machine spawner and the 10 s
// telemetry. Every machine spawns its OWN share of the plan, so locality matches
// curator-spawned AI.

if (!isNil "RTZL_plan") exitWith {};

// Producers read the flag themselves; the report loop is already running everywhere.
RTZ_perf = true;

// Group plan: [owner, side, position, kind]. Owner "S" server, "C" player client,
// "H" headless client (folded into the server in 1-client mode). Kind:
//   "sel"     in contact, and part of the curator's 24-man selection
//   "contact" in contact
//   "patrol"  out of contact, walking a loop
//   "idle"    out of contact, standing
//   "off"     out of contact, simulation disabled
RTZL_plan = {
    private _plan = [];

    // Contact area: two lines 300 m apart.
    {
        _x params ["_owner", "_kind", "_xPos"];
        _plan pushBack [_owner, west, [_xPos, 2000, 0], _kind];
    } forEach [["C", "sel", 1940], ["S", "sel", 1975], ["H", "sel", 2010], ["C", "contact", 2060]];
    {
        _x params ["_owner", "_xPos"];
        _plan pushBack [_owner, east, [_xPos, 2300, 0], "contact"];
    } forEach [["H", 1900], ["S", 1960], ["H", 2020], ["S", 2080]];

    // Rear areas, each more than 2 km from any enemy.
    private _rear = {
        params ["_side", "_origin", "_owners"];
        {
            private _kind = ["idle", "patrol"] select (_forEachIndex % 2);
            if (_x == "S" && {_forEachIndex % 4 == 0}) then { _kind = "off" };
            private _pos = _origin vectorAdd [(_forEachIndex % 4) * 500, (floor (_forEachIndex / 4)) * 500, 0];
            _plan pushBack [_x, _side, _pos, _kind];
        } forEach _owners;
    };
    [west, [5500, 600, 0], ["C", "C", "C", "C", "H", "H", "H", "S", "S", "S", "S", "S", "S", "S", "S"]] call _rear;
    [east, [600, 5500, 0], ["H", "H", "H", "H", "H", "H", "H", "S", "S", "S", "S", "S", "S", "S", "S"]] call _rear;
    [resistance, [5500, 5500, 0], ["S", "S", "S", "S"]] call _rear;
    _plan
};

// Vehicles: [owner, class, position, selected].
RTZL_vehicles = [
    ["C", "B_MRAP_01_hmg_F",        [1940, 1965, 0], true],
    ["S", "B_MRAP_01_hmg_F",        [1975, 1965, 0], true],
    ["H", "B_MRAP_01_hmg_F",        [2010, 1965, 0], true],
    ["S", "B_Truck_01_ammo_F",      [1990, 1945, 0], true],
    ["S", "O_MRAP_02_hmg_F",        [1930, 2340, 0], false],
    ["H", "O_MRAP_02_hmg_F",        [2050, 2340, 0], false],
    ["C", "B_Truck_01_transport_F", [5600, 450, 0], false],
    ["C", "B_MRAP_01_F",            [5650, 450, 0], false],
    ["S", "B_Truck_01_transport_F", [5700, 450, 0], false],
    ["S", "B_MRAP_01_F",            [5750, 450, 0], false],
    ["H", "O_Truck_03_transport_F", [600, 5350, 0], false],
    ["H", "O_MRAP_02_F",            [650, 5350, 0], false],
    ["S", "O_Truck_03_transport_F", [700, 5350, 0], false],
    ["S", "O_MRAP_02_F",            [750, 5350, 0], false]
];

RTZL_classes = createHashMapFromArray [
    [west, ["B_Soldier_TL_F", "B_Soldier_F", "B_Soldier_AR_F", "B_Soldier_LAT_F", "B_medic_F", "B_Soldier_GL_F", "B_Soldier_F", "B_soldier_M_F"]],
    [east, ["O_Soldier_TL_F", "O_Soldier_F", "O_Soldier_AR_F", "O_Soldier_LAT_F", "O_medic_F", "O_Soldier_GL_F", "O_Soldier_F", "O_soldier_M_F"]],
    [resistance, ["I_Soldier_TL_F", "I_soldier_F", "I_Soldier_AR_F", "I_Soldier_LAT_F", "I_medic_F", "I_Soldier_GL_F", "I_soldier_F", "I_Soldier_M_F"]]
];

// Spawns one planned group on this machine.
RTZL_makeGroup = {
    params ["_side", "_pos", "_kind"];
    private _group = [_side, RTZL_classes get _side, _pos] call RTZT_spawnGroup;
    if (_kind in ["sel", "contact"]) then {
        // Hold the line, so the geometry (and the camera framing) stays put.
        { _x disableAI "PATH"; RTZL_contactUnits pushBack _x } forEach units _group;
    };
    if (_kind == "patrol") then {
        {
            private _wp = _group addWaypoint [_pos vectorAdd _x, 0];
            _wp setWaypointType (["MOVE", "CYCLE"] select (_forEachIndex == 3));
        } forEach [[0, 120, 0], [120, 120, 0], [120, 0, 0], [0, 0, 0]];
        _group setSpeedMode "LIMITED";
    };
    if (_kind == "off") then {
        // Server-local by construction (RTZL_plan).
        { _x enableSimulationGlobal false } forEach units _group;
    };
    _group
};

// Casualties and reinforcements: one group is deleted and replaced, so new netIds
// keep arriving and anything keyed by one has a chance to grow. Contact and rear
// groups take turns. The selected groups are never replaced.
RTZL_churnNext = {
    RTZL_churned = RTZL_churned + 1;
    private _list = [RTZL_churnRear, RTZL_churnContact] select (RTZL_churned % 2);
    if (_list isEqualTo []) then { _list = RTZL_churnRear };
    if (_list isEqualTo []) exitWith {};
    (_list deleteAt 0) params ["_group", "_side", "_pos", "_kind"];
    { deleteVehicle _x } forEach units _group;
    deleteGroup _group;
    RTZL_contactUnits = RTZL_contactUnits select { !isNull _x };
    _list pushBack [[_side, _pos, _kind] call RTZL_makeGroup, _side, _pos, _kind];
};

// Spawns this machine's share. _roles is the list of plan owners it stands in for.
// Returns [selected men netIds, selected vehicle netIds]. Scheduled only.
RTZL_spawn = {
    params ["_roles"];
    private _selMen  = [];
    private _selVehs = [];
    RTZL_contactUnits = [];   // topped up with ammo; invulnerable units run dry otherwise
    RTZL_churnContact = [];
    RTZL_churnRear    = [];
    RTZL_churned      = 0;

    {
        _x params ["_owner", "_side", "_pos", "_kind"];
        if !(_owner in _roles) then { continue };
        private _group = [_side, _pos, _kind] call RTZL_makeGroup;
        if (_kind == "sel") then { _selMen append ((units _group) apply { netId _x }) };
        if (_kind == "contact") then { RTZL_churnContact pushBack [_group, _side, _pos, _kind] };
        if (_kind in ["patrol", "idle"]) then { RTZL_churnRear pushBack [_group, _side, _pos, _kind] };
        sleep 0.3;
    } forEach (call RTZL_plan);

    {
        _x params ["_owner", "_class", "_pos", "_selected"];
        if !(_owner in _roles) then { continue };
        private _veh = createVehicle [_class, _pos, [], 0, "NONE"];
        private _crew = createVehicleCrew _veh;
        _veh allowDamage false;
        { _x allowDamage false } forEach crew _veh;
        _crew setCombatMode "RED";
        if ((_pos select 1) > 1500 && {(_pos select 1) < 2500}) then {
            { _x disableAI "PATH" } forEach crew _veh;
            RTZL_contactUnits pushBack _veh;
        };
        if (_selected) then { _selVehs pushBack netId _veh };
        sleep 0.3;
    } forEach RTZL_vehicles;

    [_selMen, _selVehs]
};

// Size of a mission-namespace map or array; -1 when this machine does not have it.
RTZL_size = {
    private _m = missionNamespace getVariable _this;
    if (isNil "_m") exitWith { -1 };
    count _m
};

// Entries across a stream → [plain, detailed] map pair (remoteCache, ownerSent).
RTZL_nestedSize = {
    private _m = missionNamespace getVariable _this;
    if (isNil "_m") exitWith { -1 };
    private _n = 0;
    { { _n = _n + count _x } forEach _y } forEach _m;
    _n
};

// Entries across a side → map store (chevronLatch, spotGroupLastSeen).
RTZL_innerSize = {
    private _m = missionNamespace getVariable _this;
    if (isNil "_m") exitWith { -1 };
    private _n = 0;
    { _n = _n + count _y } forEach _m;
    _n
};

// One "RTZSTAT t=.. k=v ..." line every 10 s until _duration has passed, plus the ammo
// top-up and churn every minute. Runs on every machine. Scheduled only.
RTZL_run = {
    params ["_duration"];
    private _start = CBA_missionTime;
    private _next  = _start;
    private _ticks = 0;
    while { CBA_missionTime - _start < _duration } do {
        private _kv = [
            ["t", (CBA_missionTime - _start) toFixed 0],
            ["fps", diag_fps toFixed 1],
            ["fpsMin", diag_fpsMin toFixed 1],
            ["units", count allUnits],
            ["local", { local _x } count allUnits],
            ["groups", count allGroups],
            ["vehicles", count vehicles],
            ["sqf", diag_activeScripts select 0],
            ["churned", missionNamespace getVariable ["RTZL_churned", 0]],
            ["pfh", "cba_common_perFrameHandlerArray" call RTZL_size],
            ["waits", "cba_common_waitAndExecArray" call RTZL_size]
        ];
        private _sizes = [];
        if (isServer) then {
            _sizes append [
                ["watchers", "rtz_core_watchers"],
                ["blinkThrottle", "rtz_spotting_blinkThrottle"],
                ["wedgeByUnit", "rtz_spotting_wedgeByUnit"],
                ["markerTexCache", "rtz_spotting_markerTexCache"],
                ["markerSuffixCache", "rtz_spotting_markerSuffixCache"],
                ["remoteKnowledge", "rtz_spotting_remoteKnowledge"]
            ];
            _kv pushBack ["remoteCache", "rtz_core_remoteCache" call RTZL_nestedSize];
            _kv pushBack ["chevronLatch", "rtz_spotting_chevronLatch" call RTZL_innerSize];
            _kv pushBack ["groupLastSeen", "rtz_spotting_spotGroupLastSeen" call RTZL_innerSize];
        } else {
            _kv pushBack ["ownerSent", "rtz_core_ownerSent" call RTZL_nestedSize];
            _sizes pushBack ["blinkWatch", "rtz_spotting_blinkWatch"];
        };
        if (hasInterface) then {
            _sizes append [
                ["spotGroups", "rtz_spotting_spotGroups"],
                ["spotChevrons", "rtz_spotting_spotChevrons"],
                ["chevronsVisible", "rtz_spotting_spotChevronsVisible"],
                ["unitData", "rtz_hud_unitData"]
            ];
            _kv pushBack ["zeusOpen", [0, 1] select (!isNull findDisplay 312)];
            {
                private _sys = (missionNamespace getVariable ["rtz_hud_tagSystems", createHashMap]) getOrDefault [_x select 1, []];
                _kv pushBack [_x select 0, if (_sys isEqualTo []) then { -1 } else { count (_sys select 1) }];
            } forEach [["unitTagCache", "rtz_hud_unitTags"], ["vehTagCache", "rtz_hud_vehicleTags"]];
            private _updates = missionNamespace getVariable ["RTZL_updates", createHashMap];
            { _kv pushBack ["upd_" + _x, _updates getOrDefault [_x, 0]] } forEach ["unit", "veh", "sup"];
            RTZL_updates = createHashMap;
        };
        { _kv pushBack [_x select 0, (_x select 1) call RTZL_size] } forEach _sizes;
        diag_log text format ["RTZSTAT %1", (_kv apply { format ["%1=%2", _x select 0, _x select 1] }) joinString " "];

        // Every minute: ammo top-up, and (from the second minute) one group replaced.
        if (_ticks % 6 == 0) then {
            { if (local _x) then { _x setVehicleAmmo 1 } } forEach RTZL_contactUnits;
            if (_ticks > 0) then { call RTZL_churnNext };
        };
        _ticks = _ticks + 1;
        _next = _next + 10;
        waitUntil { sleep 0.2; CBA_missionTime >= _next };
    };
};
