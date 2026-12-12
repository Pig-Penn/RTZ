#define COMPONENT hud
#define COMPONENT_BEAUTIFIED HUD
#include "\x\rtz\addons\main\script_mod.hpp"

// #define DEBUG_MODE_FULL
// #define DISABLE_COMPILE_CACHE

#ifdef DEBUG_ENABLED_HUD
    #define DEBUG_MODE_FULL
#endif

#ifdef DEBUG_SETTINGS_HUD
    #define DEBUG_SETTINGS DEBUG_SETTINGS_HUD
#endif

#include "\x\rtz\addons\main\script_macros.hpp"

// rtz_core's public contract: RENDER_WORLD / RENDER_UI and the CTX_* frame
// context indices for the renderers below, SRC_* / SEL_MAX_* / SIDE_NUM /
// VEH_SIDE_OK for the streams. Owned by the component that implements them, and
// included here by absolute path because this component is a consumer of both.
#include "\x\rtz\addons\core\script_macros_core.hpp"

// ─────────────────────────────────────────────────────────────────────────────
// STREAM ENGINE
// ─────────────────────────────────────────────────────────────────────────────
// A "stream" is one curator-scoped data feed: an id, a server gather function,
// the slice of the selection it reads, and a cadence. EFUNC(core,streamServer) owns
// the single watcher registry and the single poll loop; a new display costs a
// gather/draw pair and one EFUNC(core,registerStream) call, never another copy of the
// subscribe/diff/push machinery.
// SINGLE-quoted deliberately: these ids appear inside QUOTE(...) in
// CfgContext.hpp, and a double-quoted literal would terminate the config string
// the macro builds (docs/Gotchas.md §5).
// The SRC_* slice constants a stream is declared with, and the SEL_MAX_* /
// SIDE_NUM / VEH_SIDE_OK rules the engine applies and the displays below must
// agree with, come from core's script_macros_core.hpp included above.
#define STREAM_UNIT 'unit'
#define STREAM_VEH  'veh'
#define STREAM_DEST 'dest'
#define STREAM_TGT  'tgt'
#define STREAM_AIM  'aim'

// ─────────────────────────────────────────────────────────────────────────────
// TAG SYSTEMS
// ─────────────────────────────────────────────────────────────────────────────
// The unit head tags and the vehicle head tags are ONE mechanism with two
// declarations (FUNC(startTagSystem)), not two parallel implementations. They
// were the latter: a pair of near-identical start functions, a pair of
// CBA_SettingChanged watchers, a pair of visible/cache/dirty global triples, and
// every consumer of those globals carrying `isNil` guards because either system
// may be switched off in settings. GVAR(tagSystems) holds one record per system,
// declared whatever its master setting says (one switched off is just not
// visible), and the guards go with them.
//
// Record layout, keyed by system id (which is also its renderer id and its
// EFUNC(core,setDemand) consumer id — one name, so they cannot drift):
#define TAG_VISIBLE  0   // runtime show/hide, flipped by the shared context action
#define TAG_CACHE    1   // netId -> built entry, wiped whenever TAG_DIRTY is set
#define TAG_DIRTY    2   // set on a fresh packet or a settings change
#define TAG_RENDERER 3   // LINKFUNC of the RENDER_WORLD renderer
#define TAG_PRIORITY 4   // draw order within the frame loop
#define TAG_SLICES   5   // SRC_* slices this system demands from the stream engine
#define TAG_PREFIX   6   // lowercased setting-name prefix that dirties its cache
#define TAG_MASTER   7   // lowercased master enable setting

// "Is any tag system currently showing?" — a macro rather than a helper because
// FUNC(toggleTags) and FUNC(tagsContext)'s modifierFunction must agree on it
// exactly: the first hides everything when it is true, and the second labels the
// action "Hide" on the same condition. Two copies of that rule would eventually
// disagree and the button would lie about what it does.
#define ANY_TAGS_VISIBLE (((values GVAR(tagSystems)) findIf {_x select TAG_VISIBLE}) != -1)

