#include "script_component.hpp"
/*
 * Author: Maxim
 * Starts this machine's FUNC(sweep) if it is not already running. Called by
 * FUNC(apply) each time a unit is turned on; the sweep stops itself once it has
 * nothing left to watch, so an idle machine runs no handler at all.
 *
 * Arguments:
 * None
 *
 * Return Value:
 * None
 *
 * Example:
 * call rtz_discipline_fnc_startSweep
 *
 * Public: No
 */

if (GVAR(sweepPFH) != -1) exitWith {};

GVAR(sweepPFH) = [LINKFUNC(sweep), DISCIPLINE_SWEEP_INTERVAL] call CBA_fnc_addPerFrameHandler;
