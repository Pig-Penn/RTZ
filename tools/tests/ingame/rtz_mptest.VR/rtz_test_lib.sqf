// Shared helpers for the RTZ in-engine test, compiled first by initServer.sqf and
// initPlayerLocal.sqf (init.sqf would run too late: Arma runs it after both). Every result line starts with "RTZTEST"
// so tools/tests/run-ingame.ps1 can pull it out of each machine's RPT.
//
//   "msg" call RTZT_log;
//   [condition, "name", "detail"] call RTZT_check;   // logs PASS/FAIL
//   "role" call RTZT_done;                            // the harness waits for this

if (!isNil "RTZT_log") exitWith {};

RTZT_log = compileFinal 'diag_log text format ["RTZTEST %1", _this];';

RTZT_check = compileFinal '
    params ["_ok", "_name", ["_detail", ""]];
    diag_log text format ["RTZTEST %1 %2 %3", ["FAIL", "PASS"] select _ok, _name, _detail];
    _ok
';

RTZT_done = compileFinal 'diag_log text format ["RTZTEST DONE %1", _this];';

// Spawns a group of AI local to the calling machine. Damage is off so a firefight
// cannot end the test early; the AI still sees, targets and shoots.
RTZT_spawnGroup = compileFinal '
    params ["_side", "_classes", "_pos"];
    private _group = createGroup [_side, true];
    {
        private _unit = _group createUnit [_x, _pos, [], 5, "NONE"];
        _unit allowDamage false;
    } forEach _classes;
    _group setBehaviour "AWARE";
    _group setCombatMode "RED";
    _group
';

// Waits for a condition with a timeout (scheduled code only). Returns whether it held.
RTZT_waitFor = compileFinal '
    params ["_cond", "_timeout"];
    private _end = diag_tickTime + _timeout;
    waitUntil { sleep 0.5; (call _cond) || {diag_tickTime > _end} };
    call _cond
';
