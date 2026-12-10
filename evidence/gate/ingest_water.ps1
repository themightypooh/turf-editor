param(
    [Parameter(Mandatory = $true)][string]$Game,    # game folder (the one the normal ingest uses)
    [Parameter(Mandatory = $true)][string]$Sixng,   # sixng.exe
    [Parameter(Mandatory = $true)][string]$Out,     # folder for ingest.log
    [int]$Batch = 512,
    [int]$TimeoutMin = 60
)
# Re-pulls only the cached resources that hold pool, fountain or pond
# water (TURF_REFRESH_WATER=1), so their water planes reach the bake.
# Hard timeout; kills only the process tree it started.
$ErrorActionPreference = 'Continue'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$exe = Join-Path $repo 'tools\airport-map\target\release\turf-airport-map.exe'
if (-not (Test-Path $exe)) { "missing $exe : run cargo build --release in tools\airport-map first"; exit 1 }
New-Item -ItemType Directory -Force $Out | Out-Null
$env:TURF_REFRESH_WATER = '1'
$log = "$Out\ingest.log"
$sw = [Diagnostics.Stopwatch]::StartNew()
$p = Start-Process $exe -ArgumentList @('--map-3d', '--island', '--ingest-only', $Game, $Sixng, "$Batch") -WorkingDirectory $repo -PassThru -NoNewWindow -RedirectStandardOutput $log -RedirectStandardError "$log.err"
$h = $p.Handle
"pid=$($p.Id)"
if (-not $p.WaitForExit($TimeoutMin * 60 * 1000)) { taskkill /T /F /PID $p.Id | Out-Null; "HARD TIMEOUT after $TimeoutMin min" }
Remove-Item Env:\TURF_REFRESH_WATER
"exit=$($p.ExitCode) elapsed_s=$([math]::Round($sw.Elapsed.TotalSeconds, 1))"
Select-String -Path $log -Pattern 'island 3D|MAP-3D INGEST' | ForEach-Object Line
Get-Content "$log.err" -Tail 5
