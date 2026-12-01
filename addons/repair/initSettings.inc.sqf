// Grouped with related components in one CBA subcategory (see addons/main/stringtable.xml).
private _category = [ELSTRING(main,DisplayName), ELSTRING(main,CategoryFieldActions)];

[
    QGVAR(enabled), "CHECKBOX",
    [LSTRING(Enabled), LSTRING(Enabled_Description)],
    _category,
    false,
    true // Global
] call CBA_fnc_addSetting;

[
    QGVAR(repairTimeout), "SLIDER",
    [LSTRING(RepairTimeout), LSTRING(RepairTimeout_Description)],
    _category,
    [10, 600, 60, 0],
    true // Global
] call CBA_fnc_addSetting;

[
    QGVAR(repairDuration), "SLIDER",
    [LSTRING(RepairDuration), LSTRING(RepairDuration_Description)],
    _category,
    [1, 120, 20, 0],
    true // Global
] call CBA_fnc_addSetting;
