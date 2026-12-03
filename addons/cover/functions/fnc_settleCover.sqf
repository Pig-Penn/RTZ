#include "script_component.hpp"
/*
 * Author: Maxim
 * Arrival hook for one soldier's walk to cover: sets him on the slot, faces him at the
 * cover, takes the slot's stance and holds him there. Runs where he is local
 * (EFUNC(common,approach) only resolves there).
 *
 * The hold is doStop plus doWatch, Wargame's pair: doStop is what keeps him facing the
 * direction he was last told to watch. It is ended by FUNC(holdTick) when the squad is
 * given new waypoints, which is how a curator moves a squad on.
 *
 * Within SNAP_DISTANCE he is set onto the slot exactly. A doMove near a wall commonly
 * stops a metre or two short, and a metre off a slot is often no cover at all — the
 * same correction Wargame makes.
 *
 * Arguments:
 * 0: Soldier <OBJECT>
 * 1: Slot position, ASL <ARRAY>
 * 2: Facing, degrees <NUMBER>
 * 3: Stance, setUnitPos value <STRING>
 * 4: The group's waypoint mark at the order (FUNC(waypointMark)) <ARRAY>
 *
 * Return Value:
 * None
 *
 * Example:
 * [_unit, _posASL, 90, "MIDDLE", _mark] call rtz_cover_fnc_settleCover
 *
 * Public: No
 */

params ["_unit", "_pos", "_dir", "_stance", "_mark"];

// Out of the sprint first, whatever happens next: this is the rush's normal way out,
// and every exit below must leave him with his AI back.
[_unit] call FUNC(rushEnd);

if (!alive _unit || {!local _unit} || {!isNull objectParent _unit}) exitWith {};

// Set for the walk by EFUNC(common,approach); the walk is over.
_unit setVariable ["lambs_danger_forceMove", nil];

private _group = group _unit;

// The squad was moved on while he was still running: the hold is already cancelled.
if ([_group, _mark] call FUNC(waypointsChanged)) exitWith {
    [[_unit]] call FUNC(releaseUnits);
};

// 2D, as EFUNC(common,approach) measures arrival: an object-to-array `distance` does
// not read the array as ASL, and the snap would silently never fire.
if ((_unit distance2D _pos) < SNAP_DISTANCE) then {
    _unit setPosASL _pos;
};

_unit setDir _dir;
_unit doWatch ASLToAGL (_pos vectorAdd [(sin _dir) * WATCH_RANGE, (cos _dir) * WATCH_RANGE, WATCH_HEIGHT]);
doStop _unit;
_unit setUnitPos _stance;

// The errand token as it stands now, which is this order's. Any later order sent
// through EFUNC(common,approach) bumps it, and FUNC(holdTick) then lets him go
// without touching him — the newer order owns him.
private _entry = [_unit, _pos, [_unit] call EFUNC(common,errandToken)];

private _index = GVAR(holds) findIf {(_x select HOLD_GROUP) isEqualTo _group};

if (_index == -1) then {
    GVAR(holds) pushBack [_group, _mark, [_entry]];
} else {
    private _record = GVAR(holds) select _index;

    // A hold from an order given against different waypoints: the squad was moved on
    // and then ordered into cover again before FUNC(holdTick) noticed. Whoever is left
    // from that older hold is let go, and this order's mark takes over — otherwise the
    // older mark would release this order's men on the next poll.
    if ((_record select HOLD_MARK) isNotEqualTo _mark) then {
        private _stale = ((_record select HOLD_UNITS) select {
            _x params ["_heldUnit", "", "_token"];
            _heldUnit isNotEqualTo _unit && {local _heldUnit} && {([_heldUnit] call EFUNC(common,errandToken)) == _token}
        }) apply {_x select 0};

        [_stale] call FUNC(releaseUnits);

        _record set [HOLD_MARK, _mark];
        _record set [HOLD_UNITS, []];
    };

    private _held = _record select HOLD_UNITS;
    private _existing = _held findIf {(_x select 0) isEqualTo _unit};

    if (_existing == -1) then {
        _held pushBack _entry;
    } else {
        _held set [_existing, _entry];
    };
};

// Last, once the hold is recorded: the tag icon must never claim a hold that the
// poll does not know about, or nothing would ever clear it.
_unit setVariable [QGVAR(slot), _pos, true];

if (GVAR(holdPFH) == -1) then {
    GVAR(holdPFH) = [LINKFUNC(holdTick), HOLD_POLL] call CBA_fnc_addPerFrameHandler;
};
