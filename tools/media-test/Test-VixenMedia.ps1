#requires -Version 7.0
<#
Vixen OS - removable media test (run from an elevated PowerShell 7).

Why it exists: a card reader once corrupted 8-32% of all writes while every tool
reported success. Nothing gets built on a drive until this test passes on it.

What it does
  Write  : fills the drive with data that is unique per 4 MiB chunk.
  Verify : reads every chunk back, unbuffered, and compares byte for byte.
  PASS needs ALL of: no write errors, no mismatches, bytes confirmed by the OS equal
  to bytes planned (both passes), no disk events 153/154 in the Windows log during
  the run, and a physically plausible speed.

THE WRITE PHASE ERASES THE WHOLE DRIVE.

Safety gate (all must hold, otherwise nothing is opened):
  disk number given AND not 0 AND BusType = USB AND exact byte size matches
  AND not a boot/system disk AND not a protected size AND the erase phrase matches.

Usage
  .\Test-VixenMedia.ps1                                   # list USB disks, read-only
  .\Test-VixenMedia.ps1 -Phase Both -DiskNumber N -ExpectedBytes B -ConfirmErase ERASE-DISK-N-B
  .\Test-VixenMedia.ps1 -Phase Verify -DiskNumber N -ExpectedBytes B -PlanFile logs\<run>.plan.json
      # cold re-check: unplug the drive, plug it back, verify again without writing

  -Coverage Full (default) tests every byte. -Coverage Sampled tests -Regions spread
  evenly (64 MiB each); faster, weaker, and it does not prove the capacity is real.
#>
[CmdletBinding()]
param(
    [ValidateSet('List', 'Write', 'Verify', 'Both')][string]$Phase = 'List',
    [int]$DiskNumber = -1,
    [long]$ExpectedBytes = 0,
    [ValidateSet('Full', 'Sampled')][string]$Coverage = 'Full',
    [ValidateRange(2, 4096)][int]$Regions = 48,
    [string]$ConfirmErase = '',
    [string]$PlanFile = '',
    [string]$LogDir = (Join-Path $PSScriptRoot 'logs')
)
$ErrorActionPreference = 'Stop'

# Drives that must never be written by this project (exact byte sizes).
$ProtectedSizes = @(127999672320)
$ChunkBytes = 4MB
$RegionChunks = 16          # Sampled mode: 16 x 4 MiB = 64 MiB per region
$MaxPlausibleMBps = 400       # faster than this over USB means the tool is lying
$MaxLoggedErrors = 50

if ($Phase -eq 'List') {
    $usb = @(Get-Disk | Where-Object BusType -eq 'USB')
    if ($usb.Count -eq 0) { 'No USB disks found.'; exit 0 }
    $usb | ForEach-Object {
        [pscustomobject]@{
            Number = $_.Number; Name = $_.FriendlyName; Bus = $_.BusType; Bytes = $_.Size
            GiB = [math]::Round($_.Size / 1GB, 2); Style = $_.PartitionStyle
            Protected = ($ProtectedSizes -contains $_.Size)
        }
    } | Format-Table -AutoSize
    exit 0
}

New-Item -ItemType Directory -Force -Path $LogDir | Out-Null
$runId = '{0:yyyyMMdd-HHmmss}-disk{1}' -f (Get-Date), $DiskNumber
$log = Join-Path $LogDir "$runId.log"
$statusFile = Join-Path $LogDir 'last-run.status'
function Log([string]$m) { $l = '{0:HH:mm:ss} {1}' -f (Get-Date), $m; Add-Content -Path $log -Value $l; Write-Host $l }
function SetStatus([string]$s) { Set-Content -Path $statusFile -Value "$runId $s" }
function Abort([string]$m) { Log "GATE FAILED: $m"; Log 'ABORTING - no disk was opened.'; SetStatus 'ABORTED'; exit 1 }

SetStatus 'STARTING'
Log "=== Vixen media test | phase=$Phase coverage=$Coverage disk=$DiskNumber expected=$ExpectedBytes ==="

# ------------------------------- safety gate -------------------------------
$isAdmin = ([Security.Principal.WindowsPrincipal][Security.Principal.WindowsIdentity]::GetCurrent()).IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)
if (-not $isAdmin) { Abort 'not running elevated' }
if ($DiskNumber -lt 1) { Abort "disk number $DiskNumber is not allowed (Disk 0 is never touched)" }
if ($ExpectedBytes -le 0) { Abort 'ExpectedBytes is required' }
$d = Get-Disk -Number $DiskNumber -ErrorAction SilentlyContinue
if (-not $d) { Abort "disk $DiskNumber does not exist" }
if ($d.Number -eq 0) { Abort 'resolved to Disk 0' }
if ($d.BusType -ne 'USB') { Abort "BusType is $($d.BusType), not USB" }
if ($d.Size -ne $ExpectedBytes) { Abort "size is $($d.Size), expected $ExpectedBytes" }
if ($d.IsBoot -or $d.IsSystem) { Abort 'disk is a boot/system disk' }
if ($ProtectedSizes -contains $d.Size) { Abort "size $($d.Size) is on the protected list" }
$sector = [int]$d.LogicalSectorSize
if ($sector -le 0 -or $ChunkBytes % $sector -ne 0) { Abort "unsupported sector size $sector" }

