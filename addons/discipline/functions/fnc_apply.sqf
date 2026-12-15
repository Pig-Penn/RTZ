#include "script_component.hpp"
/*
 * Author: Maxim
 * Handler body for QGVAR(apply). Puts the units LOCAL to this machine under
 * Discipline, or takes them out; every other entry in the batch is skipped, since
 * CBA delivers the one event to each owning machine.
 *
 * Discipline is the RTS behaviour model: the squad goes where it is ordered,
 * fights from where it stands, and takes no initiative of its own. Nothing
 * replaces movement — Zeus waypoints still move the group — the mode only takes
 * away the AI's reasons to ignore them: the engine subsystems in DISCIPLINE_FEATURES and
 * LAMBS' unit and group brains.
 *
 * Entering captures each feature's prior state (public, so it survives an
 * ownership change and rtz_control's remote-control rebuild, which re-applies AI
 * features and copies variables) and leaving restores exactly that, rather than
 * a blanket enableAI that would undo a mission maker's own settings. A stance
 * change only moves features between "off" and "prior", so the same rule holds.
 *
 * Stances (script_component.hpp): the stance comes from the event when the
 * curator's order sends one, else from the group's public QGVAR(stance), so the
 * "Local" handler, joiners and captive's stand-down pick it up with no extra
 * argument. A held man gets doStop and a post — his position now — and FUNC(sweep)
 * keeps him there. Leaving a stance (or Discipline) hands him back to formation
 * with doFollow, unless another order took him first (no post): then that order
 * owns him. Hold is doStop, not disableAI "PATH": PATH off would flag every tag and make
 * rtz_path reject the squad.
 *
 * LAMBS: lambs_danger_disableAI is shared with rtz_control's dismount lock. Each
 * side tags its own claim (QGVAR(lambsTag) here, rtz_control_dismountLambsTag
 * there; a soft read, no dependency) and only clears the flag when the other holds no claim, so a flag set by
 * the mission maker is never claimed and never cleared. The group-level
 * lambs_danger_disableGroupAI (flanking, assaults, group tactics) is claimed the
 * same way. It is released only by a squad-level release (the toggle, Reset),
 * never because one leaver walked away: deciding "last member out" from here
 * would read other machines' members, whose markers may not have arrived yet.
 * A squad-level release also clears the group's order markers, or this machine's
 * sweep would bring the squad straight back in as joiners.
 *
 * Every unit turned on here is registered with this machine's FUNC(sweep), which
 * picks up men who join a Disciplined squad later and releases men who leave it.
 * FUNC(apply) may be handed units by a sweep on this machine, so it never relies
 * on anything a remote machine has to deliver first.
 *
 * A group in COMBAT is set back to AWARE on entry (not in Defensive, which hands
 * the pace back to the AI): with AUTOCOMBAT off nothing else would lift it, and
 * COMBAT is the slow bounding pace the mode exists to remove.
 *
 * Arguments:
 * 0: Units (non-local entries skipped) <ARRAY>
 * 1: Discipline on <BOOL>
 * 2: Force re-apply to a unit already on (locality change, stand-down) <BOOL> (default: false)
 * 3: Release the group-level claim and markers too (squad release; false for one leaver) <BOOL> (default: true)
 * 4: Stance, STANCE_*; -1 reads the group's QGVAR(stance) <NUMBER> (default: -1)
 *
 * Return Value:
 * None
 *
 * Example:
 * [[_unit], true] call rtz_discipline_fnc_apply
 *
 * Public: No
 */

params ["_units", "_on", ["_force", false], ["_releaseGroup", true], ["_stance", -1]];

private _features = DISCIPLINE_FEATURES;

