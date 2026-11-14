#requires -Version 7.0
<# Vixen OS - ask a running boot test (Test-Boot.ps1 -MonitorPort) for a screenshot (PPM file), and optionally send keys.
  .\Get-Screenshot.ps1 -Out C:\path\shot.ppm [-Keys 'ret','tab'] [-MonitorPort 4445] #>
param([Parameter(Mandatory)][string]$Out, [string[]]$Keys = @(), [int]$MonitorPort = 4445)
$c = [Net.Sockets.TcpClient]::new('127.0.0.1', $MonitorPort); $s = $c.GetStream()
$w = [IO.StreamWriter]::new($s); $w.AutoFlush = $true
function Send($t) { $w.WriteLine($t); Start-Sleep -Milliseconds 400 }
Start-Sleep -Milliseconds 400
foreach ($k in $Keys) { Send "sendkey $k" }
if ($Keys.Count) { Start-Sleep -Milliseconds 800 }
Send "screendump $($Out -replace '\\','/')"
Start-Sleep -Milliseconds 800
$c.Close()
(Get-Item $Out).Length
