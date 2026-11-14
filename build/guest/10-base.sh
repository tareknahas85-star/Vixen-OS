#!/bin/bash
# Vixen OS - stage 10: base system on the image disk.
# Runs as root INSIDE the builder VM. The target is a disk IMAGE attached to that VM,
# never a disk of the host machine.
#
# Result: GPT image with  p1 bios_grub 1 MiB | p2 ESP 512 MiB | p3 root (rest).
# The encrypted data partition (p4) is created on the user's own drive at first boot,
# with the user's own passphrase - a published image must not carry a shared key.
#
# There are no resume/stage markers on purpose: every run starts from an empty disk.
set -euo pipefail

# Work in a private mount namespace: build mounts never leak into the builder's
# services, and they disappear with this process even if it is killed.
if [ -z "${VIXEN_IN_NS:-}" ]; then
  export VIXEN_IN_NS=1
  exec unshare --mount --propagation private -- bash "$0" "$@"
fi

DEV="${VIXEN_DEV:-/dev/vdb}"
EXPECT_BYTES="${VIXEN_IMG_BYTES:?set VIXEN_IMG_BYTES to the exact image size in bytes}"
SUITE="${VIXEN_SUITE:-trixie}"
MIRROR="${VIXEN_MIRROR:-http://deb.debian.org/debian}"
DEBUG_PUBKEY="${VIXEN_DEBUG_PUBKEY:-}"      # test builds only: enables SSH for verification
MNT=/mnt/vixen

log() { echo "[$(date +%H:%M:%S)] $*"; }
die() { echo "FATAL: $*" >&2; exit 1; }

# ------------------------------- safety gate --------------------------------
[ "$(id -u)" = 0 ] || die "must run as root"
[ -b "$DEV" ] || die "$DEV is not a block device"
ROOTSRC=$(findmnt -no SOURCE /)
ROOTDISK="/dev/$(lsblk -no PKNAME "$ROOTSRC" | head -n1)"
[ "$DEV" != "$ROOTDISK" ] || die "$DEV is the builder's own system disk"
GOT=$(blockdev --getsize64 "$DEV")
[ "$GOT" = "$EXPECT_BYTES" ] || die "$DEV is $GOT bytes, expected $EXPECT_BYTES"
MOUNTED=$(findmnt -rno SOURCE)
if grep -q "^$DEV" <<<"$MOUNTED"; then die "$DEV has mounted partitions (earlier run still active?)"; fi
mountpoint -q "$MNT" && die "$MNT is already a mount point"
log "Gate passed: $DEV $GOT bytes, builder root is on $ROOTDISK"

export DEBIAN_FRONTEND=noninteractive LC_ALL=C

# ------------------------------ builder tools -------------------------------
log "Installing build tools in the builder"
apt-get update -q
apt-get install -y -q --no-install-recommends mmdebstrap gdisk dosfstools e2fsprogs parted debian-archive-keyring

# -------------------------------- partition ---------------------------------
log "Partitioning $DEV"
sgdisk --zap-all "$DEV" >/dev/null
sgdisk -a 2048 \
  -n1:2048:+1M  -t1:EF02 -c1:vixen-bios \
  -n2:0:+512M   -t2:EF00 -c2:vixen-esp \
  -n3:0:0       -t3:8300 -c3:vixen-root "$DEV" >/dev/null
partprobe "$DEV"; udevadm settle
ESP="${DEV}2"; ROOT="${DEV}3"
[ -b "$ESP" ] && [ -b "$ROOT" ] || die "partitions did not appear"

mkfs.vfat -F 32 -n VIXEN-ESP "$ESP" >/dev/null
# Default inode ratio on purpose: root is grown on the user's drive later and needs inodes.
mkfs.ext4 -q -L vixen-root -m 0 -E lazy_itable_init=1,lazy_journal_init=1,nodiscard "$ROOT"
ROOT_UUID=$(blkid -s UUID -o value "$ROOT"); ESP_UUID=$(blkid -s UUID -o value "$ESP")
[ -n "$ROOT_UUID" ] && [ -n "$ESP_UUID" ] || die "could not read filesystem UUIDs"

mkdir -p "$MNT"; mount "$ROOT" "$MNT"
cleanup() {
  set +e
  rm -f "$MNT/usr/sbin/policy-rc.d"
  [ "${TEMP_RESOLV:-0}" = 1 ] && rm -f "$MNT/etc/resolv.conf"
  umount -R "$MNT" 2>/dev/null
  sync
}
trap cleanup EXIT

# ------------------------------- bootstrap ----------------------------------
log "Bootstrapping Debian $SUITE (this downloads packages)"
mmdebstrap --variant=minbase --components="main non-free-firmware" \
  --include="systemd-sysv,udev,dbus,kmod,initramfs-tools,zstd,locales,ca-certificates,sudo,iproute2,network-manager,cryptsetup,e2fsprogs,dosfstools,parted,cloud-guest-utils,nano,less,kbd,console-setup,systemd-zram-generator,procps,util-linux-extra" \
  "$SUITE" "$MNT" "$MIRROR"

