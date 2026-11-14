#requires -Version 7.0
<#
Vixen OS - start the builder VM (a stock Debian cloud image) with the image file
attached as a second disk. Touches no physical disk: every -drive is a file under
the build directory.

  -BuildDir  working folder for big files (kept out of the synced project folder)
  -QemuDir   an existing QEMU install; it is only executed, never modified
  -ImageGiB  size of vixen.img when it has to be created
  -Fresh     throw away the builder's overlay disk and start from the pristine image
#>
[CmdletBinding()]
param(
    [string]$BuildDir = (Join-Path $env:USERPROFILE 'vixen-build'),
    [string]$QemuDir = (Join-Path $env:USERPROFILE 'vixen-build\qemu'),
    [int]$ImageGiB = 6,
    [int]$SshPort = 2222,
    [switch]$Fresh
)
$ErrorActionPreference = 'Stop'
$qemu = Join-Path $QemuDir 'qemu-system-x86_64.exe'
$qimg = Join-Path $QemuDir 'qemu-img.exe'
$base = Join-Path $BuildDir 'dl\debian-13-genericcloud-amd64.qcow2'
$sums = Join-Path $BuildDir 'dl\SHA512SUMS'
$overlay = Join-Path $BuildDir 'builder.qcow2'
$image = Join-Path $BuildDir 'vixen.img'
$seed = Join-Path $BuildDir 'seed'
$pidFile = Join-Path $BuildDir 'builder.pid'
foreach ($f in $qemu, $qimg, $base, $sums, (Join-Path $BuildDir 'buildkey.pub')) { if (-not (Test-Path $f)) { throw "missing $f" } }

if (Test-Path $pidFile) {
    $old = Get-Process -Id ([int](Get-Content $pidFile)) -ErrorAction SilentlyContinue
    if ($old -and $old.ProcessName -like 'qemu*') { throw "builder already running (PID $($old.Id))" }
}

# The download must match the checksum published next to it.
$want = (Select-String -Path $sums -Pattern '\sdebian-13-genericcloud-amd64\.qcow2$').Line.Split(' ')[0]
$got = (Get-FileHash $base -Algorithm SHA512).Hash.ToLower()
if (-not $want -or $got -ne $want) { throw "SHA512 mismatch for the Debian image (got $got)" }
"Debian image checksum OK"

if ($Fresh -and (Test-Path $overlay)) { Remove-Item $overlay -Force }
if (-not (Test-Path $overlay)) { & $qimg create -q -f qcow2 -b $base -F qcow2 $overlay 40G; if ($LASTEXITCODE) { throw 'qemu-img overlay failed' } }
if (-not (Test-Path $image)) { & $qimg create -q -f raw $image "${ImageGiB}G"; if ($LASTEXITCODE) { throw 'qemu-img image failed' } }
"image: $image  $((Get-Item $image).Length) bytes"

# cloud-init seed (NoCloud): a throwaway build user that logs in with the build key only.
New-Item -ItemType Directory -Force -Path $seed | Out-Null
$pub = (Get-Content (Join-Path $BuildDir 'buildkey.pub') -Raw).Trim()
$userData = @"
#cloud-config
hostname: vixen-builder
ssh_pwauth: false
users:
  - name: builder
    shell: /bin/bash
    lock_passwd: true
    sudo: ALL=(ALL) NOPASSWD:ALL
    ssh_authorized_keys:
      - $pub
"@
[IO.File]::WriteAllText((Join-Path $seed 'user-data'), ($userData -replace "`r`n", "`n"))
[IO.File]::WriteAllText((Join-Path $seed 'meta-data'), "instance-id: vixen-builder-1`nlocal-hostname: vixen-builder`n")

$seedFwd = $seed -replace '\\', '/'
$serial = Join-Path $BuildDir 'logs\builder-serial.log'
$accel = if ((Get-CimInstance Win32_ComputerSystem).HypervisorPresent) { 'whpx,kernel-irqchip=off' } else { 'tcg' }
$qargs = @(
    '-name', 'vixen-builder', '-M', 'q35', '-accel', $accel, '-cpu', 'max', '-m', '4096', '-smp', '4',
    '-drive', "file=$overlay,if=virtio,format=qcow2",
    '-drive', "file=$image,if=virtio,format=raw,cache=writeback",
    '-drive', "if=virtio,format=raw,read-only=on,file.driver=vvfat,file.dir=$seedFwd,file.label=CIDATA",
    '-netdev', "user,id=n0,hostfwd=tcp:127.0.0.1:$SshPort-:22", '-device', 'virtio-net-pci,netdev=n0',
    '-display', 'none', '-serial', "file:$serial"
)
$p = Start-Process -FilePath $qemu -ArgumentList $qargs -PassThru -WindowStyle Hidden -WorkingDirectory $BuildDir `
    -RedirectStandardError (Join-Path $BuildDir 'logs\builder-qemu.err')
Set-Content $pidFile $p.Id
"builder started: PID $($p.Id), accel $accel, ssh on 127.0.0.1:$SshPort"
