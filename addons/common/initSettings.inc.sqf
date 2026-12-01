// Grouped with related components in one CBA subcategory (see addons/main/stringtable.xml).
private _category = [ELSTRING(main,DisplayName), ELSTRING(main,CategoryZeusTools)];

[
    QGVAR(enableCleanContextMenu), "CHECKBOX",
    [LSTRING(CleanContextMenu), LSTRING(CleanContextMenu_Description)],
    _category,
    true,
    false // Local
] call CBA_fnc_addSetting;
