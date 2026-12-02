// Grouped with related components in one CBA subcategory (see addons/main/stringtable.xml).
private _category = [ELSTRING(main,DisplayName), ELSTRING(main,CategoryZeusTools)];

// Read live by the curator client: the context action's condition and the
// keybind both test it at use time. Nothing installs itself behind it (see
// XEH_postInit), so flipping it mid-mission needs no restart. On by default —
// the per-squad toggle is already the opt-in, and servers run at defaults.
[
    QGVAR(enabled), "CHECKBOX",
    [LSTRING(Enabled), LSTRING(Enabled_Description)],
    _category,
    true,
    true
] call CBA_fnc_addSetting;
