// Client micro-benchmark, run once after the measured period: calls the real renderers
// and their building blocks in a tight loop, to show what the per-frame cost is made of
// and how it scales with the selection. One "RTZBENCH <item> usPerCall=.. calls=.."
// line per item.

// Times _args call _code for about a quarter second. Unscheduled (the caller wraps it
// in isNil), so the scheduler cannot slice the loop; diag_tickTime only resolves ~1 ms.
RTZL_bench = {
    params ["_name", "_args", "_code"];
    private _calls = 0;
    private _t0 = diag_tickTime;
    while { diag_tickTime - _t0 < 0.25 } do {
        for "_i" from 1 to 100 do { _args call _code };
        _calls = _calls + 100;
    };
    private _us = (diag_tickTime - _t0) * 1e6 / _calls;
    diag_log text format ["RTZBENCH %1 usPerCall=%2 calls=%3", _name, _us toFixed 2, _calls];
};

// The frame context rtz_core_fnc_frameLoop builds, for the current curator camera.
RTZL_ctx = {
    private _camPos    = positionCameraToWorld [0, 0, 0];
    private _camPosASL = AGLToASL _camPos;
    private _o = worldToScreen (positionCameraToWorld [0, 0, 50]);
    private _r = worldToScreen (positionCameraToWorld [1, 0, 50]);
    private _u = worldToScreen (positionCameraToWorld [0, 1, 50]);
    [
        _camPos,
        (AGLToASL positionCameraToWorld [1, 0, 0]) vectorDiff _camPosASL,
        (AGLToASL positionCameraToWorld [0, 1, 0]) vectorDiff _camPosASL,
        getMousePosition,
        CBA_missionTime,
        getObjectViewDistance select 0,
        ((_u select 1) - (_o select 1)) / ((_r select 0) - (_o select 0))
    ]
};