$doWrite = $Phase -in 'Write', 'Both'
$doVerify = $Phase -in 'Verify', 'Both'
if ($doWrite) {
    $phrase = "ERASE-DISK-$DiskNumber-$ExpectedBytes"
    if ($ConfirmErase -cne $phrase) { Abort "erase phrase missing or wrong (needs -ConfirmErase $phrase)" }
    $nonce = [BitConverter]::ToUInt64([Security.Cryptography.RandomNumberGenerator]::GetBytes(8), 0)
} else {
    if (-not $PlanFile -or -not (Test-Path $PlanFile)) { Abort 'Verify needs -PlanFile from the write run' }
    $plan = Get-Content $PlanFile -Raw | ConvertFrom-Json
    if ([long]$plan.Bytes -ne $ExpectedBytes) { Abort "plan was made for $($plan.Bytes) bytes" }
    $nonce = [Convert]::ToUInt64($plan.Nonce, 16)
    $Coverage = $plan.Coverage; $Regions = [int]$plan.Regions
}
Log "Gate PASSED: disk $($d.Number) '$($d.FriendlyName)' BusType=$($d.BusType) Size=$($d.Size) sector=$sector"

# -------------------------------- geometry ---------------------------------
$fullChunks = [long][math]::Floor($d.Size / $ChunkBytes)
$tail = [int]($d.Size % $ChunkBytes)
$tailTested = ($tail -gt 0 -and $tail % $sector -eq 0)
$totalChunks = $fullChunks + [int]$tailTested
$untestedTail = if ($tail -gt 0 -and -not $tailTested) { $tail } else { 0 }
function ChunkLen([long]$i) { if ($i -lt $fullChunks) { $ChunkBytes } else { $tail } }

$chunks = [System.Collections.Generic.List[long]]::new()
if ($Coverage -eq 'Full' -or $totalChunks -le [long]$Regions * $RegionChunks) {
    $Coverage = 'Full'
    for ([long]$i = 0; $i -lt $totalChunks; $i++) { $chunks.Add($i) }
} else {
    $lastStart = $totalChunks - $RegionChunks
    for ($r = 0; $r -lt $Regions; $r++) {
        $start = [long][math]::Floor($lastStart * $r / ($Regions - 1))
        for ($c = 0; $c -lt $RegionChunks; $c++) { $chunks.Add($start + $c) }
    }
}
[long]$planned = 0; foreach ($i in $chunks) { $planned += (ChunkLen $i) }
Log ("Plan: {0} chunks, {1:N0} bytes ({2:N1} GiB) of {3:N0}; untested tail bytes: {4}" -f $chunks.Count, $planned, ($planned / 1GB), $d.Size, $untestedTail)

Add-Type -Path (Join-Path $PSScriptRoot 'VixenMedia.Engine.cs')
$path = "\\.\PhysicalDrive$DiskNumber"
$t0 = Get-Date
$result = [ordered]@{
    RunId = $runId; Disk = $d.Number; Name = $d.FriendlyName; Bytes = $d.Size; Phase = $Phase; Coverage = $Coverage
    Regions = $Regions; Chunks = $chunks.Count; PlannedBytes = $planned; UntestedTailBytes = $untestedTail
    Nonce = ('{0:X16}' -f $nonce)
}

function RunPass([string]$name, [bool]$writable) {
    $eng = [Vixen.MediaEngine]::new($path, $writable, $ChunkBytes, $nonce)
    $errors = [System.Collections.Generic.List[string]]::new()
    [long]$bad = 0; $n = 0; $sw = [Diagnostics.Stopwatch]::StartNew()
    try {
        foreach ($i in $chunks) {
            $len = ChunkLen $i
            $e = if ($writable) { $eng.WriteChunk($i, $i * $ChunkBytes, $len) } else { $eng.VerifyChunk($i, $i * $ChunkBytes, $len) }
            if ($e) { $bad++; if ($errors.Count -lt $MaxLoggedErrors) { $errors.Add("chunk $i @ $($i * 4) MiB: $e"); Log "  $name chunk $i @ $($i * 4) MiB: $e" } }
            $n++
            if ($n % 128 -eq 0 -or $n -eq $chunks.Count) {
                $doneBytes = if ($writable) { $eng.BytesWritten } else { $eng.BytesRead }
                $mbps = ($doneBytes / 1MB) / [math]::Max($sw.Elapsed.TotalSeconds, 0.001)
                Log ("  {0} {1}/{2} chunks  {3:N1}%  {4:N1} MB/s  bad={5}" -f $name, $n, $chunks.Count, (100 * $n / $chunks.Count), $mbps, $bad)
                SetStatus ("RUNNING {0} {1:N1}% bad={2}" -f $name, (100 * $n / $chunks.Count), $bad)
            }
        }
        $flushOk = if ($writable) { $eng.Flush() } else { $true }
        $bytes = if ($writable) { $eng.BytesWritten } else { $eng.BytesRead }
    } finally { $eng.Dispose() }
    $sw.Stop()
    [pscustomobject]@{ Bad = $bad; Errors = $errors; Bytes = $bytes; Seconds = [math]::Round($sw.Elapsed.TotalSeconds, 1)
        MBps = [math]::Round(($bytes / 1MB) / [math]::Max($sw.Elapsed.TotalSeconds, 0.001), 2); FlushOk = $flushOk }
}

