#include "script_component.hpp"

// Curator modules are server-local, so an errand that spawned an object on any
// other machine forwards its Zeus grant here — see FUNC(grantCurators).
if (isServer) then {
    [QGVAR(grantCurators), LINKFUNC(grantCurators)] call CBA_fnc_addEventHandler;
};

// THE curator feedback channel for the whole mod — the receiving half of
// FUNC(notifyCurator). Every component that has to tell one curator what happened
// on a machine he cannot see fires at this one event: errand timeouts
// (FUNC(approach)), rtz_assemble's build/pack outcomes, rtz_captive's capture
// payout, rtz_officer's aura verdicts. Each of those used to register its own
// identical receiver on its own event name.
//
// The payload IS the zen_common_fnc_showMessage argument list, so a caller with
// format arguments and a caller with plain text share one convention.
if (hasInterface) then {
    [QGVAR(msg), {_this call zen_common_fnc_showMessage}] call CBA_fnc_addEventHandler;
};

// Setting-gated context features. Deferred to CBA_settingsInitialized so each
// synced setting holds the server's value before it is read (see rtz_hud /
// rtz_officer for the same pattern), and so ZEN's own postInit has already
// registered the actions the menu clean-up removes.
["CBA_settingsInitialized", {
    if (!hasInterface) exitWith {};

    // Strip ZEN's cluttered built-in context entries, then fold what is left of
    // the vehicle actions into one folder. Both are the same feature — one
    // curator-facing setting for "tidy ZEN's menu" — so they share its gate
    // rather than adding a second checkbox for the half nobody would turn off
    // on its own. Client-side only.
    //
    // The order is LOAD-BEARING. Removal strips Repair / Rearm / Refuel by the
    // path ["VehicleLogistics", ...]; regrouping DELETES that folder after moving
    // what is left of it into RTZ_Vehicle. Reversed, those three would ride the
    // move into RTZ's own folder and their removal paths would then miss and log.
    if (GVAR(enableCleanContextMenu)) then {
        [] call FUNC(removeContextActions);
        [] call FUNC(regroupVehicleActions);
    };
}] call CBA_fnc_addEventHandler;

// Turning the clean-up on mid-mission applies immediately instead of waiting
// for a restart. The reverse is one-way for BOTH halves: removal deletes the
// node out of ZEN's runtime action tree and ZEN offers no re-add for its own
// built-ins, and the regrouping likewise keeps no copy of the menu it rewrote —
// so turning the setting back OFF only takes effect on the next mission start.
// Each function self-guards against a repeated ON (ZEN logs an RPT error for an
// already-removed path, and a second regroup would stack a second entity test
// on the condition it already rewrote).
if (hasInterface) then {
    ["CBA_SettingChanged", {
        params ["_name", "_value"];
        if (toLower _name != toLower QGVAR(enableCleanContextMenu)) exitWith {};
        if (_value) then {
            [] call FUNC(removeContextActions);
            [] call FUNC(regroupVehicleActions);
        };
    }] call CBA_fnc_addEventHandler;
};