// Model-space Z a MAN's tag hangs at (FUNC(tagAnchor)), before the Tag Height
// lift the draw pass adds on top of it. A flat constant because the engine has
// nothing stance-free to offer about a man: `selectionPosition "Head"` is
// animated by documentation, and `boundingBoxReal` — which replaced it precisely
// to escape that — turns out to hand back a GENERIC box for CAManBase whose top
// is stance-quantized, 1.9 upright and 0.8 prone. FUNC(tagAnchor)'s header
// carries the measurements. 1.9 is that upright figure: it clears a standing
// man's head (~1.8 m) and is where the old anchor sat on the frames it happened
// to be right.
//
// A label over an entity wants ONE height through every stance — see the
// HEAD_POS/MODEL_TOP split in script_macros.hpp. This is not a number to tune
// against a screenshot of a prone man.
#define MAN_TAG_TOP 1.9

// ─────────────────────────────────────────────────────────────────────────────
// SELECTION DIALOG
// ─────────────────────────────────────────────────────────────────────────────
// Spaced middot separator between the segments of a row / header line. Joining
// with it while dropping empty segments is FUNC(joinRow) — a function rather than
// a macro because the preprocessor splits macro arguments on commas regardless of
// square brackets, so JOIN(...) on an array literal would silently tear it apart.
#define ROW_SEP "   ·   "

// ── Named packet fields ──────────────────────────────────────────────────────
// The dialog's row builder reads the whole packet in order with `params`; these
// name the handful of fields the BUCKETING and SUMMARY paths reach for out of
// order (grouping keys, tallies, side tint), so those stay readable and survive a
// layout change. Indices are the writer's — FUNC(gatherUnitInfo)'s array order.
// Shared here rather than redefined per file now that the dialog is split across
// FUNC(buildSelectionRows) / FUNC(selectionHeader) / FUNC(groupDescriptor).
#define PKT_ISLDR   1
#define PKT_GRPID   2
#define PKT_SIDE    4
#define PKT_MORALE  9
#define PKT_FLAGS   11
#define PKT_DOWNED  12
#define PKT_TACTIC  14
#define PKT_ISLOCAL 22
#define PKT_GRPNET  24

// Bright per-side UI palette, indexed by SIDE_NUM — the selection dialog's
// group-separator tint.
#define SIDE_TINTS [[0.36, 0.61, 1.00, 1], [1.00, 0.42, 0.42, 1], [0.44, 0.85, 0.34, 1], [0.78, 0.49, 0.92, 1]]

// Shared status palette — one urgency colour system across the selection dialog
// rows and the unit head tags. RGBA, for engine draw / listbox colour.
#define COL_NORMAL [0.88, 0.95, 1.00, 1.0]
#define COL_DIM    [0.55, 0.55, 0.55, 1.0]
#define COL_WARN   [1.00, 0.78, 0.30, 1.0]
#define COL_BAD    [1.00, 0.38, 0.38, 1.0]
#define COL_GOLD   [1.00, 0.84, 0.40, 1.0]
// The LAMBS tactic segment carries no "TAC" prefix — it is identified by colour
// instead, deliberately the same amber as the Draw Destinations context action's
// tint (COLOR_DEST, below), so a group's tactic and the destination markers it
// is driving toward read as one system.
#define COL_TACTIC COLOR_DEST

// Disciplined icon on the unit tags: rtz_discipline's own glyph and tint, so the
// tag reads as the same thing the curator toggled. Copied rather than included,
// because hud does not depend on rtz_discipline. RGB and the near-alpha RGBA are
// both literals so the draw pass builds no array in the common case.
#define ICON_DISCIPLINED "\a3\ui_f\data\igui\cfg\simpleTasks\types\defend_ca.paa"
// Its stances' glyphs, likewise copied from rtz_discipline.
#define ICON_DISC_HOLD "\a3\3DEN\Data\CfgWaypoints\Hold_ca.paa"
#define ICON_DISC_DEFENSIVE "\a3\3DEN\Data\CfgWaypoints\Guard_ca.paa"
#define COL_DISCIPLINED_RGB [0.3, 0.8, 1]
#define COL_DISCIPLINED_NEAR [0.3, 0.8, 1, TAG_ALPHA_NEAR]

