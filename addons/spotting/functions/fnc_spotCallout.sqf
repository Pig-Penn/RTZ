#include "script_component.hpp"
/*
 * Author: Maxim
 * Dispatches a radio contact-report to every spotter Zeus's client.
 * Called server-side by FUNC(spotCheck) when a side newly spots a group
 * and the per-group cooldown (managed by the caller) has expired.
 * The location lookup and the choice of phrase run once; every curator on the side
 * gets the identical report, as stringtable keys his own client words.
 *
 * Arguments:
 * 0: Unit that authors the report (resolved to a man by the caller) <OBJECT>
 * 1: Contact category keys built during detection (FUNC(contactCategory)) <ARRAY>
 * 2: Spotter Zeus player objects (CBA targetEvent destinations) <ARRAY>
 * 3: World position of the first new contact, for the location lookup <ARRAY> (default: [])
 *
 * Return Value:
 * None
 *
 * Example:
 * [_reporter, ["infantry"], [_player], getPos _leader] call rtz_spotting_fnc_spotCallout
 *
 * Public: No
 */

params ["_reporter", "_reportCats", "_spotterPlayers", ["_contactPos", []]];

// ── Location qualifier ──────────────────────────────────────────────────────
// Find the nearest named place to the first new contact and describe it:
//   < 150 m  → "in <Name>"              (inside the settlement)
//   < 400 m  → "near <Name>"            (tactically close)
//   < 1500 m → "<direction> of <Name>"  (e.g. "northwest of Goisse")
//   otherwise → nothing                  (nothing close enough to be meaningful)
//
// Everything worded is sent as stringtable KEYS and assembled on each curator's own
// client (the spotAlert receiver in FUNC(spottingClient)), so the report reads in
// that player's language, not the host's. Only the place name is text: `text` of a
// location is already resolved here, and a map's names are mostly proper nouns.
// The qualifier is [locKey, args...], or [] for none.
private _loc = [];
if (_contactPos isNotEqualTo []) then {
    private _locs = nearestLocations [_contactPos, ["NameVillage", "NameCity", "NameCityCapital", "NameLocal", "Airport", "Strategic"], 1500];
    if (_locs isNotEqualTo []) then {
        private _place = _locs # 0;
        private _name  = text _place;
        if (_name != "") then {
            // distance2D ignores altitude so the thresholds are true map distances,
            // not inflated by terrain elevation on hilly maps like Malden.
            private _dist = _contactPos distance2D (locationPosition _place);
            _loc = switch (true) do {
                case (_dist < 150): { [LSTRING(LocIn), _name] };
                case (_dist < 400): { [LSTRING(LocNear), _name] };
                default {
                    private _dir = (locationPosition _place) getDir _contactPos;
                    private _cardinal = switch (true) do {
                        case (_dir < 22.5 || _dir >= 337.5): { LSTRING(DirNorth) };
                        case (_dir < 67.5):                  { LSTRING(DirNortheast) };
                        case (_dir < 112.5):                 { LSTRING(DirEast) };
                        case (_dir < 157.5):                 { LSTRING(DirSoutheast) };
                        case (_dir < 202.5):                 { LSTRING(DirSouth) };
                        case (_dir < 247.5):                 { LSTRING(DirSouthwest) };
                        case (_dir < 292.5):                 { LSTRING(DirWest) };
                        default                              { LSTRING(DirNorthwest) };
                    };
                    [LSTRING(LocDirection), _cardinal, _name]
                };
            };
        };
    };
};

// One phrase picked at random so repeated contacts don't sound identical. The keys
// sit in GVAR(calloutPhrases) (FUNC(spottingSystem)). The category keys are copied
// so a receiver on this machine (a listen-server host) cannot alias the caller's array.
private _report = [selectRandom GVAR(calloutPhrases), +_reportCats, _loc];
{
    [QGVAR(spotAlert), [_reporter, _report], _x] call CBA_fnc_targetEvent;
} forEach _spotterPlayers;
