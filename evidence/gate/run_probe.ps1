param([string]$Probe, [string]$Out, [int]$TimeoutSec = 1500, [string]$Exe = "C:\Users\themi\AIScratch\turf-editor\exe\build\TURF.exe", [string[]]$Extra = @())
# Runs one probe in the packaged exe with a hard timeout; kills only the process it started.
New-Item -ItemType Directory -Force $Out | Out-Null
$argList = @('--', '--turf-probe', $Probe, $Out) + $Extra + @('--turf-probe-timeout', "$($TimeoutSec - 30)")
$p = Start-Process $Exe -ArgumentList $argList -PassThru -RedirectStandardOutput "$Out\stdout.log" -RedirectStandardError "$Out\stderr.log"
$h = $p.Handle
if (-not $p.WaitForExit($TimeoutSec * 1000)) { Stop-Process -Id $p.Id -Force; "HARD TIMEOUT killed pid $($p.Id)" }
"exit=$($p.ExitCode)"
