#requires -Version 7.0
<#
Vixen OS - boot the image in QEMU the way a real PC would see it: as the ONLY disk,
on a USB controller (not virtio), with a generic network card. The image file is
opened with snapshot=on, so the test never changes it.

  -Mode BIOS | UEFI
  -Port  host port forwarded to the guest's SSH (debug builds only)
  -OverlayGiB N  boot a throwaway copy-on-write overlay of the image that looks N GiB big
                 (what a bigger stick looks like: the image's backup GPT sits at 6 GiB, like after flashing)
  -MonitorPort   QEMU text monitor on 127.0.0.1:port (used to take screenshots)

Start it, then check over SSH (user vixen, the build key). Stop it with -Stop.
#>
[CmdletBinding()]
param(
    [ValidateSet('BIOS', 'UEFI')][string]$Mode = 'BIOS',
    [string]$BuildDir = (Join-Path $env:USERPROFILE 'vixen-build'),
    [string]$QemuDir = (Join-Path $env:USERPROFILE 'vixen-build\qemu'),
    [string]$Image = '',
    [int]$Port = 2223,
    [int]$OverlayGiB = 0,
    [int]$MonitorPort = 4445,
    [switch]$Stop
)
$ErrorActionPreference = 'Stop'
$pidFile = Join-Path $BuildDir "boottest-$Mode.pid"
if ($Stop) {
    if (Test-Path $pidFile) {
        $p = Get-Process -Id ([int](Get-Content $pidFile)) -ErrorAction SilentlyContinue
        if ($p -and $p.ProcessName -like 'qemu*') { Stop-Process -Id $p.Id -Force; "stopped $($p.Id)" }
        Remove-Item $pidFile -Force
    }
    return
}
if (-not $Image) { $Image = Join-Path $BuildDir 'vixen.img' }
$qemu = Join-Path $QemuDir 'qemu-system-x86_64.exe'
foreach ($f in $qemu, $Image) { if (-not (Test-Path $f)) { throw "missing $f" } }
$serial = Join-Path $BuildDir "logs\boottest-$Mode-serial.log"
Remove-Item $serial -Force -ErrorAction SilentlyContinue

if ($OverlayGiB -gt 0) {
    $ov = Join-Path $BuildDir "boottest-overlay-$Mode.qcow2"
    if (-not $env:VX_KEEP) { Remove-Item $ov -Force -ErrorAction SilentlyContinue }
    if (-not $env:VX_KEEP) { & (Join-Path $QemuDir 'qemu-img.exe') create -q -f qcow2 -b $Image -F raw $ov "${OverlayGiB}G" }
    if ($LASTEXITCODE) { throw 'overlay creation failed' }
    $stickDrive = "if=none,id=stick,file=$ov,format=qcow2"
} else {
    $stickDrive = "if=none,id=stick,file=$Image,format=raw,snapshot=on,cache=none"
}
$accel = if ((Get-CimInstance Win32_ComputerSystem).HypervisorPresent) { 'whpx,kernel-irqchip=off' } else { 'tcg' }
$qargs = @(
    '-name', "vixen-boottest-$Mode", '-M', 'q35', '-accel', $accel, '-cpu', 'max', '-m', '2048', '-smp', '2',
    '-drive', $stickDrive,
    '-device', 'qemu-xhci,id=xhci', '-device', 'usb-tablet,bus=xhci.0', '-device', 'usb-storage,bus=xhci.0,drive=stick,bootindex=0,removable=on',
    '-netdev', "user,id=n0,hostfwd=tcp:127.0.0.1:$Port-:22", '-device', 'e1000,netdev=n0',
    '-display', 'none', '-vga', 'std', '-serial', "file:$serial",
    '-monitor', "tcp:127.0.0.1:${MonitorPort},server,nowait"
)
if ($Mode -eq 'UEFI') {
    $code = Join-Path $QemuDir 'share\edk2-x86_64-code.fd'
    $varsSrc = Join-Path $QemuDir 'share\edk2-i386-vars.fd'
    foreach ($f in $code, $varsSrc) { if (-not (Test-Path $f)) { throw "missing $f" } }
    # Fresh, empty firmware variables every run: proves the drive boots with no
    # boot entry stored in the "machine" (the removable fallback path).
    $vars = Join-Path $BuildDir 'boottest-uefi-vars.fd'
    Copy-Item $varsSrc $vars -Force
    $qargs += @('-drive', "if=pflash,format=raw,unit=0,readonly=on,file=$code", '-drive', "if=pflash,format=raw,unit=1,file=$vars")
}
$p = Start-Process -FilePath $qemu -ArgumentList $qargs -PassThru -WindowStyle Hidden -WorkingDirectory $BuildDir `
    -RedirectStandardError (Join-Path $BuildDir "logs\boottest-$Mode-qemu.err")
Set-Content $pidFile $p.Id
"boot test $Mode started: PID $($p.Id), ssh on 127.0.0.1:$Port"
