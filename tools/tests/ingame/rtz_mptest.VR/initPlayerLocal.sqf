// Client side of the RTZ in-engine test.
//
// WEST client ("A"): spawns a moving infantry group and a crewed MRAP, all LOCAL to
// this client — exactly the locality of curator-spawned AI — then subscribes to the
// stream engine for them plus the server's control unit, and checks what comes back:
//   unit.remoteLive    — own units' packets carry live AI fields (gathered here, via
//                        rtz_core_fnc_streamOwner), not the non-local defaults
//   unit.serverLive    — the server-local control unit still gathers on the server
//   veh.present        — the MRAP's vehicle packet arrives
//   dest.present       — destination overlay entries for the moving group
//   tgt.present        — target overlay entries once the group engages
//   tgt.clock          — a target's last-seen time is on CBA_missionTime
//   spot.detected      — spotting reports enemies seen only by this client's AI
//   blink.received     — fire-blink events for spotted enemies that shoot (soft:
//                        logged as INFO, since it depends on who fires when)
//   cover.*            — Take Cover against the server's cover course: slots found,
//                        the sprint, arrival and hold, release on a new waypoint
//
// EAST client ("B"): spawns the East enemy group locally and checks spotting from its
// side. Only used with a second player on another Steam account; the harness's
// 2-client mode uses a headless client for the enemy instead (rtz_test_hc.sqf), and
// A then also watches a unit the headless client owns (unit.thirdMachineLive).
//
// The selection is fed straight to the stream engine (rtz_core_watch) instead of
// through the Zeus display, so no UI is needed; everything downstream of the
// selection poll is the real code path.

call compileScript ["rtz_test_lib.sqf"];

