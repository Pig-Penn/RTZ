#define COMPONENT discipline
#define COMPONENT_BEAUTIFIED Discipline
#include "\x\rtz\addons\main\script_mod.hpp"

// #define DEBUG_MODE_FULL
// #define DISABLE_COMPILE_CACHE

#ifdef DEBUG_ENABLED_DISCIPLINE
    #define DEBUG_MODE_FULL
#endif

#ifdef DEBUG_SETTINGS_DISCIPLINE
    #define DEBUG_SETTINGS DEBUG_SETTINGS_DISCIPLINE
#endif

#include "\x\rtz\addons\main\script_macros.hpp"

// The engine AI subsystems Discipline switches off, and the reason for each.
// MOVE / ANIM / PATH are deliberately absent: rtz_path's puppet executor and
// rtz_cover's rush capture and restore those, and a unit must still walk Zeus
// waypoints.
//   AUTOCOMBAT  — no self-promotion to COMBAT, the crawl-and-bound pace
//   COVER       — no breaking off to hunt for cover
//   SUPPRESSION — incoming fire does not pin him to the dirt
//   FSM         — the vanilla danger FSM's reactions are off
//   TARGET      — does not leave the formation to chase what he sees, yet
//                 AUTOTARGET (left on) still lets him aim and fire where he
//                 stands. The one lever whose in-game effect needs re-checking;
//                 see docs/Testing.md. Drop it from this list to back it out.
// Order matters only in that QGVAR(prior) is stored index-parallel to it.
#define DISCIPLINE_FEATURES ["AUTOCOMBAT", "COVER", "SUPPRESSION", "FSM", "TARGET"]

// Hint icon over each affected entity on toggle (vanilla "defend" task glyph)
#define ICON_DISCIPLINE "\a3\ui_f\data\igui\cfg\simpleTasks\types\defend_ca.paa"
#define COLOR_DISCIPLINE_ON [0.3, 0.8, 1, 1]
#define COLOR_DISCIPLINE_OFF [1, 1, 1, 1]
#define HINT_DURATION 3

// Seconds between FUNC(sweep) passes, which bring men who join a Disciplined
// squad under it and release men who leave. Runs only while this machine owns a
// Disciplined unit. Joining a squad is a rare, slow event, so a few seconds'
// lag is invisible and the pass costs a handful of variable reads.
#define DISCIPLINE_SWEEP_INTERVAL 5