mkdir -p "$MNT/boot/efi"; mount "$ESP" "$MNT/boot/efi"
for d in dev dev/pts proc sys run; do mount --bind "/$d" "$MNT/$d"; done
printf '#!/bin/sh\nexit 101\n' > "$MNT/usr/sbin/policy-rc.d"; chmod +x "$MNT/usr/sbin/policy-rc.d"
in_target() { chroot "$MNT" /usr/bin/env DEBIAN_FRONTEND=noninteractive LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin "$@"; }

# fstab first, so the initramfs is generated against the real root.
cat > "$MNT/etc/fstab" <<EOF
# Vixen OS
UUID=$ROOT_UUID  /          ext4  noatime,errors=remount-ro  0 1
UUID=$ESP_UUID  /boot/efi  vfat  umask=0077,noatime,nofail,x-systemd.device-timeout=10s  0 2
EOF

echo vixen > "$MNT/etc/hostname"
printf '127.0.0.1 localhost\n127.0.1.1 vixen\n::1 localhost ip6-localhost ip6-loopback\n' > "$MNT/etc/hosts"
: > "$MNT/etc/machine-id"        # every flashed drive gets its own id on first boot
sed -i -e 's/^# *\(en_US.UTF-8 UTF-8\)/\1/' -e 's/^# *\(ar_SY.UTF-8 UTF-8\)/\1/' "$MNT/etc/locale.gen"
in_target locale-gen >/dev/null
echo 'LANG=en_US.UTF-8' > "$MNT/etc/default/locale"

# No swap on the drive: tell the initramfs not to look for a resume device.
mkdir -p "$MNT/etc/initramfs-tools/conf.d"
echo 'RESUME=none' > "$MNT/etc/initramfs-tools/conf.d/resume"

# Package sources of the finished system: release, updates and security.
rm -f "$MNT"/etc/apt/sources.list.d/*.list "$MNT"/etc/apt/sources.list.d/*.sources
cat > "$MNT/etc/apt/sources.list" <<EOF
deb $MIRROR $SUITE main non-free-firmware
deb $MIRROR $SUITE-updates main non-free-firmware
deb http://security.debian.org/debian-security $SUITE-security main non-free-firmware
EOF
# Name resolution for the build only; the running system manages its own.
if [ ! -s "$MNT/etc/resolv.conf" ]; then
  rm -f "$MNT/etc/resolv.conf"; cat /etc/resolv.conf > "$MNT/etc/resolv.conf"; TEMP_RESOLV=1
fi
in_target apt-get update -q
in_target apt-get dist-upgrade -y -q --no-install-recommends

# --------------------------- kernel + boot loader ---------------------------
log "Installing kernel and GRUB"
in_target debconf-set-selections <<'EOF'
grub-efi-amd64 grub2/force_efi_extra_removable boolean true
grub-efi-amd64 grub2/update_nvram boolean false
EOF
in_target apt-get install -y -q --no-install-recommends \
  linux-image-amd64 grub-efi-amd64 grub-efi-amd64-signed shim-signed grub-pc-bin

# Own drop-in; /etc/default/grub stays as shipped. No serial console, no probing
# of the host's disks (a portable drive must never list the host's systems).
mkdir -p "$MNT/etc/default/grub.d"
cat > "$MNT/etc/default/grub.d/zz-vixen.cfg" <<'EOF'
GRUB_DISTRIBUTOR="Vixen OS"
GRUB_TIMEOUT=2
GRUB_DISABLE_OS_PROBER=true
GRUB_CMDLINE_LINUX_DEFAULT="quiet"
GRUB_CMDLINE_LINUX=""
EOF

# BIOS: boot code goes into the IMAGE's MBR and bios_grub partition.
in_target grub-install --target=i386-pc --recheck "$DEV"
# UEFI: fallback path EFI/BOOT/BOOTX64.EFI, and no NVRAM entry anywhere.
in_target grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=debian \
  --force-extra-removable --no-nvram --uefi-secure-boot --recheck
in_target update-grub

# ------------------------ optional debug access (tests) ----------------------
if [ -n "$DEBUG_PUBKEY" ]; then
  log "DEBUG BUILD: adding SSH access for verification - never publish this image"
  in_target apt-get install -y -q --no-install-recommends openssh-server
  in_target useradd -m -s /bin/bash vixen
  # Well-known test password so the desktop login can be tried on real machines.
  # Debug builds only; SSH stays key-only, so the password is useless over the network.
  echo 'vixen:vixen' | in_target chpasswd
  mkdir -p "$MNT/etc/ssh/sshd_config.d"
  printf 'PasswordAuthentication no\nKbdInteractiveAuthentication no\nPermitRootLogin no\n' > "$MNT/etc/ssh/sshd_config.d/10-vixen-debug.conf"
  install -d -m 700 -o 1000 -g 1000 "$MNT/home/vixen/.ssh"
  echo "$DEBUG_PUBKEY" > "$MNT/home/vixen/.ssh/authorized_keys"
  chown 1000:1000 "$MNT/home/vixen/.ssh/authorized_keys"; chmod 600 "$MNT/home/vixen/.ssh/authorized_keys"
  echo 'vixen ALL=(ALL) NOPASSWD:ALL' > "$MNT/etc/sudoers.d/vixen-debug"; chmod 440 "$MNT/etc/sudoers.d/vixen-debug"
  rm -f "$MNT"/etc/ssh/ssh_host_*          # generated per drive on first boot
  cat > "$MNT/etc/systemd/system/vixen-debug-hostkeys.service" <<'EOF'
[Unit]
Description=Vixen debug build: generate SSH host keys
Before=ssh.service
ConditionPathExists=!/etc/ssh/ssh_host_ed25519_key
[Service]
Type=oneshot
ExecStart=/usr/bin/ssh-keygen -A
[Install]
WantedBy=multi-user.target
EOF
  in_target systemctl enable vixen-debug-hostkeys.service ssh.service >/dev/null 2>&1
  date -u +%FT%TZ > "$MNT/etc/vixen-debug-build"
fi

in_target apt-get clean
rm -rf "$MNT"/var/lib/apt/lists/*

# ------------------------------ self-checks ----------------------------------
log "Self-checks"
FAIL=0
chk() { if eval "$2"; then echo "  ok    $1"; else echo "  FAIL  $1"; FAIL=1; fi; }
E="$MNT/boot/efi/EFI"
chk "UEFI fallback loader EFI/BOOT/BOOTX64.EFI"      '[ -s "$E/BOOT/BOOTX64.EFI" ]'
chk "UEFI fallback grub EFI/BOOT/grubx64.efi"        '[ -s "$E/BOOT/grubx64.efi" ]'
chk "ESP grub.cfg finds root by UUID"                'grep -rqs "$ROOT_UUID" "$E"'
chk "BIOS core image in /boot/grub/i386-pc"          '[ -s "$MNT/boot/grub/i386-pc/core.img" ]'
chk "grub.cfg exists and has a kernel entry"         'grep -qs "linux.*/boot/vmlinuz" "$MNT/boot/grub/grub.cfg"'
chk "kernel cmdline has no serial console"           '! grep -qs "console=ttyS" "$MNT/boot/grub/grub.cfg"'
chk "grub.cfg has no entry for another OS"           '! grep -qsiE "menuentry .*(windows|ubuntu)" "$MNT/boot/grub/grub.cfg"'
chk "initramfs policy is MODULES=most (generic)"     'grep -qs "^MODULES=most" "$MNT/etc/initramfs-tools/initramfs.conf"'
chk "machine-id is empty"                            '[ ! -s "$MNT/etc/machine-id" ]'
chk "fstab has exactly one root line"                '[ "$(grep -cE "^[^#]\S*\s+/\s" "$MNT/etc/fstab")" = 1 ]'

