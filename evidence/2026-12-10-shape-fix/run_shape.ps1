param([string]$Exe, [string]$Out, [int]$TimeoutSec = 600)
# Hard timeout; kills only the pid started here.
New-Item -ItemType Directory -Force $Out | Out-Null
$probe = 'C:\Users\themi\AIScratch\turf-editor\shape-fix\shape_probe.gd'
$argList = @('--resolution','1280x880','--max-fps','120','--disable-vsync','--','--turf-probe',$probe,$Out,'--turf-probe-timeout',"$($TimeoutSec - 20)")
$p = Start-Process $Exe -ArgumentList $argList -PassThru -WindowStyle Hidden -RedirectStandardOutput "$Out\stdout.log" -RedirectStandardError "$Out\stderr.log"
$h = $p.Handle
"started pid=$($p.Id)"
if (-not $p.WaitForExit($TimeoutSec * 1000)) { Stop-Process -Id $p.Id -Force; "HARD TIMEOUT killed pid $($p.Id)" }
"exit=$($p.ExitCode)"
Get-Content "$Out\stdout.log" | Select-String -Pattern 'SHOT|DONE|ERROR|not ready' | Select-Object -Last 20
Get-Content "$Out\stderr.log" | Select-String -Pattern 'ERROR|SCRIPT' | Select-Object -First 8
