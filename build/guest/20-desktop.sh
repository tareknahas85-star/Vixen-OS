#!/bin/bash
# Vixen OS - stage 20: light desktop + flash-friendly tuning, applied to the image
# that stage 10 produced. Runs as root INSIDE the builder VM.
#
# Every tuning change is a file of our own (drop-in / rules file / skel file); files
# shipped by Debian packages are left as they are, so each change is undone by
# deleting our file (or `systemctl unmask`). The list is printed at the end.
set -euo pipefail

if [ -z "${VIXEN_IN_NS:-}" ]; then
  export VIXEN_IN_NS=1
  exec unshare --mount --propagation private -- bash "$0" "$@"
fi

DEV="${VIXEN_DEV:-/dev/vdb}"
EXPECT_BYTES="${VIXEN_IMG_BYTES:?set VIXEN_IMG_BYTES to the exact image size in bytes}"
MNT=/mnt/vixen
log() { echo "[$(date +%H:%M:%S)] $*"; }
die() { echo "FATAL: $*" >&2; exit 1; }

# ------------------------------- safety gate --------------------------------
[ "$(id -u)" = 0 ] || die "must run as root"
[ -b "$DEV" ] || die "$DEV is not a block device"
ROOTDISK="/dev/$(lsblk -no PKNAME "$(findmnt -no SOURCE /)" | head -n1)"
[ "$DEV" != "$ROOTDISK" ] || die "$DEV is the builder's own system disk"
[ "$(blockdev --getsize64 "$DEV")" = "$EXPECT_BYTES" ] || die "$DEV size does not match $EXPECT_BYTES"
ESP="${DEV}2"; ROOT="${DEV}3"
[ "$(blkid -s LABEL -o value "$ROOT")" = "vixen-root" ] || die "$ROOT is not a Vixen root (run stage 10 first)"
log "Gate passed: $DEV, root label vixen-root"

mkdir -p "$MNT"; mount "$ROOT" "$MNT"; mount "$ESP" "$MNT/boot/efi"
for d in dev dev/pts proc sys run; do mount --bind "/$d" "$MNT/$d"; done
cleanup() {
  set +e
  rm -f "$MNT/usr/sbin/policy-rc.d"
  [ "${TEMP_RESOLV:-0}" = 1 ] && rm -f "$MNT/etc/resolv.conf"
  umount -R "$MNT" 2>/dev/null
  sync
}
trap cleanup EXIT
printf '#!/bin/sh\nexit 101\n' > "$MNT/usr/sbin/policy-rc.d"; chmod +x "$MNT/usr/sbin/policy-rc.d"
if [ ! -s "$MNT/etc/resolv.conf" ]; then
  rm -f "$MNT/etc/resolv.conf"; cat /etc/resolv.conf > "$MNT/etc/resolv.conf"; TEMP_RESOLV=1
fi
in_target() { chroot "$MNT" /usr/bin/env DEBIAN_FRONTEND=noninteractive LC_ALL=C PATH=/usr/sbin:/usr/bin:/sbin:/bin "$@"; }
OURS=()                                  # files we add, for the reversibility list
put() { mkdir -p "$(dirname "$MNT$1")"; cat > "$MNT$1"; OURS+=("$1"); }

# ------------------------------- packages -----------------------------------
put /etc/apt/apt.conf.d/90vixen <<'EOF'
// Vixen OS: no translated package descriptions (smaller list downloads, fewer writes).
Acquire::Languages "none";
EOF
log "Installing desktop packages (this downloads packages)"
in_target apt-get update -q
in_target apt-get install -y -q --no-install-recommends \
  xserver-xorg xinit x11-xserver-utils xserver-xorg-input-libinput dbus-x11 \
  openbox tint2 lightdm lightdm-gtk-greeter lxterminal pcmanfm lxpolkit polkitd pkexec \
  synaptic firefox-esr network-manager-gnome fonts-dejavu-core xdg-utils

