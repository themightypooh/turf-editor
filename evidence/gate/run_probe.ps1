param([string]$Probe, [string]$Out, [int]$TimeoutSec = 1500, [string]$Exe = "C:\Users\themi\AIScratch\turf-editor\exe\build\TURF.exe", [string[]]$Extra = @())
# Runs one probe in the packaged exe with a hard timeout; kills only the process it started.
New-Item -ItemType Directory -Force $Out | Out-Null
# Engine flags before '--': the probe window opens off screen, never over Po's desktop.
$argList = @('--position', '-10000,-10000', '--', '--turf-probe', $Probe, $Out) + $Extra + @('--turf-probe-timeout', "$($TimeoutSec - 30)")
$p = Start-Process $Exe -ArgumentList $argList -PassThru -RedirectStandardOutput "$Out\stdout.log" -RedirectStandardError "$Out\stderr.log"
$h = $p.Handle
if (-not $p.WaitForExit($TimeoutSec * 1000)) { Stop-Process -Id $p.Id -Force; "HARD TIMEOUT killed pid $($p.Id)" }
"exit=$($p.ExitCode)"
