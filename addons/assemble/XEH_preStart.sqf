#include "script_component.hpp"
#include "XEH_PREP.hpp"

// The CfgVehicles walk behind GVAR(bagInfo) / GVAR(disassembleMap), paid once per
// game session rather than at every mission start; XEH_preInit picks the maps up
// from uiNamespace.
call FUNC(buildBagMaps);
