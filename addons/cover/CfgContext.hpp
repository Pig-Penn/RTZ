class zen_context_menu_actions {
    class GVAR(takeCover) {
        displayName = CSTRING(ActionTakeCover);
        icon = ICON_COVER;
        statement = QUOTE([ARR_2(_position,_objects)] call FUNC(beginAiming));
        condition = QUOTE([ARR_2(_position,_objects)] call FUNC(canTakeCover));
        priority = 79;
    };
};
