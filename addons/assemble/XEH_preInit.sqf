#include "script_component.hpp"

ADDON = false;

PREP_RECOMPILE_START;
#include "XEH_PREP.hpp"
PREP_RECOMPILE_END;

// The vanilla curator "module" cog both context actions draw, resolved live rather
// than hardcoded (see script_component.hpp) and stamped onto the actions by the
// modifierFunction in CfgContext.hpp
GVAR(icon) = getText (configFile >> "CfgVehicleIcons" >> ICON_CONFIG_ENTRY);

// The vanilla assemble config, read once per game session into uiNamespace by
// XEH_preStart (FUNC(buildBagMaps)) so neither a mission start nor the context-menu
// path touches configFile. Only the ordering curator's client reads the maps (the
// action conditions and the two collectors); the errand handlers deliberately don't.
// The empty default keeps a lookup from an unexpected caller from throwing.
GVAR(bagInfo) = GETUVAR(GVAR(bagInfo),createHashMap);
GVAR(disassembleMap) = GETUVAR(GVAR(disassembleMap),createHashMap);

#include "initSettings.inc.sqf"

ADDON = true;