[] spawn {
    waitUntil { !isNull player };
    player allowDamage false;
    private _role = ["B", "A"] select (side group player == west);
    format ["client %1 (%2) joined", _role, side group player] call RTZT_log;

    private _ready = [{ !isNil "RTZT_go" && {!isNull getAssignedCuratorLogic player} }, 300] call RTZT_waitFor;
    if (!([_ready, format ["%1.ready", _role], "curator assigned and released"] call RTZT_check)) exitWith {
        _role call RTZT_done;
    };

    // Count what the spotting engine sends this curator.
    RTZT_spots  = 0;
    RTZT_blinks = 0;
    ["rtz_spotting_spotDetected", { RTZT_spots = RTZT_spots + 1 }] call CBA_fnc_addEventHandler;
    ["rtz_spotting_blink",        { RTZT_blinks = RTZT_blinks + 1 }] call CBA_fnc_addEventHandler;

    if (_role == "B") exitWith {
        [east, ["O_Soldier_F", "O_Soldier_F", "O_Soldier_AR_F", "O_Soldier_LAT_F"], [2000, 2300, 0]] call RTZT_spawnGroup;
        "B spawned East enemies (local to this client)" call RTZT_log;
        sleep 40;
        [RTZT_spots > 0, "B.spot.detected", format ["spotDetected events=%1", RTZT_spots]] call RTZT_check;
        format ["INFO B.blink events=%1", RTZT_blinks] call RTZT_log;
        "B" call RTZT_done;
    };

    // ── Client A ─────────────────────────────────────────────────────────────
    private _group = [west, ["B_Soldier_TL_F", "B_Soldier_F", "B_Soldier_AR_F", "B_Soldier_LAT_F"], [2000, 2000, 0]] call RTZT_spawnGroup;
    private _wp = _group addWaypoint [[2000, 4000, 0], 0];
    _wp setWaypointType "MOVE";

    private _mrap = createVehicle ["B_MRAP_01_hmg_F", [1960, 1980, 0], [], 0, "NONE"];
    createVehicleCrew _mrap;
    _mrap allowDamage false;
    { _x allowDamage false } forEach crew _mrap;

    private _server = objectFromNetId RTZT_serverUnit;
    private _own    = units _group;

    // 2-client mode: a West unit owned by the headless client, a third machine.
    private _clients = ["RTZT_Clients", 2] call BIS_fnc_getParamValue;
    private _hcId = "";
    if (_clients == 2) then {
        [{ !isNil "RTZT_hcUnit" }, 60] call RTZT_waitFor;
        _hcId = missionNamespace getVariable ["RTZT_hcUnit", ""];
        [_hcId != "", "A.hcUnitKnown", _hcId] call RTZT_check;
    };
    private _hcUnit = objectFromNetId _hcId;
    sleep 3;

    [{ local (_own select 0) && {local effectiveCommander _mrap} }, 10] call RTZT_waitFor;
    [local (_own select 0) && {local effectiveCommander _mrap}, "A.locality", "own AI is local to this client"] call RTZT_check;
    [!isNull _server && {!local _server}, "A.serverUnitRemote", "control unit is server-local"] call RTZT_check;

    // Latest snapshot per stream, as the stream engine delivers them.
    RTZT_updates = createHashMap;
    // Most entries ever seen per stream: overlays like destination depend on what the
    // AI happens to be doing at the moment, so "seen during the run" is the fair test.
    RTZT_maxSeen = createHashMap;
    ["rtz_core_update", {
        params ["_stream", "_entries", "_refTime"];
        RTZT_maxSeen set [_stream, (RTZT_maxSeen getOrDefault [_stream, 0]) max count _entries];
        RTZT_updates set [_stream, [_entries, _refTime]];
    }] call CBA_fnc_addEventHandler;

    private _unitIds = (_own apply { netId _x }) + [RTZT_serverUnit];
    private _hulls   = _own + [_mrap, _server];
    if (!isNull _hcUnit) then { _unitIds pushBack _hcId; _hulls pushBack _hcUnit };
    ["rtz_core_watch", [
        player, _unitIds, [netId _mrap], _hulls, ["dest", "tgt", "aim"], true
    ]] call CBA_fnc_serverEvent;
    "A subscribed to unit/veh/dest/tgt/aim streams" call RTZT_log;

    sleep 30;

    // ── Unit stream: packet index 22 = isLocal (where it was gathered), 9 = morale ──
    (RTZT_updates getOrDefault ["unit", [[], 0]]) params ["_units"];
    format ["INFO A.unit sent=%1 got=%2", _unitIds,
        _units apply { [_x select 0, _x select 9, _x select 22] }] call RTZT_log;
    private _byId = createHashMap;
    { _byId set [_x select 0, _x] } forEach _units;

    private _ownIds  = _own apply { netId _x };
    private _ownLive = _ownIds select {
        private _p = _byId getOrDefault [_x, []];
        _p isNotEqualTo [] && {_p select 22}
    };
    // isLocal (22) is read by the gatherer as `local _unit`, so true for a unit this
    // client owns proves it was gathered HERE, not on the server.
    [count _ownLive == count _ownIds, "A.unit.remoteLive",
        format ["%1 of %2 own units gathered locally", count _ownLive, count _ownIds]] call RTZT_check;

    private _sp = _byId getOrDefault [RTZT_serverUnit, []];
    [_sp isNotEqualTo [] && {_sp select 22}, "A.unit.serverLive", str (_sp select [0, 1])] call RTZT_check;

    if (_hcId != "") then {
        // Gathered on the headless client: present, and isLocal true where gathered.
        private _hp = _byId getOrDefault [_hcId, []];
        [_hp isNotEqualTo [] && {_hp select 22}, "A.unit.thirdMachineLive", str (_hp select [0, 1])] call RTZT_check;
    };

    {
        private _n = RTZT_maxSeen getOrDefault [_x, 0];
        [_n > 0, format ["A.%1.present", _x], format ["most entries seen=%1", _n]] call RTZT_check;
    } forEach ["veh", "dest", "tgt", "aim"];

    (RTZT_updates getOrDefault ["tgt", [[], 0]]) params ["_tgts", "_tgtRef"];
    if (_tgts isNotEqualTo []) then {
        // [unit, target, estPos, lastSeen, posError, side]: lastSeen must be on the
        // snapshot's own clock — at or before the reference time, and recent.
        private _lastSeen = (_tgts select 0) select 3;
        private _age = _tgtRef - _lastSeen;
        [_age >= -1 && {_age < 120}, "A.tgt.clock", format ["age=%1 ref=%2", _age, _tgtRef]] call RTZT_check;
    };

    // ── Aim stream (Draw Aim): [unit, hull, isMan, weapon, muzzlePoint] ──
    // The MRAP's entry names its turret weapon and a muzzle point the model has; the
    // direction is read here, on the client, for a local AND a server-owned man -
    // the renderer relies on weaponDirection answering off the owning machine.
    (RTZT_updates getOrDefault ["aim", [[], 0]]) params ["_aims"];
    private _mrapAim = _aims select { (_x select 1) isEqualTo _mrap };
    [_mrapAim isNotEqualTo [] && {((_mrapAim select 0) select 3) != ""}, "A.aim.vehicleWeapon",
        str (_mrapAim apply { _x select [2, 3] })] call RTZT_check;
    if (_mrapAim isNotEqualTo []) then {
        private _point = (_mrapAim select 0) select 4;
        private _local = if (_point isEqualTo "") then { [0, 0, 0] } else { _mrap selectionPosition [_point, "Memory"] };
        [_local isNotEqualTo [0, 0, 0], "A.aim.muzzlePoint", format ["point=%1 local=%2", _point, _local]] call RTZT_check;
        private _dir = _mrap weaponDirection ((_mrapAim select 0) select 3);
        [_dir isNotEqualTo [0, 0, 0], "A.aim.vehicleDir", str _dir] call RTZT_check;
    };
    private _ownMan = _own select 0;
    [(_ownMan weaponDirection currentWeapon _ownMan) isNotEqualTo [0, 0, 0], "A.aim.localDir",
        str (_ownMan weaponDirection currentWeapon _ownMan)] call RTZT_check;
    if (!isNull _server) then {
        [(_server weaponDirection currentWeapon _server) isNotEqualTo [0, 0, 0], "A.aim.remoteDir",
            format ["%1 weapon=%2", _server weaponDirection currentWeapon _server, currentWeapon _server]] call RTZT_check;
    };

    [RTZT_spots > 0, "A.spot.detected", format ["spotDetected events=%1", RTZT_spots]] call RTZT_check;
    format ["INFO A.blink events=%1", RTZT_blinks] call RTZT_log;

    // Dialog closed: the same selection at the other detail level. Remote entries must
    // not blank while the owner catches up at the new level.
    RTZT_minUnits = 1e9;
    ["rtz_core_update", {
        params ["_stream", "_entries"];
        if (_stream == "unit") then { RTZT_minUnits = RTZT_minUnits min count _entries };
    }] call CBA_fnc_addEventHandler;
    ["rtz_core_watch", [
        player, _unitIds, [netId _mrap], _hulls, ["dest", "tgt", "aim"], false
    ]] call CBA_fnc_serverEvent;
    sleep 4;
    [RTZT_minUnits >= count _unitIds && {RTZT_minUnits < 1e9}, "A.unit.noBlankOnDetailFlip",
        format ["fewest unit entries after flip=%1 of %2", RTZT_minUnits, count _unitIds]] call RTZT_check;

    // Unsubscribe, so the server's release path runs too.
    ["rtz_core_watch", [player, [], [], [], [], false]] call CBA_fnc_serverEvent;

    // ── Take Cover (rtz_cover) against the server's cover course at (1900, 2100) ──
    // Everything below the Zeus UI: the slot search, the order, the rush, the hold
    // and the release are the real functions; only the cursor is a fixed point.
    //   cover.slots       — slots found behind the sandbag line, facing it
    //   cover.stanceHesco — INFO: the stance offered behind the chest-high HESCO
    //   cover.rushStarted — soldiers sprint as puppets (MOVE off) right after the order
    //   cover.held        — all arrive, get MOVE back, sit on their slot in its stance
    //   cover.released    — a new waypoint lets them go back to AUTO stance
    private _coverGroup = [west, ["B_Soldier_F", "B_Soldier_F", "B_Soldier_F"], [1894, 2086, 0]] call RTZT_spawnGroup;
    private _coverUnits = units _coverGroup;
    sleep 2;

    private _sandbags = AGLToASL [1894, 2098.5, 0];
    private _slots = [_sandbags, count _coverUnits, 1.5, _coverUnits] call rtz_cover_fnc_findSlots;
    private _facings = _slots apply { round (_x select 2) };
    [count _slots == count _coverUnits && {_facings findIf { _x != 0 } == -1}, "cover.slots",
        format ["%1 slots, facings=%2, stances=%3", count _slots, _facings, _slots apply { _x select 3 }]] call RTZT_check;

    private _hesco = [AGLToASL [1907, 2098.5, 0], 1, 1.5] call rtz_cover_fnc_findSlots;
    format ["INFO cover.stanceHesco %1", _hesco apply { _x select 3 }] call RTZT_log;

    if (_slots isEqualTo []) exitWith { "A" call RTZT_done };

    [_coverUnits, _slots] call rtz_cover_fnc_orderCover;
    sleep 0.5;
    private _puppets = _coverUnits select { !(_x checkAIFeature "MOVE") };
    [count _puppets == count _coverUnits, "cover.rushStarted",
        format ["%1 of %2 sprinting, rushing=%3", count _puppets, count _coverUnits, count rtz_cover_rushing]] call RTZT_check;

    private _heldCount = {
        private _record = rtz_cover_holds select { (_x select 0) isEqualTo _coverGroup };
        [0, count ((_record select 0) select 2)] select (_record isNotEqualTo [])
    };
    [{ (call _heldCount) == count _coverUnits }, 30] call RTZT_waitFor;
    private _pairs = [_coverUnits, _slots] call rtz_cover_fnc_assignSlots;
    private _onSlot = _pairs select {
        _x params ["_unit", "_slot"];
        (_unit checkAIFeature "MOVE")
        && {(_unit distance2D (_slot select 0)) < 0.5}
        && {unitPos _unit == (_slot select 3)}
    };
    private _tagged = _coverUnits select {(_x getVariable ["rtz_cover_slot", []]) isNotEqualTo []};
    [count _tagged == count _coverUnits, "cover.iconSet",
        format ["%1 of %2 held men carry rtz_cover_slot", count _tagged, count _coverUnits]] call RTZT_check;
    [(call _heldCount) == count _coverUnits && {count _onSlot == count _pairs}, "cover.held",
        format ["held=%1 onSlotWithStance=%2 of %3 rushingLeft=%4", call _heldCount, count _onSlot, count _pairs, count rtz_cover_rushing]] call RTZT_check;

    // Held men are looked through by the probe, so re-ordering the squad along its own
    // wall still finds every slot; a squad that is NOT them must not be handed theirs.
    private _again = [_sandbags, count _coverUnits, 1.5, _coverUnits] call rtz_cover_fnc_findSlots;
    [count _again == count _coverUnits, "cover.reorder",
        format ["%1 slots for %2 men already in cover", count _again, count _coverUnits]] call RTZT_check;
    private _others = _coverUnits select [1, count _coverUnits - 1];
    private _spare = [_sandbags, count _coverUnits, 1.5, [_coverUnits select 0]] call rtz_cover_fnc_findSlots;
    private _stacked = _spare select {
        private _at = _x select 0;
        _others findIf {(_x distance2D _at) < 1} != -1
    };
    [_stacked isEqualTo [], "cover.occupied",
        format ["%1 of %2 slots on a held man", count _stacked, count _spare]] call RTZT_check;

    _coverGroup addWaypoint [[1894, 2050, 0], 0];
    [{ (call _heldCount) == 0 }, 5] call RTZT_waitFor;
    [(call _heldCount) == 0 && {_coverUnits findIf { unitPos _x != "AUTO" } == -1}, "cover.released",
        format ["held=%1 stances=%2", call _heldCount, _coverUnits apply { unitPos _x }]] call RTZT_check;
    private _stale = _coverUnits select {!isNil {_x getVariable "rtz_cover_slot"}};
    [_stale isEqualTo [], "cover.iconCleared",
        format ["%1 released men still carry rtz_cover_slot", count _stale]] call RTZT_check;

    { deleteVehicle _x } forEach _coverUnits;

    "A" call RTZT_done;
};
