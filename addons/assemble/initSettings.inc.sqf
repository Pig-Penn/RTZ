// Grouped with related components in one CBA subcategory (see addons/main/stringtable.xml).
private _category = [ELSTRING(main,DisplayName), ELSTRING(main,CategoryFieldActions)];

[
    QGVAR(enabled), "CHECKBOX",
    [LSTRING(Enabled), LSTRING(Enabled_Description)],
    _category,
    true,
    false // Local
] call CBA_fnc_addSetting;

[
    QGVAR(instant), "CHECKBOX",
    [LSTRING(Instant), LSTRING(Instant_Description)],
    _category,
    false,
    true // Global
] call CBA_fnc_addSetting;
