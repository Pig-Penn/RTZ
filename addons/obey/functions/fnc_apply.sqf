#include "script_component.hpp"
/*
 * Author: Maxim
 * Handler body for QGVAR(apply). Puts the units LOCAL to this machine into Tight
 * Control, or takes them out; every other entry in the batch is skipped, since
 * CBA delivers the one event to each owning machine.
 *
 * Tight Control is the RTS behaviour model: the squad goes where it is ordered,
 * fights from where it stands, and takes no initiative of its own. Nothing
 * replaces movement — Zeus waypoints still move the group — the mode only takes
 * away the AI's reasons to ignore them: the engine subsystems in OBEY_FEATURES and
 * LAMBS' unit and group brains. Event-driven only; there is no watcher or tick.
 *
 * Entering captures each feature's prior state (public, so it survives an
 * ownership change and rtz_control's remote-control rebuild, which re-applies AI
 * features and copies variables) and leaving restores exactly that, rather than
 * a blanket enableAI that would undo a mission maker's own settings.
 *
 * LAMBS: lambs_danger_disableAI is shared with rtz_control's dismount lock. Each
 * side tags its own claim (QGVAR(lambsTag) here, rtz_control_dismountLambsTag
 * there; a soft read, no dependency) and only clears the flag when the other holds no claim, so a flag set by
 * the mission maker is never claimed and never cleared. The group-level
 * lambs_danger_disableGroupAI (flanking, assaults, group tactics) is claimed the
 * same way. It is released only by a squad-level release (the toggle, Reset),
 * never because one leaver walked away: deciding "last member out" from here
 * would read other machines' members, whose markers may not have arrived yet.
 *
 * Every unit turned on here is registered with this machine's FUNC(sweep), which
 * picks up men who join a Tight Control squad later and releases men who leave it.
 * FUNC(apply) may be handed units by a sweep on this machine, so it never relies
 * on anything a remote machine has to deliver first.
 *
 * A group in COMBAT is set back to AWARE on entry: with AUTOCOMBAT off nothing
 * else would lift it, and COMBAT is the slow bounding pace the mode exists to
 * remove. Behaviour is not touched on exit; AUTOCOMBAT coming back hands it to
 * the engine again.
 *
 * Arguments:
 * 0: Units (non-local entries skipped) <ARRAY>
 * 1: Tight Control on <BOOL>
 * 2: Force re-apply to a unit already on (locality change, stand-down) <BOOL> (default: false)
 * 3: Release the group-level LAMBS claim too (squad release; false for one leaver) <BOOL> (default: true)
 *
 * Return Value:
 * None
 *
 * Example:
 * [[_unit], true] call rtz_obey_fnc_apply
 *
 * Public: No
 */

params ["_units", "_on", ["_force", false], ["_releaseGroup", true]];

private _features = OBEY_FEATURES;

{
    private _unit = _x;
    if (isNull _unit || { !local _unit } || { !alive _unit }) then { continue };

    private _isOn = _unit getVariable [QGVAR(on), false];
    private _grp = group _unit;

    if (_on) then {
        if (_isOn && { !_force }) then { continue };

        // Captured once, on the real transition. A forced re-apply runs on a new
        // owner whose engine flags are its own defaults, not the unit's history.
        if (!_isOn) then {
            private _prior = _features apply { _unit checkAIFeature _x };
            SETPVAR(_unit,GVAR(prior),_prior);
        };

        { _unit disableAI _x } forEach _features;

        if (
            !(_unit getVariable ["lambs_danger_disableAI", false])
            || { _unit getVariable [QEGVAR(control,dismountLambsTag), false] }
        ) then {
            SETPVAR(_unit,lambs_danger_disableAI,true);
            SETPVAR(_unit,GVAR(lambsTag),true);
        };

        if (!isNull _grp) then {
            if !(_grp getVariable ["lambs_danger_disableGroupAI", false]) then {
                SETPVAR(_grp,lambs_danger_disableGroupAI,true);
                SETPVAR(_grp,GVAR(lambsGroupTag),true);
            };
            if (local _grp && { behaviour _unit == "COMBAT" }) then {
                // Strong: plain setBehaviour sets the group's mode but leaves each
                // man's own COMBAT in place, and with AUTOCOMBAT off nothing else
                // would lift it.
                _grp setBehaviourStrong "AWARE";
            };
        };

        SETPVAR(_unit,GVAR(on),true);

        // Keyed by netId (HashMaps take no objects); the group is the one he was
        // put under Tight Control in, which is how the sweep spots a leaver.
        GVAR(units) set [netId _unit, [_unit, _grp]];
        if (!isNull _grp) then { GVAR(groups) pushBackUnique _grp };
        call FUNC(startSweep);
    } else {
        if (!_isOn) then { continue };

        private _prior = _unit getVariable [QGVAR(prior), []];
        {
            if (_prior param [_forEachIndex, true]) then { _unit enableAI _x };
        } forEach _features;

        if (_unit getVariable [QGVAR(lambsTag), false]) then {
            SETPVAR(_unit,GVAR(lambsTag),nil);
            if !(_unit getVariable [QEGVAR(control,dismountLambsTag), false]) then {
                SETPVAR(_unit,lambs_danger_disableAI,nil);
            };
        };

        SETPVAR(_unit,GVAR(on),nil);
        SETPVAR(_unit,GVAR(prior),nil);

        GVAR(units) deleteAt (netId _unit);

        if (
            _releaseGroup
            && { !isNull _grp }
            && { _grp getVariable [QGVAR(lambsGroupTag), false] }
        ) then {
            SETPVAR(_grp,GVAR(lambsGroupTag),nil);
            SETPVAR(_grp,lambs_danger_disableGroupAI,nil);
        };
    };
} forEach _units;
