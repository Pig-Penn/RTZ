param(
    [Parameter(Mandatory = $true)]
    [string] $SqfVm
)

$ErrorActionPreference = 'Stop'
$projectRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$sourcePath = Join-Path $projectRoot 'addons/cover/functions/fnc_assignSlots.sqf'
$headerPath = Join-Path $projectRoot 'addons/cover/script_component.hpp'
$testPath = Join-Path $projectRoot '.hemtt/missions/test.Altis/rtz_cover_slots.sqf'

# Execute the production SQF body. Only its framework include is replaced; the slot
# layout indices are taken from the production header, not duplicated in the tests.
$body = Get-Content -Raw -Encoding utf8 -LiteralPath $sourcePath
$body = [regex]::Replace($body, '(?m)^#include "script_component.hpp"\r?\n', '')
$header = Get-Content -Raw -Encoding utf8 -LiteralPath $headerPath
$defines = foreach ($name in 'SLOT_POS', 'SLOT_DIR') {
    $value = [regex]::Match($header, "(?m)^#define $name\s+(\d+)").Groups[1].Value
    if (!$value) { throw "Cannot find $name in the production header." }
    "#define $name $value"
}
# SQF-VM (v2026.04.03) leaves an array of arrays unsorted, where Arma orders it by
# the first element, then the next. Each `_x sort true;` in the production body is
# routed through an ascending insertion sort with Arma's element-by-element order.
# Only the sort is replaced; the pairing logic under test is untouched.
$sortCount = ([regex]::Matches($body, '(?m)^(\s*)(_\w+) sort true;')).Count
if ($sortCount -eq 0) { throw 'No `sort true` found in the production body; drop the polyfill.' }
$body = [regex]::Replace($body, '(?m)^(\s*)(_\w+) sort true;', '$1$2 = $2 call _rtzSortAsc;')
$polyfill = @'
private _rtzSortAsc = {
    private _out = +_this;
    // Element by element: the first unequal pair decides. Equal keys keep their
    // order, which is all the [key, index] arrays here ever need.
    private _before = {
        params ["_a", "_b"];
        // A while loop with an explicit stop rather than exitWith inside a loop
        // (Gotchas §2): a later element must never overwrite the deciding one.
        private _result = false;
        private _k = 0;
        private _n = count _a;
        while {_k < _n} do {
            private _p = _a select _k;
            private _q = _b select _k;
            if (_p != _q) then {
                _result = _p < _q;
                _k = _n;
            } else {
                _k = _k + 1;
            };
        };
        _result
    };
    for "_i" from 1 to (count _out) - 1 do {
        private _item = _out select _i;
        private _j = _i - 1;
        while {_j >= 0 && {[_item, _out select _j] call _before}} do {
            _out set [_j + 1, _out select _j];
            _j = _j - 1;
        };
        _out set [_j + 1, _item];
    };
    _out
};
'@
$tests = Get-Content -Raw -Encoding utf8 -LiteralPath $testPath
$program = ($defines -join "`n") + "`n$polyfill`nprivate _production = {`n$body`n};`n_production call {`n$tests`n};`n"
$temporaryScript = Join-Path ([IO.Path]::GetTempPath()) ('rtz-cover-slots-' + [guid]::NewGuid().ToString('N') + '.sqf')

try {
    [IO.File]::WriteAllText($temporaryScript, $program, (New-Object Text.UTF8Encoding($false)))
    $result = & $SqfVm --automated --suppress-welcome --no-work-print --no-execute-print --no-spawn-player --max-runtime 5000 --input-sqf $temporaryScript 2>&1
    $code = $LASTEXITCODE
    $result | Write-Output
    $log = $result -join "`n"
    if ($code -ne 0 -or $log -match '\[(ERR|FAT)\]' -or $log -notmatch 'RTZ cover slots: \d+ cases passed') {
        throw "SQF-VM regression run failed (exit code $code)."
    }
} finally {
    Remove-Item -LiteralPath $temporaryScript -ErrorAction SilentlyContinue
}
