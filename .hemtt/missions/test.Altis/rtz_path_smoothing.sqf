/*
 * Regressions for rtz_path_fnc_smoothTail: a traced path keeps its shape over open
 * ground, and gives back only what the cursor doubles back over. Run in the HEMTT
 * test mission's debug console:
 * rtz_path_fnc_smoothTail call compile preprocessFileLineNumbers "rtz_path_smoothing.sqf"
 *
 * Receives the production function as _this. Every point is 5 km up, so in the
 * engine every line of sight is clear. The one case that needs a wall only runs
 * under the SQF-VM runner, which defines RTZ_testWall.
 */
private _smooth = _this;
private _alt = 5000;

// Only the fields the function reads: spacing 0, clear height 4, LODs 5 and 6, steps 7
private _foot = [3, 400, 2, 0.9, 0.45, "GEOM", "VIEW", 2];
private _air = [25, 300, 1e11, 1, 0.25, "GEOM", "VIEW", 6];

private _record = {
    params ["_points", ["_spans", []]];
    [objNull, objNull, _points, [], 0, _points param [count _points - 1, [0, 0, _alt]], 0, "", "", [], objNull, _spans]
};

// Feeds samples through the append FUNC(appendPoint) does: refuse what is closer
// than the spacing, let the function trim, then add. _step replaces the spacing for
// climbs, which are sampled finer. Returns [points, points the trace accepted].
private _trace = {
    params ["_samples", "_profile", ["_step", -1]];
    if (_step < 0) then {_step = _profile select 0};
    private _path = [[_samples select 0]] call _record;
    private _accepted = 1;
    {
        if ((_path select 5) distance _x >= _step) then {
            [_path, _x, _profile] call _smooth;
            (_path select 2) pushBack _x;
            _path set [5, _x];
            _accepted = _accepted + 1;
        };
    } forEach _samples;
    [_path select 2, _accepted]
};

private _line = {
    params ["_from", "_to", "_stride"];
    private _n = round ((_from distance _to) / _stride);
    private _out = [];
    for "_i" from 0 to _n do {
        _out pushBack (_from vectorAdd ((_to vectorDiff _from) vectorMultiply (_i / _n)));
    };
    _out
};

private _arc = {
    params ["_radius", "_degrees"];
    private _out = [];
    for "_a" from 0 to _degrees do {
        _out pushBack [_radius * cos _a, _radius * sin _a, _alt];
    };
    _out
};

private _failed = [];
private _ran = 0;
private _expect = {
    params ["_name", "_actual", "_expected"];
    _ran = _ran + 1;
    if (_actual isNotEqualTo _expected) then {_failed pushBack [_name, _expected, _actual]};
};

// Shapes that must come through with every accepted point still in them
{
    _x params ["_name", "_samples", "_profile", ["_step", -1]];
    ([_samples, _profile, _step] call _trace) params ["_points", "_accepted"];
    [_name, [count _points, count _points > 2], [_accepted, true]] call _expect;
} forEach [
    ["half circle on foot", [100, 180] call _arc, _foot],
    ["half circle by air", [400, 180] call _arc, _air],
    ["straight run", [[0, 0, _alt], [60, 0, _alt], 3] call _line, _foot],
    ["right-angle corner",
        ([[0, 0, _alt], [30, 0, _alt], 3] call _line) + ([[30, 3, _alt], [30, 30, _alt], 3] call _line), _foot],
    ["wide hairpin by air",
        ([[0, 0, _alt], [300, 0, _alt], 25] call _line) + ([[300, 40, _alt], [0, 40, _alt], 25] call _line), _air],
    ["return leg at another altitude",
        ([[0, 0, _alt], [300, 0, _alt], 25] call _line) + ([[300, 0, _alt + 50], [0, 0, _alt + 50], 25] call _line), _air],
    ["vertical climb",
        ([[0, 0, _alt], [100, 0, _alt], 25] call _line) + ([[100, 0, _alt + 6], [100, 0, _alt + 60], 6] call _line), _air, 6]
];

// Dragged 30 m out and back to 12 m: the path ends at 12 m with nothing past it
private _out = [[0, 0, _alt], [30, 0, _alt], 3] call _line;
private _back = [[27, 0, _alt], [12, 0, _alt], 3] call _line;
[
    "dragging back takes the line up",
    ([_out + _back, _foot] call _trace) select 0,
    [[0, 0, _alt], [12, 0, _alt], 3] call _line
] call _expect;

// A hook off the end: the points under it go, the line before it stays
private _path = [[[0, 0, _alt], [3, 0, _alt], [6, 0, _alt], [9, 0, _alt]], [[1, 90], [3, 180]]] call _record;
private _cut = [_path, [6, 1, _alt], _foot] call _smooth;
["hook is cut", [_cut, _path select 2, _path select 5], [true, [[0, 0, _alt], [3, 0, _alt]], [3, 0, _alt]]] call _expect;
["facing span inside the hook goes with it", _path select 11, [[1, 90]]] call _expect;

private _short = [[[0, 0, _alt]]] call _record;
["a single point is left alone", [[_short, [1, 0, _alt], _foot] call _smooth, count (_short select 2)], [false, 1]] call _expect;

if (!isNil "RTZ_testWall") then {
    RTZ_testWall = true;
    private _walled = [[[0, 0, _alt], [3, 0, _alt], [6, 0, _alt], [9, 0, _alt]]] call _record;
    ["a wall across the shortcut keeps the detour",
        [[_walled, [6, 1, _alt], _foot] call _smooth, count (_walled select 2)], [false, 4]] call _expect;
    RTZ_testWall = false;
};

if (_failed isNotEqualTo []) then {
    throw format ["RTZ path smoothing failed: %1", _failed];
};
diag_log format ["RTZ path smoothing: %1 cases passed", _ran];
_ran