# -------------------------- flash-friendly tuning ---------------------------
log "Applying tuning"
put /etc/systemd/journald.conf.d/vixen.conf <<'EOF'
# Vixen OS: keep the journal in RAM (no constant small writes to flash).
[Journal]
Storage=volatile
RuntimeMaxUse=48M
EOF
put /etc/udev/rules.d/60-vixen-io.rules <<'EOF'
# Vixen OS: I/O settings for the media it runs from. Limited to USB and SD/MMC
# disks on purpose - the host's internal disks keep their own settings.
ACTION=="add|change", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", ENV{ID_BUS}=="usb", ATTR{queue/rotational}="0", ATTR{queue/scheduler}="none", ATTR{queue/read_ahead_kb}="1024"
ACTION=="add|change", SUBSYSTEM=="block", KERNEL=="mmcblk[0-9]", ATTR{queue/rotational}="0", ATTR{queue/scheduler}="none", ATTR{queue/read_ahead_kb}="1024"
EOF
put /etc/sysctl.d/60-vixen.conf <<'EOF'
# Vixen OS: swap goes to compressed RAM (zram), never to the drive.
vm.swappiness = 100
vm.page-cluster = 0
vm.vfs_cache_pressure = 50
vm.dirty_expire_centisecs = 3000
EOF
put /etc/systemd/zram-generator.conf <<'EOF'
# Vixen OS: swap in compressed RAM, half of the machine's memory.
[zram0]
zram-size = ram / 2
compression-algorithm = lz4
swap-priority = 100
EOF
# Background writers. Reversible with `systemctl unmask <unit>`.
MASKED=()
for u in apt-daily.timer apt-daily-upgrade.timer man-db.timer; do
  in_target systemctl mask "$u" >/dev/null 2>&1 && MASKED+=("$u")
done

# ------------------------------ desktop defaults -----------------------------
# Defaults for every new user go to /etc/skel; the package's own files in
# /etc/xdg/openbox stay untouched.
put /etc/skel/.config/openbox/autostart <<'EOF'
tint2 &
nm-applet &
lxpolkit &
EOF
put /etc/skel/.config/openbox/menu.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<openbox_menu xmlns="http://openbox.org/3.4/menu">
  <menu id="root-menu" label="Vixen OS">
    <item label="Terminal"><action name="Execute"><command>lxterminal</command></action></item>
    <item label="Files"><action name="Execute"><command>pcmanfm</command></action></item>
    <item label="Web browser"><action name="Execute"><command>firefox-esr</command></action></item>
    <item label="Software (Synaptic)"><action name="Execute"><command>synaptic-pkexec</command></action></item>
    <separator/>
    <item label="Log out"><action name="Exit"><prompt>yes</prompt></action></item>
    <item label="Restart"><action name="Execute"><command>systemctl reboot</command></action></item>
    <item label="Shut down"><action name="Execute"><command>systemctl poweroff</command></action></item>
  </menu>
</openbox_menu>
EOF
# Users that already exist (debug builds) get the same defaults.
for h in "$MNT"/home/*; do
  [ -d "$h" ] || continue
  if [ ! -e "$h/.config/openbox" ]; then
    mkdir -p "$h/.config"; cp -a "$MNT/etc/skel/.config/openbox" "$h/.config/"
    chown -R --reference="$h" "$h/.config"
  fi
done

in_target apt-get clean
rm -rf "$MNT"/var/lib/apt/lists/*

# ------------------------------ self-checks ----------------------------------
log "Self-checks"
FAIL=0
chk() { if eval "$2"; then echo "  ok    $1"; else echo "  FAIL  $1"; FAIL=1; fi; }
for b in openbox tint2 lightdm lxterminal pcmanfm synaptic firefox-esr nm-applet Xorg; do
  chk "program $b" 'in_target sh -c "command -v $b >/dev/null"'
done
chk "browser is a real deb package"          '[ "$(in_target dpkg-query -W -f="\${Status}" firefox-esr 2>/dev/null)" = "install ok installed" ]'
chk "zram generator installed"               '[ -e "$MNT/usr/lib/systemd/system-generators/zram-generator" ]'
chk "/tmp is tmpfs by default (tmp.mount)"   '[ -e "$MNT/usr/lib/systemd/system/tmp.mount" ] && [ ! -L "$MNT/etc/systemd/system/tmp.mount" ]'
chk "no swap entry in fstab"                 '! grep -qsE "^[^#].*\sswap\s" "$MNT/etc/fstab"'
chk "graphical target is the default"        '[ "$(in_target systemctl get-default)" = graphical.target ]'
for u in "${MASKED[@]}"; do chk "masked $u" '[ "$(readlink "$MNT/etc/systemd/system/$u")" = /dev/null ]'; done

echo "--- files added by this stage (delete to undo):"; printf '  %s\n' "${OURS[@]}"
echo "--- masked units (systemctl unmask to undo): ${MASKED[*]:-none}"
echo "--- usage"; df -h "$MNT" | tail -n 1
echo "--- installed packages: $(in_target dpkg-query -W -f='${binary:Package}\n' | wc -l)"

[ "$FAIL" = 0 ] || die "self-checks failed"
log "STAGE20_DONE"
