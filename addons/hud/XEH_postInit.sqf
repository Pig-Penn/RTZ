#include "script_component.hpp"

// The frame loop, the stream engine and the selection poll are NOT started here —
// rtz_core owns and starts them. This component declares streams on that engine
// and registers renderers with it, exactly as rtz_mine, rtz_spotting and
// rtz_supply do.

// ─────────────────────────────────────────────────────────────────────────────
// STREAM DECLARATIONS — one block per data feed, both halves
// ─────────────────────────────────────────────────────────────────────────────
// A stream is its gatherer, the selection slice it reads, the setting naming its
// cadence, where its snapshots land, and — for a toggleable overlay — its
// renderer and its wording. The engine owns the registry, the poll loop, the
// diff, the push and the dispatch.
//
// Called on EVERY machine, not under isServer: EFUNC(core,registerStream)
// self-gates each half, and the CLIENT half is the point. Registered
// unconditionally, because a stream nobody subscribes to never runs — and because
// gating registration on a per-client display setting would mean a dedicated
// server deciding whether to feed its clients from its own copy of their
// preference (flip "Vehicle Tags" off in a server CBA config and every client's
// tags go blank, with nothing in the log to explain it).
//
// Every stream here reads AI brain state, so each names its HOLDER (last argument):
// the unit whose locality the read depends on. The engine gathers an entry wherever
// its holder is local, which for curator-spawned AI is that curator's machine.
//
// The two selection feeds are always-on and declare no overlay bundle; the three
// overlays are toggleable and take the engine's default raw-store
// receiver. Cadence: the selection feeds ride this component's own gatherInterval,
// the overlays the engine's shared pollInterval — they read far heavier state
// (expectedDestination / targetKnowledge) and are useful an order of magnitude
// slower.
[
    STREAM_UNIT, LINKFUNC(gatherUnitInfo), SRC_UNITS, QGVAR(gatherInterval), 0.3,
    LINKFUNC(receiveUnitData), [],
    {_this select 0}
] call EFUNC(core,registerStream);

[
    STREAM_VEH, LINKFUNC(gatherVehicleInfo), SRC_VEHS, QGVAR(gatherInterval), 0.3,
    LINKFUNC(receiveVehicleData), [],
    {effectiveCommander (_this select 0)}
] call EFUNC(core,registerStream);

[
    STREAM_DEST, LINKFUNC(gatherDestination), SRC_HULLS, QEGVAR(core,pollInterval), 2,
    ELINKFUNC(core,receiveOverlay),
    [
        LINKFUNC(drawDestination),
        QGVAR(enableDestinationDisplay),
        [LLSTRING(MsgDestinationsHidden), LLSTRING(MsgDestinationsShown)],
        [LLSTRING(ActionDrawDestinations), LLSTRING(ActionHideDestinations)],
        COLOR_DEST
    ],
    LINKFUNC(pathHolder)
] call EFUNC(core,registerStream);

[
    STREAM_TGT, LINKFUNC(gatherTarget), SRC_HULLS, QEGVAR(core,pollInterval), 2,
    ELINKFUNC(core,receiveOverlay),
    [
        LINKFUNC(drawTarget),
        QGVAR(enableTargetDisplay),
        [LLSTRING(MsgTargetsHidden), LLSTRING(MsgTargetsShown)],
        [LLSTRING(ActionDrawTargets), LLSTRING(ActionHideTargets)],
        COLOR_TGT
    ],
    LINKFUNC(targetHolder)
] call EFUNC(core,registerStream);

// Draw Aim: the gather only names the weapon and its muzzle point; the renderer
// reads the barrel's direction live every frame (FUNC(drawAim)).
[
    STREAM_AIM, LINKFUNC(gatherAim), SRC_HULLS, QEGVAR(core,pollInterval), 2,
    ELINKFUNC(core,receiveOverlay),
    [
        LINKFUNC(drawAim),
        QGVAR(enableAimDisplay),
        [LLSTRING(MsgAimHidden), LLSTRING(MsgAimShown)],
        [LLSTRING(ActionDrawAim), LLSTRING(ActionHideAim)],
        COLOR_AIM
    ],
    LINKFUNC(aimHolder)
] call EFUNC(core,registerStream);

if (!hasInterface) exitWith {};

// ─────────────────────────────────────────────────────────────────────────────
// CLIENT — displays, gated on this client's own settings
// ─────────────────────────────────────────────────────────────────────────────
// Setting-gated systems are deferred until the CBA_settingsInitialized event:
// reading a setting straight from postInit races the server→client settings sync
// (a nil read aborts the rest of postInit; a defensive default silently ignores a
// server-side "disabled"). CBA fires the event one frame after postInit, once
// every GVAR(enable*) holds the server's synced value.
// NOTE: CBA has no CBA_fnc_runAfterSettingsInit — that helper is ACE3/ZEN-only;
// calling the CBA_ name is a silent nil no-op (docs/Gotchas.md §4).
// Every function below only registers handlers and returns — no sleep/waitUntil —
// so they are `call`ed, not `spawn`ed.
["CBA_settingsInitialized", {
    // Selection info dialog. The master switch is read in the show-condition, not
    // around the registration, so ticking it mid-mission takes effect on the next
    // menu open. Each display has its own switch; this one governs only the action.
    private _action = [
        "RTZ_ViewSelInfo",
        LLSTRING(ActionBehavior),
        ["\a3\ui_f\data\igui\cfg\simpletasks\types\intel_ca.paa", [1, 1, 1, 1]],
        { call FUNC(openSelectionInfo) },
        { GVAR(enableSelectionInfo) && {EGVAR(core,selUnits) isNotEqualTo []} },
        [],
        {},
        {}
    ] call zen_context_menu_fnc_createAction;

    [_action, ["RTZ_Control"], 5] call zen_context_menu_fnc_addAction;

    // ── Head-tag systems ────────────────────────────────────────────────────
    // Two declarations of ONE mechanism (FUNC(startTagSystem)), not two
    // implementations — see the TAG_* record layout in script_component.hpp. Each
    // carries the setting prefix that dirties its cache, its own master setting,
    // its renderer and draw priority, and the selection slice it demands from the
    // stream engine. Declaring the slice is what stops the server gathering
    // packets for a system the curator has hidden.
    //
    // Both are declared whatever their master setting says, and start shown only if
    // it is on. A system switched off is a registry entry with no renderer and no
    // demand, which costs nothing - and the master watcher in XEH_preInit can only
    // turn on a system that is in the registry. They used to be declared only when
    // their master was on at mission start, so ticking "Unit Tags" mid-mission after
    // it started off did nothing until a restart.
    [
        QGVAR(unitTags), QGVAR(tag), QGVAR(enableUnitTags),
        LINKFUNC(drawUnitTags), 30, [SRC_UNITS]
    ] call FUNC(startTagSystem);

    [
        QGVAR(vehicleTags), QGVAR(vtag), QGVAR(enableVehicleTags),
        LINKFUNC(drawVehicleTags), 31, [SRC_VEHS]
    ] call FUNC(startTagSystem);

    // Single "Draw Tags" context menu button drives every tag system whose master
    // setting is on; its condition hides it while none is.
    call FUNC(tagsContext);
}] call CBA_fnc_addEventHandler;
