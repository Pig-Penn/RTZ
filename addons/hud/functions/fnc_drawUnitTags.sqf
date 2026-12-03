#include "script_component.hpp"
/*
 * Author: Maxim
 * RENDER_WORLD renderer for the infantry head tags. Called once per frame by
 * EFUNC(core,frameLoop) with the shared frame context — the Zeus test, the camera
 * basis and the mouse position are already resolved, so this pass does no camera
 * query of its own.
 *
 * The tag is one discrete text line (e.g. "Rifleman · HP 62 · FLEEING") fed by
 * the same live server packets the selection info dialog uses
 * (EGVAR(core,selUnits) / GVAR(unitData), maintained by EFUNC(core,selectionPoll)
 * and the STREAM_UNIT feed). It is assembled by FUNC(buildTagEntry) from the
 * fields enabled in CBA settings (role, health, morale, suppression, magazine
 * rounds, status, LAMBS tactic, current AI command) and drawn in a static colour
 * so urgency never recolours the whole line — only the LAMBS tactic (amber, the
 * Draw Destinations tint, which is what names it as the tactic without a "TAC "
 * prefix) and the trailing status word (DOWN / FLEEING) carry their own, split
 * off at measured text boundaries by FUNC(drawTagLine). DOWN / FLEEING shows
 * regardless of the status field setting.
 * Mounted units are skipped: the vehicle tag covers their vehicle.
 *
 * Two optional icons ride the same screen-space placement trick, each
 * hover-expandable to its full detail (GVAR(tagShow{Flag,Threat}Icon)):
 *   — a flag icon at the right end when the unit carries status flags
 *     (HIDDEN, BUSY, PATH OFF, …);
 *   — a threat icon between the text and the flag icon — the unit's LAMBS danger
 *     cause if any, else its current attack target (danger always wins, the same
 *     rule the dialog uses) — hovering reveals the full detail.
 *
 * A Disciplined icon (GVAR(tagShowDiscipline)) leads the right-side chain while
 * the unit is under Discipline (rtz_discipline), its glyph showing the stance;
 * hovering names it. An In Cover icon (GVAR(tagShowCover)) follows it while the
 * unit holds a Take Cover slot (rtz_cover).
 *
 * A vertical ammunition gauge (GVAR(tagShowAmmoBar)) closes the right-side chain
 * past both icons: the loaded primary magazine as a fill, amber then red as it
 * runs down (FUNC(drawTagBar), shared with the vehicle tags). It has no hover —
 * the fill is the whole reading — and unlike the text ammo field it stays drawn
 * at full, because a gauge that vanishes reads as broken rather than as full.
 *
 * Per-frame cost: the text, colours, widths and icon offsets are all cached per
 * unit (TAG_CACHE) and rebuilt only after a fresh server push or a tag* setting
 * change, so the steady state is two hashmap lookups and the draws below.
 *
 * Three passes per frame: (1) resolve each selected unit to a render record
 * (screen pos, per-metre scales, cache entry); (2) de-conflict vertically so
 * bunched tags stack instead of piling; (3) draw. The layout pass needs every
 * survivor's screen extent up front, hence the split from a single loop.
 *
 * Arguments:
 * 0: Frame context, see the CTX_* indices in script_component.hpp <ARRAY>
 *
 * Return Value:
 * None
 *
 * Example:
 * _ctx call rtz_hud_fnc_drawUnitTags
 *
 * Public: No
 */

params ["_ctx"];

private _ids = EGVAR(core,selUnits);
if (_ids isEqualTo []) exitWith {};

// This renderer is only registered while its system is in the registry
// (FUNC(applyTagVisibility)), so the record is always there — but a nil read
// would abort the whole pass, so it is not worth assuming.
private _sys = GVAR(tagSystems) get QGVAR(unitTags);
if (isNil "_sys") exitWith {};

if (_sys select TAG_DIRTY) then {
    _sys set [TAG_CACHE, createHashMap];
    _sys set [TAG_DIRTY, false];
};

private _camPos   = _ctx select CTX_CAMPOS;
private _camRight = _ctx select CTX_CAMRIGHT;
private _camUp    = _ctx select CTX_CAMUP;
private _mouse    = _ctx select CTX_MOUSE;
private _aspect   = _ctx select CTX_ASPECT;

