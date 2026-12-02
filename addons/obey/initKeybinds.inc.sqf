private _keybindCategory = ELSTRING(main,DisplayName);

// The handler checks its own preconditions (Zeus open, search box not focused,
// setting on, a selection that resolves to AI squads) and returns false to pass
// the key through, so the bind is registered unconditionally.
[_keybindCategory, QGVAR(toggle), [LSTRING(Keybind), LSTRING(Keybind_Description)],
    {call FUNC(keybind)}, {}, [0x22, [true, false, false]]] call CBA_fnc_addKeybind; // Default: Shift + G
