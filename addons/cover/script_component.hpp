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
#define LEAVE_DISTANCE  3    // m from his slot past which a man is no longer held

// A hold record in GVAR(holds), one per group, on the machine its units are local to.
#define HOLD_GROUP      0
#define HOLD_MARK       1   // FUNC(waypointMark) at the moment the order was given
#define HOLD_UNITS      2   // [[unit, slotASL, errandToken], ...]
