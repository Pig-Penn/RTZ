// Grouped with related components in one CBA subcategory (see addons/main/stringtable.xml).
private _category = [ELSTRING(main,DisplayName), ELSTRING(main,CategoryMovement)];

// GLOBAL: the order is planned on the curator's client and carried out wherever each
// unit is local, so every machine must agree whether the feature exists.
//
// Default ON. It changes nothing until a curator uses it, creates nothing, and is
// undone by any ordinary move order.
[
    QGVAR(enabled), "CHECKBOX",
    [LSTRING(Enabled), LSTRING(Enabled_Description)],
    _category,
    true,
    true // Global
] call CBA_fnc_addSetting;

// Read on the curator's client while planning. Wargame's own cap is 16.
[
    QGVAR(maxUnits), "SLIDER",
    [LSTRING(MaxUnits), LSTRING(MaxUnits_Description)],
    _category,
    [1, 32, 16, 0],
    true // Global
] call CBA_fnc_addSetting;

// Read where each unit is local, by FUNC(canRush). Default ON: getting into cover
// under fire, without stopping to trade shots first, is what the order is for.
[
    QGVAR(rush), "CHECKBOX",
    [LSTRING(Rush), LSTRING(Rush_Description)],
    _category,
    true,
    true // Global
] call CBA_fnc_addSetting;

// Read where each unit is local, by EFUNC(common,approach).
[
    QGVAR(timeout), "SLIDER",
    [LSTRING(Timeout), LSTRING(Timeout_Description)],
    _category,
    [10, 300, 60, 0],
    true // Global
] call CBA_fnc_addSetting;