private _cache    = _sys select TAG_CACHE;
private _data     = GVAR(unitData);
private _maxDist  = GVAR(tagMaxDistance);
private _fadeIn   = _maxDist * 0.85;
private _size     = GVAR(tagSize);
private _iconDraw = _size * ICON_DRAW;   // icons scale with the tag size
private _liftUI   = GVAR(tagHeight);     // UI-y, NOT metres — see pass 1

// ── Pass 1: resolve each selected unit to a render record ────────────────────
// [_scr, _perMetreRight, _posASL, _alpha, _entry, _yShift]. Only survivors reach
// the layout and draw passes. _perMetreRight is UI-x per metre of camera-right
// at this unit's depth — exact for any FOV, no formula guesswork — used to
// convert measured UI offsets back to world metres, and to size the icons. The
// camera-up equivalent is that same number times the frame's screen aspect
// (CTX_ASPECT), so it costs a multiply rather than the second `worldToScreen`
// per unit it used to.
private _records = [];
{
    private _entry = _cache get _x;
    if (isNil "_entry") then {
        private _pkt = _data get _x;
        if (isNil "_pkt") then { continue };                        // packet not arrived yet
        if (FLAG_MOUNTED in (_pkt select 11)) then { continue };    // vehicle card covers it
        _entry = [_pkt] call FUNC(buildTagEntry);
        _cache set [_x, _entry];
    };
    if !(_entry select 16) then { continue };                       // every field/icon toggled off

    private _unit = objectFromNetId _x;
    // objectParent re-check: the unit can mount between server pushes.
    if (isNull _unit || {!alive _unit} || {!isNull objectParent _unit}) then { continue };

    // [] while the model has not resolved on this machine — see FUNC(tagAnchor)
    // for why that has to be tested rather than fed to `distance`.
    // FUNC(tagAnchor)'s man branch, inlined: every unit here is a dismounted man (the
    // mounted test above), and a call scope per tag per frame was measurable.
    private _head = _unit modelToWorldVisual [0, 0, MAN_TAG_TOP];
    if (count _head < 3) then { continue };
    private _dist = _camPos distance _head;
    if (_dist > _maxDist) then { continue };

    // Scales measured at the UNLIFTED anchor, then the lift applied. Legitimate
    // in either order — the lift rides camera-up, which is perpendicular to the
    // view axis, so it does not change the point's DEPTH and the per-metre scale
    // is the same before and after — and this order is what lets the lifted
    // screen position be arithmetic instead of a third `worldToScreen`.
    private _headASL = AGLToASL _head;
    private _scr = worldToScreen _head;
    if (_scr isEqualTo []) then { continue };                       // unit off-screen
    private _oneRight = worldToScreen (ASLToAGL (_headASL vectorAdd _camRight));
    if (_oneRight isEqualTo []) then { continue };
    private _perMetreRight = (_oneRight select 0) - (_scr select 0);
    if (_perMetreRight <= 1e-6) then { continue };

    // Vertical lift: a SCREEN distance, offset along camera-up — not world +Z,
    // which projects to nothing from a top-down camera and collapses the tag onto
    // its icon.
    //
    // This used to be a world-METRE offset, `_zOff * (1 max (_dist / 30))`, and
    // its comment claimed a gap that was "constant at any pitch/zoom". It was not.
    // A world offset projects to `offset * |perMetreUp|`, and |perMetreUp| goes as
    // 1 / (dist * tan(vFOV/2)), so the distance-scaling cancelled DISTANCE and
    // left the gap proportional to 1 / tan(vFOV/2): the tag climbed off its unit
    // as the Zeus camera zoomed in and sat down on the icon as it zoomed out. And
    // under 30 m the `1 max` clamp froze the numerator, so the gap went as 1/dist
    // there. Converting a UI offset through the measured scale — the same thing
    // ICON_BASELINE and every chunk offset below already do — is what actually
    // delivers a constant gap, at any distance, pitch AND zoom.
    //
    // ASL, not the AGL FUNC(tagAnchor) returns. A camera-basis offset added to an
    // AGL position holds HEIGHT ABOVE GROUND, not altitude, so it rides the terrain
    // under it instead of following the screen axis — see FUNC(drawTagLine), which
    // takes its centre in ASL for the same reason. Everything downstream (the
    // de-confliction nudge, the chunk walk, the icon slots) offsets from this.
    private _posASL = _headASL;
    private _perMetreUp = _perMetreRight * _aspect;
    if (_liftUI > 0 && {abs _perMetreUp > 1e-6}) then {
        // `abs`: a positive setting must always move the tag UP the screen, and
        // _perMetreUp is negative (UI-y grows downward, camera-up does not).
        _posASL = _headASL vectorAdd (_camUp vectorMultiply (_liftUI / (abs _perMetreUp)));
        // worldToScreen hands back a fresh array per call, so this is ours to
        // move; the shift is known, which is the whole point of lifting in UI.
        _scr set [1, (_scr select 1) - _liftUI];
    };

    private _alpha = linearConversion [_fadeIn, _maxDist, _dist, TAG_ALPHA_NEAR, 0, true];
    _records pushBack [_scr, _perMetreRight, _posASL, _alpha, _entry, 0, _x];
} forEach _ids;

