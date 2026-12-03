#define COMPONENT cover
#define COMPONENT_BEAUTIFIED Cover
#include "\x\rtz\addons\main\script_mod.hpp"

// #define DEBUG_MODE_FULL
// #define DISABLE_COMPILE_CACHE

#ifdef DEBUG_ENABLED_COVER
    #define DEBUG_MODE_FULL
#endif

#ifdef DEBUG_SETTINGS_COVER
    #define DEBUG_SETTINGS DEBUG_SETTINGS_COVER
#endif

#include "\x\rtz\addons\main\script_macros.hpp"

// The aim session draws its slot markers through rtz_core's ONE Draw3D handler,
// so this component needs that contract (RENDER_WORLD, CTX_*).
#include "\x\rtz\addons\core\script_macros_core.hpp"

// ── Who can take cover ───────────────────────────────────────────────────────
// Written ONCE: the context condition (FUNC(canTakeCover)) and the selection that
// is actually ordered (FUNC(beginAiming), FUNC(orderCover)) must agree, or the menu
// offers an action that then orders nobody. On foot only — a crewman's cover is his
// vehicle — and never a player, including a curator's remote-controlled body.
#define IS_COVER_UNIT(u) (u isEqualType objNull \
    && {u isKindOf "CAManBase"} \
    && {alive u} \
    && {!isPlayer u} \
    && {isNull objectParent u} \
    && {simulationEnabled u})

// ── Slot search (FUNC(probeCover), FUNC(findSlots)) ─────────────────────────
// Zeus Wargame's cover finder (jac_fnc_findCoverFormation) is the reference for the
// shape of the search: probe outward from the cursor, let the direction to the
// nearest obstacle BE the facing, then fill a line of slots beside it that face the
// same way. These figures match its own where it has one.
#define SEARCH_REACH   3     // m — how far a probe looks for something to hide behind
#define PROBE_HEIGHT   0.5   // m above the ground the probe ray runs at: below this a
                             // kerb counts as cover, above it a waist-high wall doesn't
#define PROBE_HITS     4     // surfaces read per probe ray, so men standing in it (looked
                             // through) cannot hide the wall behind them
#define MIN_HIT        0.4   // m — a hit closer than this means the probe point is
                             // against or inside the object, not behind it
#define SLOT_BACK      0.9   // m — how far behind the obstacle's face the man stands
#define GROUND_SPAN    0.8   // m up and down from a slot the floor is looked for. A slot
                             // whose floor is further than this from the probe's is on
                             // another storey or a ledge, and is refused
#define LOS_HEIGHTS    [0.5, 0.9, 1.5]  // m — prone, crouched and standing eye lines.
                                        // The stance is the lowest one the cover leaves
                                        // a line of fire over
#define LOS_BEYOND     2     // m past the obstacle a line-of-fire ray runs
#define TERRAIN_LIP    0.25  // how much steeper (rise per metre) the ground in front of a
                             // slot must be than the ground behind it for terrain to be
                             // cover. A level probe ray meets any slope over ~10° within
                             // SEARCH_REACH, and without this every hillside would offer
                             // uphill-facing slots; a trench, ditch or crest has a lip a
                             // uniform slope lacks
#define TERRAIN_BACK   2     // m behind the slot the ground's own slope is sampled
#define LEAN_OFFSET    0.6   // m sideways a corner slot is moved to see past the edge
#define LEAN_HEIGHT    1.3   // m — eye line tested from that sidestep
#define LATERAL_STEP   0.75  // m between candidate points along a cover line
#define LATERAL_STEPS  25    // per side, per row — 18.75 m each way at most
#define PROBE_BUDGET   80    // candidate probes per plan. Each costs up to seven short
                             // ray casts; the budget is what bounds a plan in open
                             // ground, where every candidate fails and the search would
                             // otherwise walk all 150 of them
#define OCCUPIED_RADIUS 1    // m — a friendly soldier this close to a slot already holds
                             // it, and it is not offered (FUNC(findSlots))
#define SPACINGS       [1.5, 2.5, 4]    // m between slots; Alt cycles. Wargame's 1.5 first

// The eight probe directions for the first slot. Later slots probe only the first
// slot's direction, so a squad lines up along one face rather than wrapping a rock.
#define HEADINGS       [0, 45, 90, 135, 180, 225, 270, 315]

// ── Slot layout, as returned by FUNC(probeCover) ─────────────────────────────
#define SLOT_POS       0   // ASL, on the floor
#define SLOT_DIST      1   // m from the probe point to the obstacle; nearest wins
#define SLOT_DIR       2   // facing — toward the obstacle
#define SLOT_STANCE    3   // setUnitPos value: "MIDDLE" or "UP"

// ── Aim session ──────────────────────────────────────────────────────────────
#define PLAN_INTERVAL  0.2   // s between re-plans. Never in MouseMoving: a plan is up
                             // to PROBE_BUDGET probes, and the handler fires per pixel
#define REPLAN_MOVE    0.3   // m the cursor must move before a re-plan is worth making
#define MARKER_SIZE    1
#define HINT_TEXT_SIZE 0.03
#define FACING_LENGTH  1.2   // m — the tick drawn from each slot toward its obstacle
#define DIK_LALT       56    // DirectInput scancodes, written out: RTZ vendors no A3
#define DIK_ESCAPE     1     // headers, so a DIK_* token would resolve to nothing

