param(
    [Parameter(Mandatory = $true)]
    [string] $SqfVm
)

$ErrorActionPreference = 'Stop'
$projectRoot = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$sourcePath = Join-Path $projectRoot 'addons/path/functions/fnc_smoothTail.sqf'
$headerPath = Join-Path $projectRoot 'addons/path/script_component.hpp'
$testPath = Join-Path $projectRoot '.hemtt/missions/test.Altis/rtz_path_smoothing.sqf'

# Execute the production SQF body. Only its framework include and its one raycast are
# replaced; the array layouts are taken from the production header, not duplicated here.
$body = Get-Content -Raw -Encoding utf8 -LiteralPath $sourcePath
$body = [regex]::Replace($body, '(?m)^#include "script_component.hpp"\r?\n', '')
$header = Get-Content -Raw -Encoding utf8 -LiteralPath $headerPath
$names = [regex]::Matches($body, '\b(PATH|PROF)_[A-Z_]+\b') | ForEach-Object { $_.Value } | Sort-Object -Unique
$defines = foreach ($name in $names) {
    $value = [regex]::Match($header, "(?m)^#define $name\s+(\d+)").Groups[1].Value
    if (!$value) { throw "Cannot find $name in the production header." }
    "#define $name $value"
}
# SQF-VM has no world to cast rays in. The raycast answers from RTZ_testWall instead:
# clear unless a test raises it.
$raycast = '(?s)\(lineIntersectsSurfaces (\[.*?\n    \])\)'
if ([regex]::Matches($body, $raycast).Count -ne 1) { throw 'Expected exactly one raycast in the production body.' }
$body = [regex]::Replace($body, $raycast, '($1 call _rtzRaycast)')
$tests = Get-Content -Raw -Encoding utf8 -LiteralPath $testPath
$program = ($defines -join "`n") + "`nRTZ_testWall = false;`nprivate _rtzRaycast = {if (RTZ_testWall) then {[1]} else {[]}};`nprivate _production = {`n$body`n};`n_production call {`n$tests`n};`n"
$temporaryScript = Join-Path ([IO.Path]::GetTempPath()) ('rtz-path-smoothing-' + [guid]::NewGuid().ToString('N') + '.sqf')

try {
    [IO.File]::WriteAllText($temporaryScript, $program, (New-Object Text.UTF8Encoding($false)))
    $result = & $SqfVm --automated --suppress-welcome --no-work-print --no-execute-print --no-spawn-player --max-runtime 5000 --input-sqf $temporaryScript 2>&1
    $code = $LASTEXITCODE
    $result | Write-Output
    $log = $result -join "`n"
    if ($code -ne 0 -or $log -match '\[(ERR|FAT)\]' -or $log -notmatch 'RTZ path smoothing: \d+ cases passed') {
        throw "SQF-VM regression run failed (exit code $code)."
    }
} finally {
    Remove-Item -LiteralPath $temporaryScript -ErrorAction SilentlyContinue
}