if (_records isEqualTo []) exitWith {};

// ── Pass 2: vertical de-confliction ─────────────────────────────────────────
// Working top-of-screen downward, push each tag below any already-placed tag it
// overlaps — horizontal extent from the measured widths, one line-height of
// vertical clearance. Records only their final screen Y; the resulting shift is
// stored per record and applied in the draw pass.
//
// MAX semantics, not stepping. This used to move a tag down one line-height per
// collision and then re-scan every placed tag, needing a pass per line of
// displacement — so a bunched squad (which is the normal case, and the only case
// this pass exists for) ran up to O(n) passes over an O(n) list for each of n
// tags, EVERY FRAME. Taking the maximum clears the tag past every tag it overlaps
// in one sweep instead. A move can still expose an overlap with a tag placed
// lower again, hence the repeat — but it converges in one or two, so the loop is
// bounded outright rather than trusted to settle.
// Re-run the stacking sweep only every DECONFLICT_INTERVAL; between runs each tag keeps
// the shift it was given, keyed by netId (a tag new since the last sweep gets none until
// the next). GVAR(tagShifts) is replaced wholesale by every sweep, so it holds at most
// the current selection.
if (_ctx select CTX_NOW >= GVAR(tagShiftAt)) then {
    GVAR(tagShiftAt) = (_ctx select CTX_NOW) + DECONFLICT_INTERVAL;
    private _shifts = createHashMap;

    // Clears the text + icon band between stacked tags. The larger of the two tag
    // sizes, because a unit tag may now stack against a vehicle tag.
    private _lineH = (_size max GVAR(vtagSize)) * 1.5;
    private _order = [];
    { _order pushBack [(_x select 0) select 1, _forEachIndex] } forEach _records;
    _order sort true;                                                  // top of screen first

    // [xCentre, halfWidth, finalY]. Seeded with the vehicle tags' footprints, so a
    // unit tag steps clear of a vehicle tag as it does of another unit tag — they
    // used to print over each other. FUNC(drawVehicleTags) draws after this pass,
    // so these are last frame's; a stamp older than a few frames means that
    // renderer has stopped (hidden or switched off) and they are ignored.
    private _placed = [];
    GVAR(vtagRects) params ["_vStamp", "_vRects"];
    if ((_ctx select CTX_NOW) - _vStamp < 0.5) then { _placed append _vRects };
    {
        private _rec = _records select (_x select 1);
        private _scr = _rec select 0;
        private _xC  = _scr select 0;
        private _hw  = (_rec select 4) select 15;   // composed half-width (text + present icons)
        private _finalY = _scr select 1;
        private _pass = 0;
        private _bumped = true;
        while {_bumped && (_pass < DECONFLICT_MAX_PASSES)} do {
            _bumped = false;
            {
                // Rebinding _x here is safe twice over: the inner block binds its own
                // in its own scope (docs/Gotchas.md §2), and the outer
                // one was read into _rec above regardless. This used to cite the
                // second reason alone, on the belief that the first was not true.
                _x params ["_pXc", "_pHw", "_pY"];
                if ((abs (_xC - _pXc) < (_hw + _pHw)) && {abs (_finalY - _pY) < _lineH}) then {
                    private _clear = _pY + _lineH;
                    if (_clear > _finalY) then {
                        _finalY = _clear;
                        _bumped = true;
                    };
                };
            } forEach _placed;
            _pass = _pass + 1;
        };
        _placed pushBack [_xC, _hw, _finalY];
        _rec set [5, _finalY - (_scr select 1)];
    } forEach _order;

    { _shifts set [_x select 6, _x select 5] } forEach _records;
    GVAR(tagShifts) = _shifts;
} else {
    private _shifts = GVAR(tagShifts);
    { _x set [5, _shifts getOrDefault [_x select 6, 0]] } forEach _records;
};

