<#
.SYNOPSIS
  Vixen OS v2.0 — Unified Windows Media Test & Image Flashing Entrypoint.
.DESCRIPTION
  Wraps tools\media-test\Test-VixenMedia.ps1 and tools\flash\Write-VixenImage.ps1
  behind a single strict safety gate: DiskNumber + ExpectedBytes + BusType=USB.
  Refuses Disk 0 and any non-USB disk unconditionally.
.EXAMPLE
  .\tools\Vixen-Tool.ps1 -Action TestAndFlash -DiskNumber 1 -ExpectedBytes 31666995200 -ImagePath .\vixen-os-2.0.0.img
#>
[CmdletBinding(SupportsShouldProcess = $true)]
param(
    [Parameter(Mandatory = $true)]
    [ValidateSet('Test', 'Flash', 'TestAndFlash')]
    [string]$Action,

    [Parameter(Mandatory = $true)]
    [int]$DiskNumber,

    [Parameter(Mandatory = $true)]
    [long]$ExpectedBytes,

    [Parameter(Mandatory = $false)]
    [string]$ImagePath = ''
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ($DiskNumber -le 0) {
    throw "SAFETY GATE: Refusing DiskNumber $DiskNumber (Disk 0 / negative disks are forbidden)."
}

$disk = Get-Disk -Number $DiskNumber -ErrorAction Stop
if ($disk.BusType -ne 'USB') {
    throw "SAFETY GATE: Disk $DiskNumber BusType is '$($disk.BusType)', expected 'USB'."
}
if ([long]$disk.Size -ne $ExpectedBytes) {
    throw "SAFETY GATE: Disk $DiskNumber size is $($disk.Size) bytes, expected $ExpectedBytes bytes."
}

$toolRoot = Split-Path -Parent $MyInvocation.MyCommand.Path
$mediaScript = Join-Path $toolRoot 'media-test\Test-VixenMedia.ps1'
$flashScript = Join-Path $toolRoot 'flash\Write-VixenImage.ps1'

Write-Host "Safety gate passed: Disk $DiskNumber ($($disk.FriendlyName), $($disk.Size) bytes, BusType=$($disk.BusType))" -ForegroundColor Cyan

if ($Action -in @('Test', 'TestAndFlash')) {
    if (-not (Test-Path $mediaScript)) { throw "Missing media test script: $mediaScript" }
    Write-Host "=== Step 1: Extended media write/read-back verification ===" -ForegroundColor Yellow
    if ($PSCmdlet.ShouldProcess("Disk $DiskNumber", "Run Test-VixenMedia.ps1")) {
        & $mediaScript -DiskNumber $DiskNumber -ExpectedBytes $ExpectedBytes
        if ($LASTEXITCODE -ne 0) { throw "Media test failed (exit $LASTEXITCODE). Flashing aborted." }
    }
}

if ($Action -in @('Flash', 'TestAndFlash')) {
    if ([string]::IsNullOrWhiteSpace($ImagePath) -or -not (Test-Path $ImagePath)) {
        throw "Provide a valid -ImagePath when using -Action $Action."
    }
    if (-not (Test-Path $flashScript)) { throw "Missing flash script: $flashScript" }
    Write-Host "=== Step 2: Writing Vixen OS image to verified USB drive ===" -ForegroundColor Yellow
    if ($PSCmdlet.ShouldProcess("Disk $DiskNumber", "Flash $ImagePath via Write-VixenImage.ps1")) {
        & $flashScript -DiskNumber $DiskNumber -ExpectedBytes $ExpectedBytes -ImagePath $ImagePath
        if ($LASTEXITCODE -ne 0) { throw "Image flash failed (exit $LASTEXITCODE)." }
    }
}

Write-Host "Vixen-Tool completed: $Action" -ForegroundColor Green