RTZL_benchAll = {
    isNil {
        private _ctx = call RTZL_ctx;
        _ctx params ["", "_camRight", "_camUp"];
        private _selUnits = +rtz_core_selUnits;
        // A unit the tag renderer will actually draw: alive, dismounted, with a packet.
        // The load mission churns groups, so the first selected id can be a man who was
        // replaced or mounted by now, and the same-tag test then skipped every copy.
        private _drawIdx = _selUnits findIf {
            private _u = objectFromNetId _x;
            alive _u && {isNull objectParent _u} && {_x in rtz_hud_unitData}
                && {(_ctx select 0) distance _u < rtz_hud_tagMaxDistance * 0.8}
        };
        private _drawId = _selUnits select (_drawIdx max 0);
        private _unit = objectFromNetId _drawId;
        format ["INFO bench sameTagUnit=%1 drawable=%2", _drawId, _drawIdx >= 0] call RTZT_log;
        private _head = [_unit] call rtz_hud_fnc_tagAnchor;
        private _headASL = AGLToASL _head;

        format ["INFO bench camDist=%1 viewDist=%2 tagMax=%3 chevronsVisible=%4",
            (_ctx select 0) distance _head, _ctx select 5, rtz_hud_tagMaxDistance,
            count rtz_spotting_spotChevronsVisible] call RTZT_log;
        format ["INFO bench spotChevrons=%1 spotGroups=%2 groupsVisible=%3 peekBuckets=%4",
            count rtz_spotting_spotChevrons, count rtz_spotting_spotGroups,
            count rtz_spotting_spotGroupsVisible, count rtz_spotting_spotChevronsPeek] call RTZT_log;

        ["emptyCall", [_ctx], {}] call RTZL_bench;

        // Whole renderers on the live selection. Tag text follows AI state, so these
        // vary between runs.
        {
            rtz_core_selUnits = _selUnits select [0, _x];
            [format ["unitTags_%1", _x], [_ctx], rtz_hud_fnc_drawUnitTags] call RTZL_bench;
        } forEach [6, 12, 24];

        // Controlled scaling: ONE unit's tag n times over. Identical content, and every
        // copy lands on the same spot, so the overlap pass is at its worst. Linear
        // cost points at the per-tag work, growth per tag with n at the overlap pass.
        // Three rounds show the spread.
        for "_round" from 1 to 3 do {
            {
                private _n = _x;
                private _ids = [];
                for "_i" from 1 to _n do { _ids pushBack _drawId };
                rtz_core_selUnits = _ids;
                [format ["unitTagsSame_%1", _n], [_ctx], rtz_hud_fnc_drawUnitTags] call RTZL_bench;
            } forEach [6, 12, 24, 48];
        };
        rtz_core_selUnits = _selUnits;
        ["vehicleTags_4", [_ctx], rtz_hud_fnc_drawVehicleTags] call RTZL_bench;
        ["spots", [_ctx], rtz_spotting_fnc_drawSpots] call RTZL_bench;
        // The same with the 0.2 s broad phase forced on every call: in a real frame it
        // runs about one frame in eight and walks EVERY spotted enemy, which is what the
        // plain figure above leaves out.
        ["spotsWithCull", [_ctx], { rtz_spotting_cullAt = -1; _this call rtz_spotting_fnc_drawSpots }] call RTZL_bench;
        ["supplyLines", [_ctx], rtz_supply_fnc_drawSupply] call RTZL_bench;

        // Building blocks of one tag.
        ["tagAnchor", [_unit], rtz_hud_fnc_tagAnchor] call RTZL_bench;
        // What a chevron's per-frame position read costs, against cheaper alternatives.
        ["headPos", _unit, { _this modelToWorldVisual (_this selectionPosition "Head") }] call RTZL_bench;
        ["selectionPosHead", _unit, { _this selectionPosition "Head" }] call RTZL_bench;
        ["modelToWorldVisual", _unit, { _this modelToWorldVisual [0, 0, 1.9] }] call RTZL_bench;
        ["eyePosAGL", _unit, { ASLToAGL (eyePos _this) }] call RTZL_bench;
        ["params6", [1, 2, 3, 4, 5, 6], { params ["_a", "_b", "_c", "_d", "_e", "_f"] }] call RTZL_bench;
        ["select3", [1, 2, 3, 4, 5, 6], { _this select 0; _this select 2; _this select 4 }] call RTZL_bench;
        ["objectFromNetId", _selUnits select 0, { objectFromNetId _this }] call RTZL_bench;
        ["worldToScreen", _head, { worldToScreen _this }] call RTZL_bench;
        private _col = [1, 1, 1, 0.8];
        ["drawTagLine_3seg", [_headASL, 0.01, _camRight, "ADVANCE | ", "COMBAT | ", "SUPPRESSED",
            _col, _col, _col, 0.03, 0.05, 0.05, 0.05], rtz_hud_fnc_drawTagLine] call RTZL_bench;
        ["drawTagLine_1seg", [_headASL, 0.01, _camRight, "", "COMBAT", "",
            _col, _col, _col, 0.03, 0, 0.05, 0], rtz_hud_fnc_drawTagLine] call RTZL_bench;
        ["drawTagBar", [_headASL, 0.01, 0.015, _camRight, _camUp, 0.05, 0.6, 0.03, 0.8],
            rtz_hud_fnc_drawTagBar] call RTZL_bench;
        ["drawIcon3D_text", [_head, _col], {
            params ["_pos", "_col"];
            drawIcon3D ["", _col, _pos, 0, 0, 0, "COMBAT", 2, 0.03, "RobotoCondensedBold", "center", false, 0, 0];
        }] call RTZL_bench;

        // Owner-side gather, per own unit (the first selected group is this client's).
        ["gatherUnitInfo", [_unit, _selUnits select 0, false, _selUnits select 0], rtz_hud_fnc_gatherUnitInfo] call RTZL_bench;
    };
};
