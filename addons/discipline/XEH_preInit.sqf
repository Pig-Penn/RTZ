#include "script_component.hpp"

ADDON = false;

PREP_RECOMPILE_START;
#include "XEH_PREP.hpp"
PREP_RECOMPILE_END;

// This machine's Disciplined units and squads, walked by FUNC(sweep). Machine-
// local on purpose: each machine sweeps only what it owns. Bounded by the units
// local here that are Disciplined; the sweep prunes the dead, the
// deleted, the released and the transferred on every pass.
// netId -> [unit, group he was Disciplined in]
GVAR(units) = createHashMap;
// Squads this machine has Disciplined men in (groups cannot be
// HashMap keys, and this list is a handful of entries)
GVAR(groups) = [];
// CBA per-frame handler id of the running sweep, -1 while stopped
GVAR(sweepPFH) = -1;
GVAR(sweepPass) = 0;

#include "initSettings.inc.sqf"
#include "initKeybinds.inc.sqf"

ADDON = true;
