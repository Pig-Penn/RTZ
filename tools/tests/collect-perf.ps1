<#
.SYNOPSIS
    Turns the RPTs of a load run (run-ingame.ps1 -Load) into CSVs and a summary.

.DESCRIPTION
    Reads "[RTZ perf]" report lines and the load mission's "RTZSTAT" lines from every
    machine's newest RPT under -RunDir, and writes there:
      perf.csv       one row per report line: machine, t, id, avg, max, n, counters
      stats.csv      one row per telemetry value: machine, t, key, value
      summary.csv    per machine and id over the steady state (t >= -WarmupSec):
                     ms per second of run (the ranking figure), mean and max ms,
                     calls/s, and first third against last third for growth
      telemetry.csv  per machine and key: mean/min/max and first/last third
      bench.csv      the client's end-of-run micro-benchmark, microseconds per call
    t is seconds since every machine had spawned, taken from the machine's latest
    RTZSTAT line; report lines before the first one are ignored.

.EXAMPLE
    powershell -NoProfile -ExecutionPolicy Bypass -File tools/tests/collect-perf.ps1 -RunDir .hemttout/ingame/20261130-120000
#>
param(
    [Parameter(Mandatory)] [string] $RunDir,
    [int] $WarmupSec = 90
)

$ErrorActionPreference = 'Stop'
$inv = [Globalization.CultureInfo]::InvariantCulture
$RunDir = (Resolve-Path $RunDir).Path

$perf  = New-Object System.Collections.Generic.List[object]
$stats = New-Object System.Collections.Generic.List[object]
$bench = New-Object System.Collections.Generic.List[object]
$last  = @{}   # machine -> newest telemetry t

foreach ($dir in Get-ChildItem $RunDir -Directory) {
    $machine = $dir.Name
    $rpt = Get-ChildItem $dir.FullName -Filter *.rpt | Sort-Object LastWriteTime | Select-Object -Last 1
    if (-not $rpt) { continue }
    $t = -1
    # Shared read: a process that was just stopped (or -KeepRunning) can still hold it.
    $stream = New-Object IO.FileStream($rpt.FullName, 'Open', 'Read', 'ReadWrite')
    $reader = New-Object IO.StreamReader($stream)
    while ($null -ne ($line = $reader.ReadLine())) {
        if ($line -match 'RTZBENCH (\S+) usPerCall=([\d.]+) calls=(\d+)') {
            $bench.Add([pscustomobject]@{ machine = $machine; item = $Matches[1]; usPerCall = [double]::Parse($Matches[2], $inv); calls = [int]$Matches[3] })
        }
        elseif ($line -match 'RTZSTAT (t=.*?)"?$') {
            $pairs = $Matches[1] -split ' '
            $t = [int]($pairs[0] -split '=')[1]
            $last[$machine] = $t
            foreach ($pair in $pairs) {
                $k, $v = $pair -split '=', 2
                if ($k -ne 't') { $stats.Add([pscustomobject]@{ machine = $machine; t = $t; key = $k; value = [double]::Parse($v, $inv) }) }
            }
        }
        elseif ($t -ge 0 -and $line -match '\[RTZ perf\] --- fps ([\d.]+) \(min ([\d.]+)\)') {
            $stats.Add([pscustomobject]@{ machine = $machine; t = $t; key = 'reportFps'; value = [double]::Parse($Matches[1], $inv) })
        }
        elseif ($t -ge 0 -and $line -match '\[RTZ perf\] (\S+) avg ([\d.]+)ms max ([\d.]+)ms n=(\d+)\s*(.*?)"?$') {
            $perf.Add([pscustomobject]@{
                machine  = $machine; t = $t; id = $Matches[1]
                avg      = [double]::Parse($Matches[2], $inv)
                max      = [double]::Parse($Matches[3], $inv)
                n        = [int]$Matches[4]
                counters = $Matches[5].Trim()
            })
        }
    }
    $reader.Dispose()
}

