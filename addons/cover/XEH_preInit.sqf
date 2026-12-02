#include "script_component.hpp"

ADDON = false;

PREP_RECOMPILE_START;
#include "XEH_PREP.hpp"
PREP_RECOMPILE_END;

// Initialised HERE rather than behind CBA_settingsInitialized: FUNC(canTakeCover)
// reads it from a ZEN context CONDITION, evaluated on every context-menu open from
// the first frame the curator display exists.
GVAR(enabled) = false;
GVAR(rush) = true;

// The aim session open on THIS client, [] when there is none.
GVAR(aiming) = [];

// Held groups whose units are local to THIS machine, and the poll that watches them
// (-1 while there are none). Bounded by the groups this machine owns, and emptied as
// holds end — see FUNC(holdTick).
GVAR(holds) = [];
GVAR(holdPFH) = -1;

// Soldiers this machine is sprinting to cover, and the per-frame handler steering
// them (-1 while there are none). Lives for seconds per order — see FUNC(rushTick).
GVAR(rushing) = [];
GVAR(rushPFH) = -1;

// Sprint animation per move set and weapon (FUNC(rushAnim)). Bounded by the man
// classes' move sets times four weapon kinds: a handful of entries for a whole mission.
GVAR(rushAnims) = createHashMap;

#include "initSettings.inc.sqf"

ADDON = true;