// In Cover icon on the unit tags: rtz_cover's Take Cover glyph and slot colour, so
// the tag reads as the order the curator gave. Copied for the same reason as the
// Disciplined ones. COVER_REACH is rtz_cover's LEAVE_DISTANCE: past it, a man is
// no longer held there.
#define ICON_IN_COVER "\a3\3DEN\Data\Attributes\Stance\middle_ca.paa"
#define COL_COVER_RGB [0.45, 0.85, 0.45]
#define COL_COVER_NEAR [0.45, 0.85, 0.45, TAG_ALPHA_NEAR]
#define COVER_REACH 3

// BIS simpletask icon family shared by the selection dialog rows
// (FUNC(buildSelectionRows)) and the unit head tags (FUNC(drawUnitTags)) —
// direct texture paths; CfgMarkers lookups can silently return "".
//
// FLAG_ICON is the status-flag icon at the right end of a unit tag (unit tags
// only). The Take Flag action glyph, NOT the map-marker flag it used to be:
// solid white where the marker is a hairline, and at the ~30 px this is drawn
// at, ink is what decides whether an icon reads or dissolves (45% of its sheet
// is ink against the marker's 22%). It is also the only flag texture in the
// game or in ZEN that is drawn solid — the other three (the two markers and
// returnflag_ca) are all outlines.
//
// FLAG_ICON_SCALE is the price of that choice. drawIcon3D scales the SHEET, not
// the glyph, so two icons at one size only come out the same size if they are
// cropped alike, and this one is not: it is a pole-and-flag drawn to the sheet's
// top and bottom edges (bbox 78% wide x 100% tall), while the simpletask family
// beside it is inset ~12% on every side. Left at the shared ICON_DRAW it would
// stand a head taller than the threat icon next to it — visibly a different
// system, and no gap constant can fix a size difference. 0.875/1.0 is that
// geometric match and the constant sits a little under it: the flag is the only
// SOLID glyph in the chain, so at an equal height it still carries more ink than
// the outlines beside it and reads as the larger of the two.
//
// The same correction on the layout side is FLAG_ICON_FOOT, below with the rest
// of the icon geometry — the sheet's own margin is not the tag's to spend.
#define ICON_ATTACK  "\a3\ui_f\data\igui\cfg\simpletasks\types\attack_ca.paa"
#define ICON_SEARCH  "\a3\ui_f\data\igui\cfg\simpletasks\types\search_ca.paa"
#define ICON_MOVE    "\a3\ui_f\data\igui\cfg\simpletasks\types\move_ca.paa"
#define ICON_HEAL    "\a3\ui_f\data\igui\cfg\simpletasks\types\heal_ca.paa"
#define ICON_RUN     "\a3\ui_f\data\igui\cfg\simpletasks\types\run_ca.paa"
#define ICON_GETIN   "\a3\ui_f\data\igui\cfg\simpletasks\types\getin_ca.paa"
#define ICON_DANGER  "\a3\ui_f\data\igui\cfg\simpletasks\types\danger_ca.paa"
#define ICON_TARGET  "\a3\ui_f\data\igui\cfg\simpletasks\types\target_ca.paa"
#define ICON_UNKNOWN "\a3\ui_f\data\igui\cfg\simpletasks\types\unknown_ca.paa"
// Vehicle warning glyphs (FUNC(buildVtagEntry)): DAMAGED and LOW FUEL.
#define ICON_REPAIR  "\a3\ui_f\data\igui\cfg\simpletasks\types\repair_ca.paa"
#define ICON_REFUEL  "\a3\ui_f\data\igui\cfg\simpletasks\types\refuel_ca.paa"
#define FLAG_ICON       "\a3\ui_f\data\igui\cfg\actions\takeflag_ca.paa"
#define FLAG_ICON_SCALE 0.78