INITRD=$(ls "$MNT"/boot/initrd.img-* 2>/dev/null | head -n1)
KCONF=$(ls "$MNT"/boot/config-* 2>/dev/null | head -n1)
if [ -n "$INITRD" ]; then
  LIST=$(in_target lsinitramfs "${INITRD#$MNT}")
  echo "  initramfs: $(du -h "$INITRD" | cut -f1), $(grep -c '\.ko' <<<"$LIST") modules"
  # A driver counts as present if it is a module in the initramfs OR built into the kernel.
  for pair in usb-storage:USB_STORAGE uas:USB_UAS xhci-pci:USB_XHCI_PCI ehci-pci:USB_EHCI_PCI ahci:SATA_AHCI \
              nvme:BLK_DEV_NVME sdhci-pci:MMC_SDHCI_PCI mmc_block:MMC_BLOCK sd_mod:BLK_DEV_SD ext4:EXT4_FS; do
    m=${pair%%:*}; c=${pair##*:}; alt=$(echo "$m" | tr '_-' '-_')
    # here-string, not a pipe: with pipefail, `echo | grep -q` fails when grep exits early.
    if grep -qE "/($m|$alt)\.ko" <<<"$LIST"; then echo "  ok    driver $m (module in initramfs)"
    elif grep -qs "^CONFIG_$c=y" "$KCONF"; then echo "  ok    driver $m (built into the kernel)"
    else echo "  FAIL  driver $m missing"; FAIL=1; fi
  done
else
  echo "  FAIL  no initramfs found"; FAIL=1
fi

echo "--- GPT"; sgdisk -p "$DEV" | tail -n 5
echo "--- usage"; df -h "$MNT" "$MNT/boot/efi" | tail -n 2
echo "--- kernel: $(ls "$MNT"/boot/vmlinuz-* | xargs -n1 basename | tr '\n' ' ')"

[ "$FAIL" = 0 ] || die "self-checks failed"
log "STAGE10_DONE"
