#include "script_component.hpp"
/*
 * Author: Maxim
 * Keybind handler: teleports the local Zeus camera to the world position
 * under the map cursor. The engine's native middle-click map teleport is
 * blocked whenever the curator has an editing area (the camera is clamped to
 * the editing bounds), so this replicates it, bypassing the restriction.
 *
 * Bound to a CBA keybind (default "F") rather than plain MMB because the Zeus
 * map control consumes the raw middle-mouse press as its own (blocked)
 * teleport action before any script mouse handler sees it — left/right clicks
 * fire MouseButtonDown on the map control, the middle button fires nothing.
 *
 * Locality: pure client / UI. curatorCamera is the local Zeus camera; nothing
 * is sent to the server. Runs only on the key press; no per-frame cost.
 *
 * Arguments:
 * None
 *
 * Return Value:
 * Press was handled (consumed) <BOOL>
 *
 * Example:
 * call rtz_orders_fnc_curatorMapTeleport
 *
 * Public: No
 */

// Zeus open, and not typing in ZEN's search box
CHECK_CURATOR_INPUT;

// This one is map-only: there is no map cursor to read otherwise
if (!visibleMap) exitWith { false };

private _ctrlMap = findDisplay IDD_RSCDISPLAYCURATOR displayCtrl IDC_RSCDISPLAYCURATOR_MAINMAP;
if (isNull _ctrlMap) exitWith { false };

// Cursor position on the map → world (ctrlMapScreenToWorld extrapolates, so
// it always yields a position, even with the cursor off the map's edge)
private _worldPos = _ctrlMap ctrlMapScreenToWorld getMousePosition;

// Preserve the camera's height above the surface so the zoom level is kept
// across the jump (matches the feel of the native middle-click teleport). AGL,
// not ATL: over the sea ATL is measured from the seabed, so a jump from water to
// land gained the depth left behind, and one to deep water could land under it.
private _camera = curatorCamera;
private _height = (ASLToAGL getPosASL _camera) select 2;
_camera setPosASL (AGLToASL [_worldPos select 0, _worldPos select 1, _height]);

true