// ── Unit tag icon geometry ───────────────────────────────────────────────────
// One tuned set, split across two files: FUNC(buildTagEntry) measures the icon
// placement offsets at cache-build time and FUNC(drawUnitTags) does the drawing, so
// they must agree or icons land off their measured slots. All are multiples of
// the tag's text size so icons scale WITH it (the original draw pass used a fixed
// 0.7 regardless of Tag Size, leaving large tags with postage-stamp icons).
//
// ICON_DRAW and ICON_FOOT are two units for one icon, and they stay two: the draw
// size is drawIcon3D's own, the footprint is UI-x. Their ratio (20.9) is the
// engine's conversion between them — drawIcon3D holds an icon at a CONSTANT
// SCREEN SIZE, so it is a fixed number and not a camera. Deriving one from the
// other through the measured _perMetre was tried and is wrong: it made the icons
// grow without bound as the camera pulled back.
//   ICON_DRAW      drawIcon3D render size
//   ICON_FOOT      icon's on-screen footprint (UI-x), used to butt icons flush
//   FLAG_ICON_FOOT the flag icon's, which is NOT one ICON_FOOT: its sheet is a
//                  pole-and-flag inked to ~78% of the width (FLAG_ICON_SCALE
//                  above), so a full slot pays for margin the simpletask icons
//                  do not carry and stands the glyph — and everything after it
//                  in the chain — off the words it belongs to. The slot follows
//                  the ink. The flag is the only icon that needs its own: every
//                  other item is a simpletask glyph (ICON_FOOT) or the ammo bar
//                  (BAR_FOOT)
//   ICON_TEXT_GAP  larger gap between the text and its first icon, so a status
//                  word like DOWN isn't cramped against the icon beside it
//   ICON_GAP       tighter gap between two adjacent icons
//   ICON_BASELINE  downward nudge, as a multiple of the text size, applied to
//                  EVERY item in the right-side chain (both icons and the ammo
//                  bar, in both tag families)
// Tuned so the default (size 0.03) reproduces the old ~0.7 icon — nudge FOOT /
// TEXT_GAP / GAP if icons overlap or drift at your UI scale.
//
// WHY THE BASELINE. drawIcon3D centres its ICON on the anchor it is given but
// hangs its TEXT below that anchor, and the tag line is drawn as text on a
// zero-size icon (FUNC(drawTagLine)). So an item sharing the line's anchor is
// centred half a line of text ABOVE the words it belongs to — which is exactly
// how the flag icon came to float up and right of the tag instead of reading as
// part of it. Half the font height puts an item's centre back on the text's
// em-box centre; the text size is already a UI-y measure (it is what
// FUNC(textWidth) measures with), so unlike BAR_HEIGHT this needs no axis-aspect
// conversion.
// ICON_HOVER_RADIUS is the Zeus-cursor pick distance (UI coordinates) for an
// icon's hover-expand.
//
// DECONFLICT_MAX_PASSES bounds FUNC(drawUnitTags)' tag-stacking sweep. Each pass
// drops a tag clear of EVERY tag it currently overlaps at once, so one pass
// resolves the ordinary case and a second mops up an overlap the first move
// exposed; the bound is there because this runs per tag per frame and a settling
// loop is not something to leave open-ended at that rate.
#define DECONFLICT_MAX_PASSES 2
// How often that sweep re-runs (s). Between runs each tag keeps the vertical shift the
// last sweep gave it; the tags still track their units every frame, and only a change in
// which tags overlap waits up to this long. It was the O(n^2) part of the renderer
// (docs/Performance.md), so it no longer runs every frame.
#define DECONFLICT_INTERVAL 0.1
// The alpha every tag inside 85 % of the tag distance draws at (the near end of the
// fade in FUNC(drawUnitTags)). Tag entries carry their colours pre-built at it.
#define TAG_ALPHA_NEAR 0.85
#define ICON_DRAW          23
#define ICON_FOOT          1.1
#define FLAG_ICON_FOOT     (ICON_FOOT * 0.75)
#define ICON_TEXT_GAP      0.9
#define ICON_GAP           0.3
#define ICON_BASELINE      0.5
#define ICON_HOVER_RADIUS  0.03