$handles = @()
$crashed = $false
$reasons = [System.Collections.Generic.List[string]]::new()
try {
    if ($doWrite) {
        foreach ($p in @(Get-Partition -DiskNumber $DiskNumber -ErrorAction SilentlyContinue)) {
            foreach ($ap in @($p.AccessPaths | Where-Object { $_ -like '\\?\Volume*' })) {
                $vp = $ap.TrimEnd('\')
                try { $handles += [Vixen.MediaEngine]::LockAndDismount($vp, $false); Log "Locked + dismounted $ap" }
                catch {
                    # Something (Explorer, indexer, antivirus) holds the volume. The drive is
                    # about to be erased anyway, so dismount it by force.
                    $handles += [Vixen.MediaEngine]::LockAndDismount($vp, $true)
                    Log "Lock refused, FORCE-dismounted $ap"
                }
            }
        }
        # The plan is saved BEFORE writing so an interrupted run can still be verified.
        $result | ConvertTo-Json | Set-Content (Join-Path $LogDir "$runId.plan.json")
        Log '----- WRITE PASS -----'
        $w = RunPass 'write' $true
        $result.Write = $w
        Log ("Write pass: {0:N0} bytes confirmed in {1}s ({2} MB/s), failed chunks: {3}, flush ok: {4}" -f $w.Bytes, $w.Seconds, $w.MBps, $w.Bad, $w.FlushOk)
        if ($w.Bad -gt 0) { $reasons.Add("write failures: $($w.Bad)") }
        if ($w.Bytes -ne $planned) { $reasons.Add("bytes written $($w.Bytes) != planned $planned") }
        if ($w.MBps -gt $MaxPlausibleMBps) { $reasons.Add("implausible write speed $($w.MBps) MB/s") }
    }
    if ($doVerify) {
        Log '----- READ-BACK VERIFY PASS -----'
        $v = RunPass 'verify' $false
        $result.Verify = $v
        Log ("Verify pass: {0:N0} bytes read in {1}s ({2} MB/s), bad chunks: {3}" -f $v.Bytes, $v.Seconds, $v.MBps, $v.Bad)
        if ($v.Bad -gt 0) { $reasons.Add("bad chunks on read-back: $($v.Bad)") }
        if ($v.Bytes -ne $planned) { $reasons.Add("bytes read $($v.Bytes) != planned $planned") }
        if ($v.MBps -gt $MaxPlausibleMBps) { $reasons.Add("implausible read speed $($v.MBps) MB/s") }
    }
} catch {
    Log "EXCEPTION: $($_.Exception.Message)"
    $reasons.Add("exception: $($_.Exception.Message)")
    $crashed = $true
} finally {
    foreach ($h in $handles) { try { $h.Dispose() } catch {} }
}

# Windows logs the silent-corruption signature as disk events 153/154.
$events = try {
    @(Get-WinEvent -FilterHashtable @{ LogName = 'System'; ProviderName = 'disk'; Id = 153, 154; StartTime = $t0 } -ErrorAction Stop).Count
} catch { if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { 0 } else { -1 } }
$result.DiskEvents153_154 = $events
if ($events -gt 0) { $reasons.Add("Windows disk events 153/154 during the run: $events (system-wide count)") }
if ($events -lt 0) { Log 'NOTE: could not read the Windows event log; that check was skipped.' }

$passed = ($reasons.Count -eq 0)
if ($passed -and -not $doVerify) { $verdict = 'WRITTEN-NOT-VERIFIED' }
elseif ($passed) { $verdict = 'PASS' }
elseif ($crashed) { $verdict = 'ERROR' }   # the tool broke; this says nothing about the media
else { $verdict = 'FAIL' }
$result.Verdict = $verdict; $result.Reasons = $reasons
$result | ConvertTo-Json -Depth 5 | Set-Content (Join-Path $LogDir "$runId.result.json")

Log '=========================== RESULT ==========================='
if ($Coverage -ne 'Full') { Log 'NOTE: sampled coverage - capacity is NOT proven by this run.' }
foreach ($r in $reasons) { Log "  - $r" }
Log "MEDIA_VERDICT=$verdict"
SetStatus "DONE $verdict"
if ($verdict -eq 'PASS') { exit 0 } elseif ($verdict -eq 'FAIL') { exit 2 } elseif ($verdict -eq 'ERROR') { exit 4 } else { exit 3 }
