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
$tests = Get-Content -Raw -Encoding utf8 -LiteralPath $testPath
$program = ($defines -join "`n") + "`nprivate _production = {`n$body`n};`n_production call {`n$tests`n};`n"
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
