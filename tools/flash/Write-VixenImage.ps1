#requires -Version 7.0
<#
Vixen OS - write an image to a removable drive and prove it arrived (run elevated).

THE DRIVE IS ERASED.

Safety gate (all must hold, otherwise nothing is opened):
  disk number given AND not 0 AND BusType = USB AND exact byte size matches AND
  not a boot/system disk AND not a protected size AND the erase phrase matches AND
  the image fits AND this exact drive size has a PASS from the media test.

After writing, the same range is read back unbuffered and compared byte for byte;
SHA-256 of the image and of what the drive returned are both recorded.

  .\Write-VixenImage.ps1 -Image C:\path\vixen.img -DiskNumber N -ExpectedBytes B -ConfirmErase FLASH-DISK-N-B
  .\Write-VixenImage.ps1 -Image ... -DiskNumber N -ExpectedBytes B -VerifyOnly     # read-only re-check
#>
[CmdletBinding()]
param(
    [Parameter(Mandatory)][string]$Image,
    [Parameter(Mandatory)][int]$DiskNumber,
    [Parameter(Mandatory)][long]$ExpectedBytes,
    [string]$ConfirmErase = '',
    [switch]$VerifyOnly,
    [string]$MediaTestLogDir = (Join-Path $PSScriptRoot '..\media-test\logs'),
    [string]$LogDir = (Join-Path $PSScriptRoot 'logs')
)
$ErrorActionPreference = 'Stop'
$ProtectedSizes = @(127999672320)
$ChunkBytes = 4MB
$MaxPlausibleMBps = 400

New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$runId = '{0:yyyyMMdd-HHmmss}-disk{1}' -f (Get-Date), $DiskNumber
$log = Join-Path $LogDir "$runId.log"
$statusFile = Join-Path $LogDir 'last-run.status'
function Log([string]$m) { $l = '{0:HH:mm:ss} {1}' -f (Get-Date), $m; Add-Content -Path $log -Value $l; Write-Host $l }
function SetStatus([string]$s) { Set-Content -Path $statusFile -Value "$runId $s" }
function Abort([string]$m) { Log "GATE FAILED: $m"; Log 'ABORTING - no disk was opened.'; SetStatus 'ABORTED'; exit 1 }

SetStatus 'STARTING'
Log "=== Vixen flash | image=$Image disk=$DiskNumber expected=$ExpectedBytes verifyOnly=$VerifyOnly ==="

# ------------------------------- safety gate -------------------------------
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Abort 'not running elevated' }
if ($DiskNumber -lt 1) { Abort "disk number $DiskNumber is not allowed (Disk 0 is never touched)" }
$d = Get-Disk -Number $DiskNumber -ErrorAction SilentlyContinue
if (-not $d) { Abort "disk $DiskNumber does not exist" }
if ($d.Number -eq 0) { Abort 'resolved to Disk 0' }
if ($d.BusType -ne 'USB') { Abort "BusType is $($d.BusType), not USB" }
if ($d.Size -ne $ExpectedBytes) { Abort "size is $($d.Size), expected $ExpectedBytes" }
if ($d.IsBoot -or $d.IsSystem) { Abort 'disk is a boot/system disk' }
if ($ProtectedSizes -contains $d.Size) { Abort "size $($d.Size) is on the protected list" }
if (-not (Test-Path $Image)) { Abort "image not found: $Image" }
$imgBytes = (Get-Item $Image).Length
if ($imgBytes -le 0 -or $imgBytes % 512 -ne 0) { Abort "image size $imgBytes is not a multiple of 512" }
if ($imgBytes -gt $d.Size) { Abort "image ($imgBytes) is larger than the drive ($($d.Size))" }
if (-not $VerifyOnly) {
    $phrase = "FLASH-DISK-$DiskNumber-$ExpectedBytes"
    if ($ConfirmErase -cne $phrase) { Abort "erase phrase missing or wrong (needs -ConfirmErase $phrase)" }
    # Building on untested media is forbidden: demand a full-coverage PASS for this drive size.
    $proof = Get-ChildItem (Join-Path $MediaTestLogDir '*.result.json') -ErrorAction SilentlyContinue | ForEach-Object {
        try { Get-Content $_ -Raw | ConvertFrom-Json } catch { }
    } | Where-Object { $_.Verdict -eq 'PASS' -and [long]$_.Bytes -eq $ExpectedBytes -and $_.Coverage -eq 'Full' -and $_.Verify } | Select-Object -Last 1
    if (-not $proof) { Abort "no full-coverage media-test PASS found for a $ExpectedBytes-byte drive" }
    Log "Media proof: run $($proof.RunId) PASS on '$($proof.Name)'"
}
Log "Gate PASSED: disk $($d.Number) '$($d.FriendlyName)' BusType=$($d.BusType) Size=$($d.Size); image $imgBytes bytes"

Add-Type -Path (Join-Path $PSScriptRoot '..\media-test\VixenMedia.Engine.cs')
Add-Type -Path (Join-Path $PSScriptRoot 'VixenFlash.Engine.cs')
$path = "\\.\PhysicalDrive$DiskNumber"
$t0 = Get-Date
$result = [ordered]@{ RunId = $runId; Disk = $d.Number; Name = $d.FriendlyName; DiskBytes = $d.Size; Image = $Image; ImageBytes = $imgBytes }
$reasons = [System.Collections.Generic.List[string]]::new()
$handles = @(); $crashed = $false

