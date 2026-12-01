// Grouped with related components in one CBA subcategory (see addons/main/stringtable.xml).
private _category = [ELSTRING(main,DisplayName), ELSTRING(main,CategoryMovement)];

[
    QGVAR(heliHeightStep), "SLIDER",
    [LSTRING(HeliHeightStep), LSTRING(HeliHeightStep_Description)],
    _category,
    [1, 10, 5, 0],
    false // Local
] call CBA_fnc_addSetting;
