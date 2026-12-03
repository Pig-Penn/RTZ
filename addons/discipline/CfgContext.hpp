class zen_context_menu_actions {
    // RTZ_Control is declared in rtz_common (see its CfgZenContext.hpp).
    class RTZ_Control {
        // A state toggle over whole squads, so it sits with the other control
        // toggles. Condition, statement and modifier resolve the same set through
        // FUNC(collectUnits), and the modifier uses the toggle's any-off-wins rule,
        // so the label always predicts the click (same contract as rtz_control's
        // dismount toggle).
        class GVAR(toggle) {
            displayName = CSTRING(ActionOn);
            icon = ICON_DISCIPLINE;
            statement = QUOTE([ARR_2(_objects + [_hoveredEntity],_groups)] call FUNC(toggle));
            condition = QUOTE(GVAR(enabled) && {([ARR_2(_objects + [_hoveredEntity],_groups)] call FUNC(collectUnits)) isNotEqualTo []});
            modifierFunction = QUOTE([ARR_3(_this select 0,_objects + [_hoveredEntity],_groups)] call FUNC(actionModifier));
            priority = 5;
        };

        // Stances, directly under the toggle. Each turns Discipline on where it
        // is off, and its second click ends the stance but keeps Discipline (see
        // FUNC(stanceToggle)). Same one-set contract as the toggle above.
        class GVAR(holdGround) {
            displayName = CSTRING(ActionHold);
            icon = ICON_HOLD;
            statement = QUOTE([ARR_3(_objects + [_hoveredEntity],_groups,STANCE_HOLD)] call FUNC(stanceToggle));
            condition = QUOTE(GVAR(enabled) && {([ARR_2(_objects + [_hoveredEntity],_groups)] call FUNC(collectUnits)) isNotEqualTo []});
            modifierFunction = QUOTE([ARR_4(_this select 0,_objects + [_hoveredEntity],_groups,STANCE_HOLD)] call FUNC(stanceModifier));
            priority = 4.8;
        };
        class GVAR(defensive) {
            displayName = CSTRING(ActionDefensive);
            icon = ICON_DEFENSIVE;
            statement = QUOTE([ARR_3(_objects + [_hoveredEntity],_groups,STANCE_DEFENSIVE)] call FUNC(stanceToggle));
            condition = QUOTE(GVAR(enabled) && {([ARR_2(_objects + [_hoveredEntity],_groups)] call FUNC(collectUnits)) isNotEqualTo []});
            modifierFunction = QUOTE([ARR_4(_this select 0,_objects + [_hoveredEntity],_groups,STANCE_DEFENSIVE)] call FUNC(stanceModifier));
            priority = 4.6;
        };
    };
};
