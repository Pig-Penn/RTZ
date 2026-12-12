#include "script_component.hpp"
/*
 * Author: Maxim
 * Single "Draw Tags" ZEN context menu entry driving every live tag system
 * (FUNC(startTagSystem)) — the infantry head tags and the vehicle tags used to
 * register their own separate buttons; this condenses them into one. The press
 * goes to FUNC(toggleTags), which computes one target state for whichever
 * systems are present; the label/tint here mirror what those systems report.
 *
 * Loading: called from XEH_postInit after CBA_settingsInitialized, after both tag
 * systems are declared. The action is listed only while at least one system's
 * master setting is on, read live so a mid-mission change shows or hides it.
 * Client-only, registers one ZEN context menu action — no scheduled ops.
 *
 * Arguments:
 * None
 *
 * Return Value:
 * None
 *
 * Example:
 * call rtz_hud_fnc_tagsContext
 *
 * Public: No
 */

if (!hasInterface) exitWith {};

// ── ZEN context menu toggle (label/tint mirror the current state) ───────────
private _action = [
    "RTZ_ToggleTags",
    LLSTRING(ActionDrawTags),
    ["\a3\Modules_F_Curator\Data\portraitMissionName_ca.paa", [1, 1, 1, 1]],
    { call FUNC(toggleTags) },
    // Plain getVariable: TAG_MASTER holds the setting's NAME (Gotchas §6)
    { ((values GVAR(tagSystems)) findIf {missionNamespace getVariable [_x select TAG_MASTER, true]}) != -1 },
    [],
    {},
    {
        params ["_action"];
        // "Hide" is offered while ANY live tag system is visible. Read through
        // the same ANY_TAGS_VISIBLE macro FUNC(toggleTags) acts on, so the label
        // and the press can never describe different things.
        if (ANY_TAGS_VISIBLE) then {
            _action set [ACTION_INDEX_DISPLAYNAME, LLSTRING(ActionHideTags)]; // Off
            _action set [ACTION_INDEX_ICONCOLOR, [1, 1, 1, 1]]; // White
        } else {
            _action set [ACTION_INDEX_DISPLAYNAME, LLSTRING(ActionDrawTags)]; // On
            _action set [ACTION_INDEX_ICONCOLOR, [0.50, 0.50, 0.50, 1]]; // Grey
        };
    }
] call zen_context_menu_fnc_createAction;

[_action, ["RTZ_Overlays"], 2] call zen_context_menu_fnc_addAction;
