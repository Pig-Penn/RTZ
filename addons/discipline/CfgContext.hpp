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
    };
};
