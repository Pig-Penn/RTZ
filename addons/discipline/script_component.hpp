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

// FUNC(sweep) runs every DISCIPLINE_SWEEP_INTERVAL seconds while this machine
// owns a Disciplined unit. Each pass keeps the stance posts (a Zeus move on a held
// squad must register about as fast as rtz_cover's 1 Hz hold poll); every
// DISCIPLINE_MEMBERSHIP_PASSES-th pass also brings in joiners and releases
// leavers. Joining a squad is a rare, slow event, so that lag is invisible.
#define DISCIPLINE_SWEEP_INTERVAL 1
#define DISCIPLINE_MEMBERSHIP_PASSES 5

// Stances, a squad-level refinement of Discipline. The order lives in the public
// group variable QGVAR(stance) (nil = none); the applied value is mirrored on each
// man as QGVAR(stance) for the HUD.
//   HOLD      — the squad stops where it stands and is walked back to its post if
//               anything moves it. Discipline's full feature set stays off.
//   DEFENSIVE — the AI's own judgment comes back (DISCIPLINE_FEATURES restored to
//               their prior state: cover, prone, target chasing, combat pace), but
//               the squad is held around its post and called back to it: at once
//               past DEFENSIVE_LEASH, and past DEFENSIVE_SLACK once out of COMBAT.
//               LAMBS stays off, so there is no flanking or assaulting.
// Either one ends when the squad is given new waypoints (a Zeus move).
#define STANCE_NONE 0
#define STANCE_HOLD 1
#define STANCE_DEFENSIVE 2

#define ICON_HOLD "\a3\3DEN\Data\CfgWaypoints\Hold_ca.paa"
#define ICON_DEFENSIVE "\a3\3DEN\Data\CfgWaypoints\Guard_ca.paa"

// A man found this far from where the previous pass saw him was put there (Zeus
// drag, rtz_place), not walked: no one covers it on foot in one pass. He is
// re-posted where he stands rather than walked back.
#define TELEPORT_JUMP 15

// Metres from his post. HOLD_SLACK sits above a doMove's usual few-metre
// shortfall, so a man walked back is not sent again on every pass.
#define HOLD_SLACK 5
#define DEFENSIVE_SLACK 5
#define DEFENSIVE_LEASH 40

// GVAR(units) record: netId -> [unit, group, stance, postASL, errandToken,
// waypointMark, returning, lastPosASL, resume]. postASL is [] when the man holds no
// post: no stance, or another order took him (see FUNC(sweep)). resume is set only
// while another order has him: [RESUME_ERRAND or RESUME_PATH, the post he left].
#define REC_UNIT 0
#define REC_GROUP 1
#define REC_STANCE 2
#define REC_POST 3
#define REC_TOKEN 4
#define REC_MARK 5
#define REC_RETURNING 6
#define REC_LAST 7
#define REC_RESUME 8

// What took a held man off his post, and so what he does once it is over: an RTZ
// errand walks him back to the post he left; an rtz_path follow (the curator moved
// this one man deliberately) re-posts him where the path left him.
#define RESUME_ERRAND 0
#define RESUME_PATH 1

// A group's waypoints as a comparable snapshot; any change is a new Zeus order.
// Completed waypoints stay in the list, so working through old orders changes
// nothing. Same rule as rtz_cover's FUNC(waypointMark), inlined: discipline does
// not depend on cover.
#define WAYPOINT_MARK(grp) ((waypoints (grp)) apply {waypointPosition _x})

// QGVAR(stanceMark) — public group variable beside QGVAR(stance): the squad's
// WAYPOINT_MARK as the ordering curator's client saw it when he gave the stance.
// FUNC(apply) takes the mark there rather than when the order arrives, so a Zeus
// move made between the click and the order reaching a remote owner still ends the
// stance. Compared with MARK_TOLERANCE (m) per waypoint, because it was read on
// another machine; a Zeus move adds or moves a waypoint by far more.
#define MARK_TOLERANCE 1
