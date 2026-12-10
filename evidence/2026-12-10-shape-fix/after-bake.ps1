$ErrorActionPreference='Continue'
$P='C:\Users\themi\AIScratch\turf-editor\shape-fix\after'
$env:TURF_MAP3D_OUT="$P\map3d\island"
$log="$P\bake.log"
$sw=[Diagnostics.Stopwatch]::StartNew()
$p=Start-Process "$P\bin\turf-airport-map.exe" -ArgumentList '--map-3d','--island','--tree','--region','-700,-950,0,-100' -WorkingDirectory 'C:\Users\themi\Projects\turf-editor' -PassThru -NoNewWindow -RedirectStandardOutput $log -RedirectStandardError "$log.err"
$h=$p.Handle
"pid=$($p.Id)"
if (-not $p.WaitForExit(90*60*1000)) { taskkill /T /F /PID $p.Id | Out-Null; "HARD TIMEOUT" }
"exit=$($p.ExitCode) elapsed_s=$([math]::Round($sw.Elapsed.TotalSeconds,1))"
Get-Content $log -Tail 12
