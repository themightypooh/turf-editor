param([string]$Out = "C:/Users/themi/AIScratch/turf-editor/exe/build/TURF.exe")
# Release export with a hard timeout. Prints exit and any script errors.
$g = "C:\Users\themi\Godot\Godot_v4.7.2-stable_mono_win64\Godot_v4.7.2-stable_mono_win64_console.exe"
$log = "C:\Users\themi\AIScratch\turf-editor\export.log"
$p = Start-Process $g -ArgumentList '--headless','--path','C:\Users\themi\Projects\turf-editor','--export-release','"Windows Desktop"',$Out -RedirectStandardOutput $log -RedirectStandardError "$log.err" -PassThru -NoNewWindow
$h = $p.Handle
if (-not $p.WaitForExit(900000)) { Stop-Process -Id $p.Id -Force; "EXPORT TIMEOUT" }
"export exit=$($p.ExitCode) at $((Get-Item $Out).LastWriteTime)"
Select-String -Path $log, "$log.err" -Pattern 'SCRIPT ERROR|Parse Error|Failed' | Select-Object -First 10 | ForEach-Object Line