#define ICON_COVER        "\a3\3DEN\Data\Attributes\Stance\middle_ca.paa"
#define ICON_STANCE_UP    "\a3\3DEN\Data\Attributes\Stance\up_ca.paa"
#define ICON_STANCE_MIDDLE "\a3\3DEN\Data\Attributes\Stance\middle_ca.paa"
#define ICON_NO_COVER     "\a3\ui_f\data\igui\cfg\simpleTasks\types\defend_ca.paa"
#define COLOR_SLOT        [0.45, 0.85, 0.45, 1]
#define COLOR_INVALID     [0.9, 0.2, 0.2, 1]

// ── Layout of a session in GVAR(aiming) ──────────────────────────────────────
// Client-local, exactly one at a time. AIM_FRAME is a FRAME guard, not a flag —
// see rtz_airstrike's FUNC(beginAiming) for why the opening click needs one.
#define AIM_UNITS      0
#define AIM_HANDLERS   1
#define AIM_FRAME      2
#define AIM_PLAN       3   // [slots, label], refreshed on PLAN_INTERVAL
#define AIM_PLANAT     4   // next re-plan time
#define AIM_CENTRE     5   // ASL point the last plan was made from
#define AIM_SPACING    6   // index into SPACINGS
#define AIM_ALTHELD    7   // Alt is down — KeyDown auto-repeats, so one press is latched

// ── Moving and holding ───────────────────────────────────────────────────────
#define ARRIVE_DISTANCE 2.5  // m — Wargame's figure. A doMove near a wall often stops a
                             // metre or two short, and a tighter radius turns those
                             // into timeouts
#define SNAP_DISTANCE   2.5  // m — an arrived man closer than this is set onto the slot
                             // exactly. A metre off a slot is often no cover at all
#define WATCH_RANGE     50   // m out along the facing the held man is told to watch
#define WATCH_HEIGHT    1.5
#define HOLD_POLL       1    // s between hold checks — see FUNC(holdTick)
#define LEAVE_DISTANCE  3    // m from his slot past which a man is no longer held.
                             // rtz_hud's COVER_REACH copies it for the tag icon

// ── The rush (FUNC(rushStart), FUNC(rushTick), FUNC(rushEnd)) ────────────────
// A soldier sent to cover is run there as a PUPPET — MOVE and ANIM off, carried by a
// sprint animation, turned toward his slot by hand every frame — so he cannot stop to
// trade shots on the way. Zeus Wargame's scripted move, cut down to one straight leg.
// Only where that leg is safe to run blind: short, clear and on legs that can sprint.
// Anything else walks the ordinary doMove.
#define RUSH_MAX        75   // m — beyond this the straight line is no longer a sensible
                             // route, and the AI's own pathfinding should take it
#define RUSH_LINE_HEIGHTS [0.4, 1.2]  // m — knee and chest. Either blocked, and the man
                                      // would run into it: walk instead
#define RUSH_LINE_HITS  6    // hits read per line test, so men in the way (ignored)
                             // cannot hide a wall behind them
#define RUSH_ARRIVE     1.2  // m — arrival radius handed to approach for a rush. The
                             // puppet steers onto the point, so it can be held to far
                             // less than a doMove's ARRIVE_DISTANCE, and the snap onto
                             // the slot stays a shuffle rather than a teleport
#define RUSH_TURN       20   // degrees per frame the hull may turn toward the slot
#define RUSH_STUCK_TIME 1.5  // s between progress checks
#define RUSH_RISE_TIME  1.5  // s added to the first progress check for a man who starts
                             // prone: getting up covers almost no ground
#define RUSH_STUCK_GAIN 0.75 // m he must have closed since the last check, or he is
                             // treated as stuck (a fence the line test missed, a
                             // vehicle parked across it) and re-sent as the walk
#define RUSH_PACES      ["Meva", "Mrun"]  // sprint, then run
#define RUSH_HOLDINGS   ["Sras", "Slow"]

// A rush record in GVAR(rushing), on the machine the soldier is local to.
#define RUSH_UNIT       0
#define RUSH_POS        1   // slot, ASL
#define RUSH_TOKEN      2   // errand token the rush belongs to; a newer order ends it
#define RUSH_ANIM_EH    3   // AnimDone handler that re-loops the sprint
#define RUSH_AI         4   // [MOVE, ANIM] as found, restored on the way out
#define RUSH_CHECKAT    5   // next progress check
#define RUSH_LASTDIST   6   // distance to the slot at the last check
#define RUSH_WALK       7   // the ordinary walk's approach arguments, for a stuck rush

// GVAR(slot) — public unit variable: the slot (ASL) a held man is holding, nil when
// he holds none. Set by FUNC(settleCover), cleared on every way out of the hold
// (FUNC(holdTick), FUNC(releaseUnits)); rtz_hud reads it for the In Cover tag icon.
// Public because the tag is gathered wherever the unit is local, and a curator may
// be looking from another machine.

// A hold record in GVAR(holds), one per group, on the machine its units are local to.
#define HOLD_GROUP      0
#define HOLD_MARK       1   // FUNC(waypointMark) at the moment the order was given
#define HOLD_UNITS      2   // [[unit, slotASL, errandToken], ...]