// ── Pass 3: draw ────────────────────────────────────────────────────────────
// The de-confliction shift is a screen-space UI-y offset converted to a world
// nudge along camera-up, applied to the base position so text and icons of one
// tag move together.
private _showFlags = GVAR(tagShowFlagIcon);
{
    _x params ["_scr", "_perMetre", "_posASL", "_alpha", "_entry", "_yShift"];
    private _near = _alpha == TAG_ALPHA_NEAR;
    _entry params [
        "_mainSep", "_rgbMain", "_tacticSep", "_rgbTactic", "_statusText", "_rgbStatus",
        "_flagsText", "_threatIcon", "_rgbThreat", "_threatHover",
        "_wMainSep", "_wTacticSep", "_wStatus", "_threatCenterUI", "_flagCenterUI",
        "", "", "_ammoFill", "_ammoCenterUI"
    ];

    // The distance fade is the only per-frame part of the colour, so build each
    // RGBA once here instead of re-concatenating inside every drawIcon3D below.
    private _colMain   = if (_near) then { _entry select 20 } else { _rgbMain + [_alpha] };
    private _colThreat = if (_near) then { _entry select 22 } else { _rgbThreat + [_alpha] };

    // UI-y per metre of camera-up: the horizontal scale times the frame's screen
    // aspect (CTX_ASPECT), which is the projection's fy/fx and so the same number
    // at every depth, pitch and zoom. This was a `worldToScreen` probe per tag,
    // gated on "does anything actually need it" to keep the common tag from
    // paying for one. Now it is a multiply, so there is nothing left to gate and
    // nothing left to skip — the gate cost more than the work does.
    private _discCenterUI = _entry select 23;
    private _coverCenterUI = _entry select 26;
    private _hasIcon = _discCenterUI >= 0 || {_coverCenterUI >= 0} || {_threatIcon != ""} || {_showFlags && (_flagsText != "")};
    private _perMetreUp = _perMetre * _aspect;

    private _dposASL = _posASL;
    if (_yShift != 0 && {abs _perMetreUp > 1e-6}) then {
        _dposASL = _posASL vectorAdd (_camUp vectorMultiply (_yShift / _perMetreUp));
    };
    private _scrX = _scr select 0;
    private _scrY = (_scr select 1) + _yShift;

    // Baseline of the right-side chain. The tag's anchor is where the text hangs
    // FROM (FUNC(drawTagLine) draws it on a zero-size icon, and drawIcon3D puts
    // text below its icon), so anything CENTRED on that anchor floats half a line
    // above the words — see ICON_BASELINE in script_component.hpp. One nudged
    // anchor for the whole chain, so the icons cannot drift apart from each
    // other; the bar takes the same offset inside FUNC(drawTagBar).
    private _rowASL = _dposASL;
    private _rowY   = _scrY;
    if (_hasIcon && {abs _perMetreUp > 1e-6}) then {
        private _drop = _size * ICON_BASELINE;
        _rowASL = _dposASL vectorAdd (_camUp vectorMultiply (_drop / _perMetreUp));
        _rowY   = _scrY + _drop;
    };

    // Main line, with the LAMBS tactic and the status word split off into their
    // own colours — shared with the vehicle tags so both families measure and
    // place them identically. The chunks are POSITIONAL (left, middle, right);
    // the infantry order is tactic, main line, status, and the vehicle tags put
    // their status in the middle slot instead.
    [
        _dposASL, _perMetre, _camRight, _tacticSep, _mainSep, _statusText,
        if (_near) then { _entry select 19 } else { _rgbTactic + [_alpha] }, _colMain,
        if (_near) then { _entry select 21 } else { _rgbStatus + [_alpha] }, _size,
        _wTacticSep, _wMainSep, _wStatus
    ] call FUNC(drawTagLine);

    // Icons ride the flush centre offsets measured at cache-build time (UI-x from
    // the unit centre), converted to world via _perMetre so each sits snug against
    // the text / its neighbour. Non-hover draws centre the icon on that point;
    // hover expands the detail away from the text.

    // Disciplined icon — flush to the right edge of the line, ahead of the threat
    // icon. Its tint is fixed, so only the fade band builds a colour.
    if (_discCenterUI >= 0) then {
        private _iconPos = ASLToAGL (_rowASL vectorAdd (_camRight vectorMultiply (_discCenterUI / _perMetre)));
        private _colDisc = if (_near) then { COL_DISCIPLINED_NEAR } else { COL_DISCIPLINED_RGB + [_alpha] };
        if ([_scrX + _discCenterUI, _rowY] distance2D _mouse < ICON_HOVER_RADIUS) then {
            drawIcon3D [_entry select 24, _colDisc, _iconPos, _iconDraw, _iconDraw, 0, _entry select 25, 2, _size, "RobotoCondensedBold", "right", false, 0, 0];
        } else {
            drawIcon3D [_entry select 24, _colDisc, _iconPos, _iconDraw, _iconDraw, 0, "", 2, _size, "RobotoCondensedBold", "center", false, 0, 0];
        };
    };

    // In Cover icon — past the Disciplined icon, ahead of the threat icon. Fixed
    // tint, like the Disciplined icon.
    if (_coverCenterUI >= 0) then {
        private _iconPos = ASLToAGL (_rowASL vectorAdd (_camRight vectorMultiply (_coverCenterUI / _perMetre)));
        private _colCover = if (_near) then { COL_COVER_NEAR } else { COL_COVER_RGB + [_alpha] };
        if ([_scrX + _coverCenterUI, _rowY] distance2D _mouse < ICON_HOVER_RADIUS) then {
            drawIcon3D [ICON_IN_COVER, _colCover, _iconPos, _iconDraw, _iconDraw, 0, LLSTRING(TagInCover), 2, _size, "RobotoCondensedBold", "right", false, 0, 0];
        } else {
            drawIcon3D [ICON_IN_COVER, _colCover, _iconPos, _iconDraw, _iconDraw, 0, "", 2, _size, "RobotoCondensedBold", "center", false, 0, 0];
        };
    };

    // Threat icon (danger/target) — flush past the Disciplined and In Cover icons,
    // else to the line.
    if (_threatIcon != "") then {
        private _iconPos = ASLToAGL (_rowASL vectorAdd (_camRight vectorMultiply (_threatCenterUI / _perMetre)));
        if ([_scrX + _threatCenterUI, _rowY] distance2D _mouse < ICON_HOVER_RADIUS) then {
            drawIcon3D [_threatIcon, _colThreat, _iconPos, _iconDraw, _iconDraw, 0, _threatHover, 2, _size, "RobotoCondensedBold", "right", false, 0, 0];
        } else {
            drawIcon3D [_threatIcon, _colThreat, _iconPos, _iconDraw, _iconDraw, 0, "", 2, _size, "RobotoCondensedBold", "center", false, 0, 0];
        };
    };

    // Flag-inventory icon — flush past the threat icon when both show, else flush
    // to the text. Hovering expands the full flag list. Drawn at the trimmed size
    // rather than the shared one because its sheet is cropped tighter than the
    // simpletask family's (FLAG_ICON_SCALE, script_component.hpp); the slot it is
    // centred in was measured off the matching FLAG_ICON_FOOT, so the ink — not
    // the sheet's margin — is what sits against the text.
    if (_showFlags && (_flagsText != "")) then {
        private _iconPos = ASLToAGL (_rowASL vectorAdd (_camRight vectorMultiply (_flagCenterUI / _perMetre)));
        private _flagDraw = _iconDraw * FLAG_ICON_SCALE;
        if ([_scrX + _flagCenterUI, _rowY] distance2D _mouse < ICON_HOVER_RADIUS) then {
            drawIcon3D [FLAG_ICON, COL_GOLD, _iconPos, _flagDraw, _flagDraw, 0, _flagsText, 2, _size, "RobotoCondensedBold", "right", false, 0, 0];
        } else {
            drawIcon3D [FLAG_ICON, _colMain, _iconPos, _flagDraw, _flagDraw, 0, "", 2, _size, "RobotoCondensedBold", "center", false, 0, 0];
        };
    };

    // Ammunition gauge — last in the right-side chain, so it sits past whichever
    // icons are showing. Shared with the vehicle tags (FUNC(drawTagBar)); no
    // hover, the fill IS the reading.
    if (_ammoFill >= 0) then {
        [
            _dposASL, _perMetre, _perMetreUp, _camRight, _camUp,
            _ammoCenterUI, _ammoFill, _size, _alpha
        ] call FUNC(drawTagBar);
    };
} forEach _records;