{
    private _unit = _x;
    if (isNull _unit || { !local _unit } || { !alive _unit }) then { continue };

    private _isOn = _unit getVariable [QGVAR(on), false];
    private _grp = group _unit;
    private _key = netId _unit;
    private _record = GVAR(units) getOrDefault [_key, []];
    private _oldStance = _record param [REC_STANCE, STANCE_NONE];
    private _hadPost = (_record param [REC_POST, []]) isNotEqualTo [];
    // A man still holding a Take Cover slot (rtz_cover's public slot variable; a
    // soft read, the component may be absent) was in cover before the stance, and
    // the cover hold outlives it: doFollow would pull him off his slot, so ending the
    // stance leaves his movement to that hold, which lets him go on the squad's next
    // move.
    private _inCover = (_unit getVariable [QEGVAR(cover,slot), []]) isNotEqualTo [];

    if (_on) then {
        private _newStance = if (_stance < 0) then {
            _grp getVariable [QGVAR(stance), STANCE_NONE]
        } else {
            _stance
        };

        // Already in this exact state. A missing record (on, but not registered
        // here) is re-applied like a forced one.
        if (_isOn && { !_force } && { _record isNotEqualTo [] } && { _oldStance == _newStance }) then { continue };

        // Captured once, on the real transition. A forced re-apply runs on a new
        // owner whose engine flags are its own defaults, not the unit's history.
        if (!_isOn) then {
            private _prior = _features apply { _unit checkAIFeature _x };
            SETPVAR(_unit,GVAR(prior),_prior);
        };

        private _prior = _unit getVariable [QGVAR(prior), []];
        private _off = [_features, []] select (_newStance == STANCE_DEFENSIVE);
        {
            if (_x in _off) then {
                _unit disableAI _x;
            } else {
                if (_prior param [_forEachIndex, true]) then { _unit enableAI _x };
            };
        } forEach _features;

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
            if (_newStance != STANCE_DEFENSIVE && { local _grp } && { behaviour _unit == "COMBAT" }) then {
                // Strong: plain setBehaviour sets the group's mode but leaves each
                // man's own COMBAT in place, and with AUTOCOMBAT off nothing else
                // would lift it.
                _grp setBehaviourStrong "AWARE";
            };
        };

        // The hold. Re-taken on every change, so a Hold -> Defensive switch posts
        // the squad where it stands now.
        private _post = [];
        private _mark = [];
        if (_newStance != STANCE_NONE) then {
            _post = getPosASL _unit;
            // The mark is this machine's own reading, exact for FUNC(sweep)'s later
            // compares, unless the one the curator's client published with the
            // order differs: then the squad was moved on after the click, and
            // keeping the published mark lets the first sweep end the stance.
            _mark = WAYPOINT_MARK(_grp);
            private _published = _grp getVariable QGVAR(stanceMark);
            if (!isNil "_published") then {
                private _moved = count _published != count _mark;
                if (!_moved) then {
                    {
                        if ((_x distance (_mark select _forEachIndex)) > MARK_TOLERANCE) then { _moved = true };
                    } forEach _published;
                };
                if (_moved) then { _mark = _published };
            };
            // A stance is a squad-wide "hold here", so it ends any errand a man is
            // on (EFUNC(common,endErrand)) rather than stopping him under it: the
            // doStop below used to halt a walk the errand was still waiting on, which
            // then timed out with a failure toast, and the record taken below treated
            // him as on post mid-errand. Not on a forced re-apply (an ownership
            // change, whose errand carries on), and not for a man in a Take Cover
            // hold, which outlives the stance by design (see _inCover above).
            private _tokenNow = [_unit] call EFUNC(common,errandToken);
            if (
                !_force && { !_inCover } && { _tokenNow > 0 }
                && { _tokenNow != (_unit getVariable [QEGVAR(common,errandEnded), -1]) }
            ) then {
                [_unit] call EFUNC(common,endErrand);
            };
            doStop _unit;
        } else {
            if (_hadPost && {!_inCover}) then { _unit doFollow (leader _unit) };
        };

        SETPVAR(_unit,GVAR(on),true);
        if ((_unit getVariable [QGVAR(stance), STANCE_NONE]) != _newStance) then {
            if (_newStance == STANCE_NONE) then {
                SETPVAR(_unit,GVAR(stance),nil);
            } else {
                SETPVAR(_unit,GVAR(stance),_newStance);
            };
        };

        // Keyed by netId (HashMaps take no objects); the group is the one he was
        // Disciplined in, which is how the sweep spots a leaver.
        GVAR(units) set [_key, [_unit, _grp, _newStance, _post, [_unit] call EFUNC(common,errandToken), _mark, false, getPosASL _unit, []]];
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

        // A leaver follows his NEW leader, which is what he would do anyway.
        if (_hadPost && {!_inCover}) then { _unit doFollow (leader _unit) };

        SETPVAR(_unit,GVAR(on),nil);
        SETPVAR(_unit,GVAR(prior),nil);
        if (!isNil { _unit getVariable QGVAR(stance) }) then { SETPVAR(_unit,GVAR(stance),nil) };

        GVAR(units) deleteAt _key;

        if (_releaseGroup && { !isNull _grp }) then {
            if (_grp getVariable [QGVAR(lambsGroupTag), false]) then {
                SETPVAR(_grp,GVAR(lambsGroupTag),nil);
                SETPVAR(_grp,lambs_danger_disableGroupAI,nil);
            };
            // Idempotent, so every owning machine may do it.
            if (_grp getVariable [QGVAR(groupOn), false]) then { SETPVAR(_grp,GVAR(groupOn),nil) };
            if (!isNil { _grp getVariable QGVAR(stance) }) then { SETPVAR(_grp,GVAR(stance),nil) };
            if (!isNil { _grp getVariable QGVAR(stanceMark) }) then { SETPVAR(_grp,GVAR(stanceMark),nil) };
        };
    };
} forEach _units;
