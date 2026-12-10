param(
    [Parameter(Mandatory = $true)][string]$Out,        # folder that gets map3d\island\ and bake.log
    [Parameter(Mandatory = $true)][string[]]$Region,   # one or more "west,south,east,north" in game metres
    [int]$TimeoutMin = 60
)
# Small patch bake with the repo's own release baker and a hard timeout.
# Never a full island bake: at least one -Region is required.
# Kills only the process tree it started. Prints exit, wall time and the
# bake's summary lines (sky shells, ISLAND NODES / GATES / BAKE).
$ErrorActionPreference = 'Continue'
$repo = (Resolve-Path (Join-Path $PSScriptRoot '..\..')).Path
$exe = Join-Path $repo 'tools\airport-map\target\release\turf-airport-map.exe'
if (-not (Test-Path $exe)) { "missing $exe : run cargo build --release in tools\airport-map first"; exit 1 }
if ($Region.Count -eq 0) { "refusing: no -Region (full bakes need Po's go)"; exit 1 }
New-Item -ItemType Directory -Force "$Out\map3d\island" | Out-Null
$env:TURF_MAP3D_OUT = "$Out\map3d\island"
$log = "$Out\bake.log"
$argList = @('--map-3d', '--island', '--tree')
foreach ($r in $Region) { $argList += @('--region', $r) }
$sw = [Diagnostics.Stopwatch]::StartNew()
$p = Start-Process $exe -ArgumentList $argList -WorkingDirectory $repo -PassThru -NoNewWindow -RedirectStandardOutput $log -RedirectStandardError "$log.err"
$h = $p.Handle
"pid=$($p.Id) regions=$($Region -join ' | ')"
if (-not $p.WaitForExit($TimeoutMin * 60 * 1000)) { taskkill /T /F /PID $p.Id | Out-Null; "HARD TIMEOUT after $TimeoutMin min" }
"exit=$($p.ExitCode) elapsed_s=$([math]::Round($sw.Elapsed.TotalSeconds, 1))"
Select-String -Path $log -Pattern 'sky shells|ISLAND NODES|ISLAND GATES|ISLAND BAKE|error' | ForEach-Object Line
Get-Content "$log.err" -Tail 5