function RunPass([string]$name, [bool]$write) {
    $f = [Vixen.ImageFlasher]::new($Image, $path, $write, $ChunkBytes)
    [long]$bad = 0; $n = 0; $sw = [Diagnostics.Stopwatch]::StartNew()
    $total = [long][math]::Ceiling($imgBytes / $ChunkBytes)
    try {
        for ([long]$off = 0; $off -lt $imgBytes; $off += $ChunkBytes) {
            $e = if ($write) { $f.WriteAt($off) } else { $f.VerifyAt($off) }
            if ($e) { $bad++; if ($bad -le 30) { Log "  $name @ $off : $e" } }
            $n++
            if ($n % 64 -eq 0 -or $n -eq $total) {
                $done = if ($write) { $f.BytesWritten } else { $f.BytesRead }
                $mbps = ($done / 1MB) / [math]::Max($sw.Elapsed.TotalSeconds, 0.001)
                Log ("  {0} {1:N1}%  {2:N1} MB/s  bad={3}" -f $name, (100 * $n / $total), $mbps, $bad)
                SetStatus ("RUNNING {0} {1:N1}% bad={2}" -f $name, (100 * $n / $total), $bad)
            }
        }
        $o = [ordered]@{ Bad = $bad; Seconds = [math]::Round($sw.Elapsed.TotalSeconds, 1) }
        if ($write) { $o.FlushOk = $f.Flush(); $o.Bytes = $f.BytesWritten }
        else { $o.Bytes = $f.BytesRead; $o.ImageSha256 = $f.FinishImageSha256(); $o.DeviceSha256 = $f.FinishDeviceSha256() }
        $o.MBps = [math]::Round(($o.Bytes / 1MB) / [math]::Max($sw.Elapsed.TotalSeconds, 0.001), 2)
        [pscustomobject]$o
    } finally { $f.Dispose() }
}

try {
    if (-not $VerifyOnly) {
        foreach ($p in @(Get-Partition -DiskNumber $DiskNumber -ErrorAction SilentlyContinue)) {
            foreach ($ap in @($p.AccessPaths | Where-Object { $_ -like '\\?\Volume*' })) {
                $vp = $ap.TrimEnd('\')
                try { $handles += [Vixen.MediaEngine]::LockAndDismount($vp, $false); Log "Locked + dismounted $ap" }
                catch { $handles += [Vixen.MediaEngine]::LockAndDismount($vp, $true); Log "Lock refused, FORCE-dismounted $ap" }
            }
        }
        Log '----- WRITE -----'
        $w = RunPass 'write' $true; $result.Write = $w
        Log ("Write: {0:N0} bytes confirmed in {1}s ({2} MB/s), failed chunks {3}, flush ok {4}" -f $w.Bytes, $w.Seconds, $w.MBps, $w.Bad, $w.FlushOk)
        if ($w.Bad -gt 0) { $reasons.Add("write failures: $($w.Bad)") }
        if ($w.Bytes -ne $imgBytes) { $reasons.Add("bytes written $($w.Bytes) != image $imgBytes") }
        if ($w.MBps -gt $MaxPlausibleMBps) { $reasons.Add("implausible write speed $($w.MBps) MB/s") }
    }
    Log '----- READ-BACK COMPARE -----'
    $v = RunPass 'verify' $false; $result.Verify = $v
    Log ("Verify: {0:N0} bytes read in {1}s ({2} MB/s), mismatching chunks {3}" -f $v.Bytes, $v.Seconds, $v.MBps, $v.Bad)
    Log "  image  sha256 $($v.ImageSha256)"
    Log "  device sha256 $($v.DeviceSha256)"
    if ($v.Bad -gt 0) { $reasons.Add("mismatching chunks: $($v.Bad)") }
    if ($v.Bytes -ne $imgBytes) { $reasons.Add("bytes read $($v.Bytes) != image $imgBytes") }
    if ($v.ImageSha256 -ne $v.DeviceSha256) { $reasons.Add('sha256 of drive differs from image') }
    if ($v.MBps -gt $MaxPlausibleMBps) { $reasons.Add("implausible read speed $($v.MBps) MB/s") }
} catch {
    Log "EXCEPTION: $($_.Exception.Message)"; $reasons.Add("exception: $($_.Exception.Message)"); $crashed = $true
} finally {
    foreach ($h in $handles) { try { $h.Dispose() } catch {} }
}

$events = try {
    @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'disk'; Id = 153, 154; StartTime = $t0 } -ErrorAction Stop).Count
} catch { if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { 0 } else { -1 } }
$result.DiskEvents153_154 = $events
if ($events -gt 0) { $reasons.Add("Windows disk events 153/154 during the run: $events") }

$verdict = if ($reasons.Count -eq 0) { 'PASS' } elseif ($crashed) { 'ERROR' } else { 'FAIL' }
$result.Verdict = $verdict; $result.Reasons = $reasons
$result | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $LogDir "$runId.result.json")
Log '=========================== RESULT ==========================='
foreach ($r in $reasons) { Log "  - $r" }
Log "FLASH_VERDICT=$verdict"
SetStatus "DONE $verdict"
if ($verdict -eq 'PASS') { exit 0 } elseif ($verdict -eq 'FAIL') { exit 2 } else { exit 4 }