$perf  | Export-Csv (Join-Path $RunDir 'perf.csv') -NoTypeInformation
$stats | Export-Csv (Join-Path $RunDir 'stats.csv') -NoTypeInformation
if ($bench.Count) {
    $bench | Export-Csv (Join-Path $RunDir 'bench.csv') -NoTypeInformation
    Write-Host ($bench | Format-Table -AutoSize | Out-String -Width 120)
}
if ($perf.Count -eq 0) { Write-Host "No [RTZ perf] lines found under $RunDir"; return }

# Calls, mean ms per call, max, and ms spent per second of wall time over report rows.
function Measure-Rows($rows, [double] $seconds) {
    $calls = 0; $total = 0.0; $max = 0.0
    foreach ($r in $rows) { $calls += $r.n; $total += $r.avg * $r.n; if ($r.max -gt $max) { $max = $r.max } }
    $mean = 0.0; if ($calls) { $mean = $total / $calls }
    $sec = [Math]::Max($seconds, 1)
    [pscustomobject]@{ mean = $mean; max = $max; msPerSec = $total / $sec; callsPerSec = $calls / $sec }
}

$summary = foreach ($g in $perf | Where-Object { $_.t -ge $WarmupSec } | Group-Object machine, id) {
    $machine = $g.Group[0].machine
    $end   = $last[$machine]
    # A row tagged t covers the report window starting there, so the last one adds an
    # interval (PERF_REPORT_INTERVAL, 10 s) to the time covered.
    $span  = $end - $WarmupSec + 10
    $third = $span / 3
    $all   = Measure-Rows $g.Group $span
    $first = Measure-Rows @($g.Group | Where-Object { $_.t -lt $WarmupSec + $third }) $third
    $final = Measure-Rows @($g.Group | Where-Object { $_.t -ge $end + 10 - $third }) $third
    [pscustomobject]@{
        machine       = $machine
        id            = $g.Group[0].id
        msPerSec      = [Math]::Round($all.msPerSec, 3)
        meanMs        = [Math]::Round($all.mean, 3)
        maxMs         = [Math]::Round($all.max, 3)
        callsPerSec   = [Math]::Round($all.callsPerSec, 2)
        meanFirst     = [Math]::Round($first.mean, 3)
        meanLast      = [Math]::Round($final.mean, 3)
        msPerSecFirst = [Math]::Round($first.msPerSec, 3)
        msPerSecLast  = [Math]::Round($final.msPerSec, 3)
        counters      = ($g.Group | Select-Object -Last 1).counters
    }
}
$summary = $summary | Sort-Object machine, @{ Expression = 'msPerSec'; Descending = $true }
$summary | Export-Csv (Join-Path $RunDir 'summary.csv') -NoTypeInformation
Write-Host ($summary | Format-Table machine, id, msPerSec, meanMs, maxMs, callsPerSec, meanFirst, meanLast, counters -AutoSize | Out-String -Width 220)

$tele = foreach ($g in $stats | Where-Object { $_.t -ge $WarmupSec } | Group-Object machine, key) {
    $machine = $g.Group[0].machine
    $end = $last[$machine]; $third = ($end - $WarmupSec) / 3
    $m = $g.Group | Measure-Object value -Average -Minimum -Maximum
    [pscustomobject]@{
        machine = $machine; key = $g.Group[0].key
        mean  = [Math]::Round($m.Average, 1); min = $m.Minimum; max = $m.Maximum
        first = [Math]::Round(($g.Group | Where-Object { $_.t -lt $WarmupSec + $third } | Measure-Object value -Average).Average, 1)
        last  = [Math]::Round(($g.Group | Where-Object { $_.t -ge $end - $third } | Measure-Object value -Average).Average, 1)
    }
}
$tele = $tele | Sort-Object machine, key
$tele | Export-Csv (Join-Path $RunDir 'telemetry.csv') -NoTypeInformation
Write-Host "Telemetry, steady state:"
Write-Host ($tele | Format-Table -AutoSize | Out-String -Width 160)