// ── Ammo bar geometry ────────────────────────────────────────────────────────
// The vertical magazine gauge that rides at the right end of the icon chain on
// both tag families (FUNC(drawTagBar)). Same contract as the icon block above:
// multiples of the tag's text size, measured in the builders and drawn in the
// renderers, so the two must agree.
//   BAR_FOOT / BAR_HEIGHT  the bar's on-screen footprint in the SAME units as
//                          ICON_FOOT — i.e. UI-x for the width, and for the
//                          height the UI-x-equivalent of a PHYSICALLY square
//                          extent, which FUNC(drawTagBar) converts to real UI-y
//                          through the measured axis aspect. Expressing both in
//                          one unit is what lets the layout cursor treat a bar
//                          and an icon as the same kind of thing.
//   BAR_PER_UI             UI footprint -> drawIcon3D size parameter. Derived
//                          from the icon pair rather than tuned again: the two
//                          describe the same mapping, and a second constant
//                          would be a second thing to keep in step.
//   BAR_WARN_AT/BAR_BAD_AT fill fractions at which the bar takes COL_WARN and
//                          then COL_BAD, the same urgency palette the status
//                          word uses.
//   BAR_MAX_VEH            cap on bars per vehicle tag, so a many-turreted hull
//                          cannot run its gauges off the end of the line.
#define BAR_FOOT     0.30
#define BAR_HEIGHT   1.40
#define BAR_PER_UI   (ICON_DRAW / ICON_FOOT)
#define BAR_WARN_AT  0.5
#define BAR_BAD_AT   0.25
#define BAR_MAX_VEH  4
// Procedural solid white, tinted per draw by the colour argument. A texture path
// would be a file dependency for a filled rectangle the engine can generate.
#define BAR_TEXTURE  "#(argb,8,8,3)color(1,1,1,1)"

// ── Status-flag tokens ───────────────────────────────────────────────────────
// The flags[] field of both packet layouts. These are WIRE values, not display
// text: the server writes them, the client tests them (FLAG_FLEEING in _flags)
// and looks each one's localized label up in GVAR(tagLabels) at render time.
// Never print a token directly — that is what put untranslatable English in the
// tags in the first place.
#define FLAG_PATH_OFF "PATH OFF"
#define FLAG_MOVE_OFF "MOVE OFF"
#define FLAG_FORCED   "FORCED"
#define FLAG_FLEEING  "FLEEING"
#define FLAG_HIDDEN   "HIDDEN"
#define FLAG_INSIDE   "INSIDE"
#define FLAG_BUSY     "BUSY"
#define FLAG_MOUNTED  "MOUNTED"
#define FLAG_LOW_FUEL "LOW FUEL"
#define FLAG_DAMAGED  "DAMAGED"

// RTZ-owned status words, same wire-token treatment as the flags above: the
// dialog and the tags each resolve them to display text at render time
// (FUNC(loadTagLabels) for the tags, LLSTRING directly for the dialog).
#define STATUS_DOWN "DOWN"

// ── LAMBS tasks that mean ROUTED ─────────────────────────────────────────────
// The task-side counterpart of FLAG_FLEEING, so a status word reading "Flee"
// draws red whether it arrived as RTZ's own flag (engine `fleeing`, which only
// answers where the unit is) or as the LAMBS task a remote crew still reports.
// Colour is keyed on these RAW strings and never on the display label: the
// labels are user-editable literals on one side and a stringtable entry on the
// other (FUNC(loadTagLabels)), so comparing what the reader sees would drop the
// red the first time either is re-worded or translated.
// LAMBS-EMITTED, so byte-for-byte exact — the same rows appear as keys in
// FUNC(loadTagLabels) and both places move together if LAMBS renames one.
// Panic and Retreat are deliberately NOT here: they are shaken, not broken.
#define TASKS_FLEEING ["Fleeing", "Fleeing (vehicle)", "Fleeing (enemy near)"]

// ── LAMBS danger-cause labels ────────────────────────────────────────────────
// Stringtable keys indexed by dangerType + 2 (-2 Forced AI … 10 Assessing; out
// of range → ""). Mirrors lambs_main_fnc_debugDangerType, inlined so the addon
// never hard-depends on LAMBS. Index 1 is LAMBS' "No Danger", deliberately
// blank so a calm unit shows nothing rather than a redundant label.
// Localized ONCE into GVAR(dangerLabels) at preInit — never localize these per
// row/per frame; the render paths read that array.
// Kept on one line on purpose: a stray space after a line-continuation `\`
// silently truncates the macro (see docs/Gotchas.md §6).
#define DANGER_LABEL_KEYS [LSTRING(DangerForcedAI), "", LSTRING(DangerEnemyDetected), LSTRING(DangerFire), LSTRING(DangerHit), LSTRING(DangerEnemyNear), LSTRING(DangerExplosion), LSTRING(DangerFriendlyDead), LSTRING(DangerDeadBody), LSTRING(DangerScreamHeard), LSTRING(DangerCanFire), LSTRING(DangerBulletClose), LSTRING(DangerAssessing)]

