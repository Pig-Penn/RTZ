<#
.SYNOPSIS
    Runs RTZ's in-engine multiplayer test: a local dedicated server plus 1 or 2 game
    clients on this PC, all loading the freshly built mod.

.DESCRIPTION
    1. Builds the mod (hemtt build) unless -NoBuild.
    2. Copies tools/tests/ingame/rtz_mptest.VR into Arma 3's MPMissions folder.
    3. Starts arma3server_x64.exe with a generated server.cfg that auto-loads the test
       mission, then starts the clients with -connect to it. Each process gets its own
       -profiles folder under the output directory, so each writes its own RPT.
    4. Waits for "RTZTEST DONE" from every machine (or the timeout), prints every
       RTZTEST line, stops the processes it started, and exits 0 only if nothing FAILed.

    Requires Steam running, BattlEye not forced, and CBA_A3 / ZEN / LAMBS subscribed on
    the Workshop. Uses a lot of RAM: three Arma processes in full mode.

.PARAMETER Clients
    1 = smoke (server + one player client; the client's own AI exercises the remote path).
    2 = full (server + one player client + one headless client). The headless client
        owns the enemy AI and a unit the player watches, so a third machine is in play.
        A second PLAYER client is not possible on one Steam account: Arma refuses the
        second session. The headless client runs from arma3server_x64.exe -client and
        needs no Steam login.

.PARAMETER Load
    Run the load test (tools/tests/ingame/rtz_loadtest.VR) instead of the checks: a few
    hundred AI spread over the machines, RTZ_perf on everywhere, the client in Zeus.
    Afterwards collect-perf.ps1 turns the RPTs into CSVs in the output folder.
    -Minutes sets the measured length.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/tests/run-ingame.ps1 -Load -Minutes 12

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/tests/run-ingame.ps1 -Clients 1
#>
param(
    [ValidateSet(1, 2)] [int] $Clients = 2,
    [int] $TimeoutSec = 600,
    [switch] $NoBuild,
    [switch] $KeepRunning,
    [string] $ArmaDir = "",
    [string] $WorkshopDir = "",
    [int] $Port = 2402,
    [switch] $Load,
    [ValidateSet(2, 3, 5, 10, 12, 15, 20, 30, 60)] [int] $Minutes = 12
)

$ErrorActionPreference = 'Stop'
if ($Load -and -not $PSBoundParameters.ContainsKey('TimeoutSec')) { $TimeoutSec = $Minutes * 60 + 600 }
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path

# ── Locate Arma and the Workshop mods ────────────────────────────────────────
if (-not $ArmaDir) {
    $steam = (Get-ItemProperty 'HKLM:\SOFTWARE\WOW6432Node\Valve\Steam' -ErrorAction SilentlyContinue).InstallPath
    if (-not $steam) { $steam = 'C:\Program Files (x86)\Steam' }
    $ArmaDir = Join-Path $steam 'steamapps\common\Arma 3'
    if (-not $WorkshopDir) { $WorkshopDir = Join-Path $steam 'steamapps\workshop\content\107410' }
}
$serverExe = Join-Path $ArmaDir 'arma3server_x64.exe'
$clientExe = Join-Path $ArmaDir 'arma3_x64.exe'
foreach ($p in $serverExe, $clientExe) { if (-not (Test-Path $p)) { throw "Not found: $p" } }
if (-not (Get-Process steam -ErrorAction SilentlyContinue)) { throw "Steam must be running." }
if (Get-Process arma3_x64, arma3server_x64 -ErrorAction SilentlyContinue) {
    throw "Arma 3 is already running; close it first so this run's processes are the only ones."
}

$workshopIds = @('450814997', '1779063631', '2434257231')   # CBA_A3, ZEN, LAMBS_Danger
$mods = foreach ($id in $workshopIds) {
    $d = Join-Path $WorkshopDir $id
    if (-not (Test-Path $d)) { throw "Workshop item $id not found at $d (subscribe to it)." }
    $d
}

# ── Build ────────────────────────────────────────────────────────────────────
if (-not $NoBuild) {
    Write-Host "Building RTZ (hemtt build)..."
    Push-Location $repo
    try { & hemtt build; if ($LASTEXITCODE -ne 0) { throw "hemtt build failed" } } finally { Pop-Location }
}
$rtzMod = Join-Path $repo '.hemttout\build'
if (-not (Test-Path (Join-Path $rtzMod 'addons'))) { throw "No build at $rtzMod; run without -NoBuild." }
$modArg = (@($mods) + $rtzMod) -join ';'

# ── Mission and output folders ───────────────────────────────────────────────
$missionName = if ($Load) { 'rtz_loadtest.VR' } else { 'rtz_mptest.VR' }
$missionSrc  = Join-Path $repo "tools\tests\ingame\$missionName"
$missionDst  = Join-Path $ArmaDir "MPMissions\$missionName"
if (Test-Path $missionDst) { Remove-Item $missionDst -Recurse -Force }
Copy-Item $missionSrc $missionDst -Recurse
if ($Load) {
    # The load mission reuses the test mission's slots and helpers.
    foreach ($f in 'mission.sqm', 'rtz_test_lib.sqf') {
        Copy-Item (Join-Path $repo "tools/tests/ingame/rtz_mptest.VR/$f") $missionDst
    }
}
$missionParams = "RTZT_Clients = $Clients;"
if ($Load) { $missionParams += " RTZT_Minutes = $Minutes;" }

$stamp = Get-Date -Format 'yyyyMMdd-HHmmss'
$out   = Join-Path $repo ".hemttout\ingame\$stamp"
New-Item -ItemType Directory -Force $out | Out-Null

$serverCfg = Join-Path $out 'server.cfg'
@"
hostname = "RTZ in-engine test";
logFile = "server_console.log";
password = "";
passwordAdmin = "rtztest";
maxPlayers = 4;
verifySignatures = 0;
BattlEye = 0;
kickDuplicate = 0;
persistent = 1;
disableVoN = 1;
allowedFilePatching = 2;
headlessClients[] = {"127.0.0.1"};
localClient[] = {"127.0.0.1"};
class Missions
{
    class RTZTest
    {
        template = "$missionName";
        difficulty = "Regular";
        class Params { $missionParams };
    };
};
"@ | Set-Content -Encoding ascii $serverCfg

# ── Launch ───────────────────────────────────────────────────────────────────
$procs = @()
function Start-Arma($exe, $name, [string[]] $extra) {
    $profileDir = Join-Path $out $name
    New-Item -ItemType Directory -Force $profileDir | Out-Null
    $argList = @("-profiles=`"$profileDir`"", "-name=$name", "-mod=`"$modArg`"", '-nosplash', '-skipIntro', '-noPause', '-noPauseAudio', '-world=empty') + $extra
    Write-Host "Starting $name"
    Start-Process -FilePath $exe -ArgumentList ($argList -join ' ') -WorkingDirectory $ArmaDir -PassThru
}

$procs += Start-Arma $serverExe 'server' @("-port=$Port", "-config=`"$serverCfg`"", '-autoInit')
Start-Sleep -Seconds 20
$names = @('server')
$procs += Start-Arma $clientExe 'client1' @("-connect=127.0.0.1", "-port=$Port", '-window', '-noSound')
$names += 'client1'
if ($Clients -eq 2) {
    Start-Sleep -Seconds 10
    $procs += Start-Arma $serverExe 'hc' @('-client', "-connect=127.0.0.1", "-port=$Port")
    $names += 'hc'
}

# ── Wait for every machine to report DONE ────────────────────────────────────
function Get-TestLines($name) {
    $rpt = Get-ChildItem (Join-Path $out $name) -Filter *.rpt -ErrorAction SilentlyContinue | Sort-Object LastWriteTime | Select-Object -Last 1
    if (-not $rpt) { return @() }
    Get-Content $rpt.FullName -ErrorAction SilentlyContinue | Where-Object { $_ -match 'RTZTEST' } | ForEach-Object { ($_ -replace '^.*?RTZTEST ', '') }
}

$deadline = (Get-Date).AddSeconds($TimeoutSec)
do {
    Start-Sleep -Seconds 5
    $doneCount = ($names | Where-Object { (Get-TestLines $_) -match '^DONE' }).Count
    $alive = ($procs | Where-Object { -not $_.HasExited }).Count
} while ($doneCount -lt $names.Count -and (Get-Date) -lt $deadline -and $alive -eq $procs.Count)

# ── Report ───────────────────────────────────────────────────────────────────
$failed = $false
foreach ($n in $names) {
    Write-Host "`n== $n =="
    $lines = Get-TestLines $n
    if (-not $lines) { Write-Host "  (no RTZTEST lines: did it load the mission? see $out\$n)"; $failed = $true }
    foreach ($l in $lines) { Write-Host "  $l"; if ($l -match '^FAIL') { $failed = $true } }
    if (-not ($lines -match '^DONE')) { Write-Host "  (never reported DONE)"; $failed = $true }
    $console = Join-Path $out "$n\server_console.log"
    if (Test-Path $console) {
        Get-Content $console | Where-Object { $_ -match 'connect|kick|ban|Steam|Player' } | Select-Object -Last 15 | ForEach-Object { Write-Host "  console: $_" }
    }
    $rpt = Get-ChildItem (Join-Path $out $n) -Filter *.rpt -ErrorAction SilentlyContinue | Select-Object -Last 1
    if ($rpt) {
        $errs = (Select-String -Path $rpt.FullName -Pattern 'Error in expression', 'Error position' -SimpleMatch).Count
        Write-Host "  script errors in RPT: $errs  ($($rpt.FullName))"
    }
}

if (-not $KeepRunning) {
    foreach ($p in $procs) { if (-not $p.HasExited) { Stop-Process -Id $p.Id -Force -ErrorAction SilentlyContinue } }
}
Remove-Item $missionDst -Recurse -Force -ErrorAction SilentlyContinue

if ($Load) {
    Write-Host "`n== performance ($out) =="
    & (Join-Path $PSScriptRoot 'collect-perf.ps1') -RunDir $out
}

if ($failed) { Write-Host "`nRESULT: FAIL"; exit 1 } else { Write-Host "`nRESULT: PASS"; exit 0 }
