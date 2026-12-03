/*
 * Pure pairing regressions for rtz_cover_fnc_assignSlots. Run in the HEMTT test
 * mission's debug console:
 * rtz_cover_fnc_assignSlots call compile preprocessFileLineNumbers "rtz_cover_slots.sqf"
 *
 * Receives the production function as _this. Soldiers are plain positions, read back
 * through the function's own position-getter argument, so no objects are involved.
 */
private _assign = _this;
private _self = {_this};

// Slot [posASL, distance, facing, stance], as FUNC(probeCover) returns it.
private _slot = {
    params ["_pos", ["_dir", 0]];
    [_pos, 1, _dir, "MIDDLE"]
};

// Pairs reduced to [soldier, slot position] so cases compare plain arrays.
private _run = {
    params ["_units", "_slots"];
    ([_units, _slots, _self] call _assign) apply {[_x select 0, (_x select 1) select 0]}
};

private _cases = [
    ["left man takes left slot (facing north)",
        [[[4, 0, 0], [2, 0, 0], [0, 0, 0]], [[[2, 10, 0]] call _slot, [[0, 10, 0]] call _slot, [[4, 10, 0]] call _slot]],
        [[[0, 0, 0], [0, 10, 0]], [[2, 0, 0], [2, 10, 0]], [[4, 0, 0], [4, 10, 0]]]],
    ["offset line: no diagonal through the squad",
        [[[0, 0, 0], [2, 0, 0], [4, 0, 0]], [[[10, 10, 0]] call _slot, [[12, 10, 0]] call _slot, [[14, 10, 0]] call _slot]],
        [[[0, 0, 0], [10, 10, 0]], [[2, 0, 0], [12, 10, 0]], [[4, 0, 0], [14, 10, 0]]]],
    ["facing east orders men along y",
        [[[0, 0, 0], [0, 4, 0]], [[[10, 0, 0], 90] call _slot, [[10, 4, 0], 90] call _slot]],
        [[[0, 4, 0], [10, 4, 0]], [[0, 0, 0], [10, 0, 0]]]],
    ["more men than slots: the furthest stays behind",
        [[[0, 0, 0], [1, -50, 0], [2, 0, 0]], [[[0, 10, 0]] call _slot, [[2, 10, 0]] call _slot]],
        [[[0, 0, 0], [0, 10, 0]], [[2, 0, 0], [2, 10, 0]]]],
    ["more slots than men: the nearest-to-cursor slot is used",
        [[[50, 0, 0]], [[[0, 10, 0]] call _slot, [[50, 10, 0]] call _slot, [[100, 10, 0]] call _slot]],
        [[[50, 0, 0], [0, 10, 0]]]],
    ["no men", [[], [[[0, 10, 0]] call _slot]], []],
    ["no slots", [[[0, 0, 0]], []], []]
];

private _failed = [];
{
    _x params ["_name", "_args", "_expected"];
    private _actual = _args call _run;
    if (_actual isNotEqualTo _expected) then {
        _failed pushBack [_name, _expected, _actual];
    };
} forEach _cases;

// Two men on the same spot tie on every sort key. Sorting [key, item] pairs would then
// compare the items; the function sorts [key, index], so this must not error and must
// still place both.
private _tied = [[[0, 0, 0], [0, 0, 0]], [[[0, 10, 0]] call _slot, [[2, 10, 0]] call _slot]] call _run;
if (count _tied != 2) then {
    _failed pushBack ["tied positions", 2, _tied];
};

if (_failed isNotEqualTo []) then {
    throw format ["RTZ cover slots failed: %1", _failed];
};
diag_log format ["RTZ cover slots: %1 cases passed", count _cases + 1];
count _cases + 1