// ─────────────────────────────────────────────────────────────────────────────
// AI-STATE OVERLAYS (destination / target streams)
// ─────────────────────────────────────────────────────────────────────────────
// Context-action icons and their idle tints. The labels and tints themselves are
// resolved by EFUNC(core,overlayActionModifier) from the stream id — localize inside a
// QUOTE would hit the nested-quote problem (docs/Gotchas.md §5) — and a running
// overlay goes grey regardless of which one it is.
#define ICON_DEST "\a3\ui_f\data\igui\cfg\simpletasks\types\move_ca.paa"
#define ICON_TGT  "\a3\ui_f\data\igui\cfg\simpletasks\types\kill_ca.paa"
#define COLOR_DEST [1.00, 0.80, 0.40, 1]
#define COLOR_TGT  [0.70, 0.20, 0.20, 1]
#define ICON_AIM   "\a3\ui_f\data\igui\cfg\simpletasks\types\target_ca.paa"
#define COLOR_AIM  [0.55, 0.85, 1.00, 1]

// MAX_DRAW_DIST / FADE_NEAR / LABEL_CURSOR_RADIUS / LABEL_TEXT_SIZE / LABEL_FONT
// come from core/script_macros_core.hpp, included above — they are the shared
// overlay draw contract, not this component's to set.

// Server-side sanity cap (m) on unit → destination / estimated-target
// distance — mirrors the LAMBS debug renderer's cap.
#define KNOWLEDGE_MAX_DIST  6000

// FUNC(drawDestination): the line drops once the unit has effectively arrived.
// Icons swap foot/vehicle by unit type; when GVAR(destGrowWithSpeed) is on the
// size ramps DEST_SIZE_MIN→DEST_SIZE_MAX across 0→DEST_SPEED_MAX km/h (the LAMBS
// debug look), otherwise it holds at DEST_SIZE_FIXED.
// NOTE the DEST_ prefixes: this component also carries the unit-tag icon
// geometry above, where ICON_FOOT is a UI-x footprint and ICON_TARGET is the
// tag's target texture. Merging the two files collided on both names, and a
// silently redefined texture path renders as a missing icon rather than an
// error — so the overlay set is namespaced.
#define ARRIVE_RADIUS       3
#define ICON_DEST_FOOT      "\a3\ui_f\data\igui\cfg\simpletasks\types\walk_ca.paa"
#define ICON_DEST_VEHICLE   "\a3\ui_f\data\igui\cfg\simpletasks\types\car_ca.paa"
#define DEST_SPEED_MAX      30
#define DEST_SIZE_MIN       0.3
#define DEST_SIZE_MAX       0.9
#define DEST_SIZE_FIXED     0.65

// FUNC(drawTarget): how long (s) after the last sighting the overlay bottoms out
// at its dimmest — old intel visibly recedes. Aged client-side every frame from
// the snapshot's reference time, so the dim fades instead of stepping once per
// poll.
#define STALE_DIM_TIME      30
#define ICON_TGT_MARK       "\a3\ui_f\data\igui\cfg\targeting\impactpoint_ca.paa"
#define TGT_SIZE            0.9

// FUNC(drawAim): bore-line length (m) from a man's eyes and from a vehicle gun's
// muzzle, cut short at the ground; the lift (m) above a hull's centre used when the
// gun has no muzzle memory point; the end dot. Light blue, apart from the side
// colours Draw Targets uses, since the line says nothing about who is aimed at.
#define AIM_LEN_MAN         25
#define AIM_LEN_VEH         60
#define AIM_HULL_LIFT       1.5
#define COLOR_AIM_RGB       [0.55, 0.85, 1.00]
#define ICON_AIM_END        "\a3\ui_f\data\map\markers\military\dot_ca.paa"
#define AIM_END_SIZE        0.35

// NOTE: the spot-rendering and remote-control-indicator tunables moved to
// rtz_spotting's script_component.hpp along with FUNC(drawSpots) and
// FUNC(drawRcIndicator). A constant belongs to whichever component DRAWS with
// it, and those two renderers now live with the data they read — which is what
// removed the mutual rtz_hud/rtz_spotting dependency. AMP_GAPS_WORLD in
// particular is finally beside its map-space twin AMP_GAPS_MAP.
