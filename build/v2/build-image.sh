#!/usr/bin/env bash
# Vixen OS v2.0 — Modular Btrfs (zstd:3) Portable Image Builder.
# Operates strictly on a newly created sparse .img file via losetup inside a
# private mount namespace — never touches any physical disk on the build host.
set -euo pipefail

if [ -z "${VIXEN_IN_NS:-}" ]; then
  export VIXEN_IN_NS=1
  exec unshare --mount --propagation private -- bash "$0" "$@"
fi

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
PROFILE="core"
SIZE_GB=""
VERSION="2.0.0-alpha1"
OUT_IMG=""
SUITE="${VIXEN_SUITE:-trixie}"
MIRROR="${VIXEN_MIRROR:-http://deb.debian.org/debian}"
DEBUG_PUBKEY=""

usage() {
  cat <<'EOF'
Usage: build-image.sh [options]
  --profile core|full     Image profile (default: core)
  --size-gb <N>           Raw image size in GiB (default: 4 for core, 8 for full)
  --version <ver>         Version label (default: 2.0.0-alpha1)
  --out <path>            Output .img path (default: out/vixen-os-<ver>-<profile>.img)
  --debug-pubkey <file>   Enable key-only SSH user 'vixen' for QEMU testing ONLY
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --profile) PROFILE="$2"; shift 2 ;;
    --size-gb) SIZE_GB="$2"; shift 2 ;;
    --version) VERSION="$2"; shift 2 ;;
    --out) OUT_IMG="$2"; shift 2 ;;
    --debug-pubkey) DEBUG_PUBKEY="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "FATAL: unknown option $1" >&2; usage; exit 2 ;;
  esac
done

case "$PROFILE" in
  core) [ -n "$SIZE_GB" ] || SIZE_GB=4 ;;
  full) [ -n "$SIZE_GB" ] || SIZE_GB=10 ;;
  *) echo "FATAL: --profile must be core or full" >&2; exit 2 ;;
esac

[ -n "$OUT_IMG" ] || OUT_IMG="$ROOT_DIR/out/vixen-os-${VERSION}-${PROFILE}.img"
EXPECT_BYTES=$((SIZE_GB * 1024 * 1024 * 1024))
MNT="$(mktemp -d /tmp/vixen-v2-mnt.XXXXXX)"
LOOP=""
TEMP_RESOLV=0

log() { echo "[$(date +%H:%M:%S)] $*"; }
die() { echo "FATAL: $*" >&2; exit 1; }

[ "$(id -u)" -eq 0 ] || die "must run as root"
[ -f "$ROOT_DIR/out/debs/vixen-core_${VERSION//-/\~}_all.deb" ] || {
  # Build local debs automatically if missing.
  if [ ! -d "$ROOT_DIR/out/debs" ] || [ -z "$(ls "$ROOT_DIR"/out/debs/vixen-core_*.deb 2>/dev/null || true)" ]; then
    log "Building local .deb packages first"
    bash "$ROOT_DIR/packages/build-debs.sh"
  fi
}

DEB_CORE="$(ls "$ROOT_DIR"/out/debs/vixen-core_*.deb 2>/dev/null | head -n 1 || true)"
[ -f "$DEB_CORE" ] || die "missing vixen-core .deb in out/debs/ (run packages/build-debs.sh)"
if [ "$PROFILE" = "full" ]; then
  for pkg in vixen-theme vixen-apps vixen-ai; do
    found="$(ls "$ROOT_DIR"/out/debs/${pkg}_*.deb 2>/dev/null | head -n 1 || true)"
    [ -f "$found" ] || die "missing ${pkg} .deb in out/debs/ (run packages/build-debs.sh)"
  done
  DEB_THEME="$(ls "$ROOT_DIR"/out/debs/vixen-theme_*.deb 2>/dev/null | head -n 1)"
  DEB_APPS="$(ls "$ROOT_DIR"/out/debs/vixen-apps_*.deb 2>/dev/null | head -n 1)"
  DEB_AI="$(ls "$ROOT_DIR"/out/debs/vixen-ai_*.deb 2>/dev/null | head -n 1)"
fi

cleanup() {
  set +e
  if [ -d "$MNT" ]; then
    rm -f "$MNT/usr/sbin/policy-rc.d"
    rm -rf "$MNT/tmp/vixen-debs"
    [ "$TEMP_RESOLV" = 1 ] && rm -f "$MNT/etc/resolv.conf"
    umount -R "$MNT" 2>/dev/null
    rmdir "$MNT" 2>/dev/null
  fi
  if [ -n "$LOOP" ]; then
    losetup -d "$LOOP" 2>/dev/null
  fi
  sync
}
trap cleanup EXIT

export DEBIAN_FRONTEND=noninteractive LC_ALL=C

log "Allocating sparse image: $OUT_IMG (${SIZE_GB} GiB = ${EXPECT_BYTES} bytes)"
mkdir -p "$(dirname "$OUT_IMG")"
rm -f "$OUT_IMG"
truncate -s "$EXPECT_BYTES" "$OUT_IMG"

LOOP="$(losetup --find --show --partscan "$OUT_IMG")"
[ -b "$LOOP" ] || die "losetup failed"
GOT_BYTES="$(blockdev --getsize64 "$LOOP")"
[ "$GOT_BYTES" = "$EXPECT_BYTES" ] || die "loop size mismatch: got $GOT_BYTES expected $EXPECT_BYTES"
log "Safety gate passed: loop=$LOOP ($GOT_BYTES bytes)"

# ------------------------------- partition -----------------------------------
log "Partitioning GPT (p1 bios_grub, p2 VIXEN-ESP, p3 Btrfs vixen-root)"
sgdisk --zap-all "$LOOP" >/dev/null
sgdisk -a 2048 \
  -n1:2048:+1M  -t1:EF02 -c1:vixen-bios \
  -n2:0:+512M   -t2:EF00 -c2:vixen-esp \
  -n3:0:0       -t3:8300 -c3:vixen-root "$LOOP" >/dev/null
partprobe "$LOOP"
udevadm settle || sleep 1

ESP="${LOOP}p2"
ROOT="${LOOP}p3"
[ -b "$ESP" ] && [ -b "$ROOT" ] || die "loop partitions did not appear ($ESP, $ROOT)"

mkfs.vfat -F 32 -n VIXEN-ESP "$ESP" >/dev/null
mkfs.btrfs -q -f -L vixen-root "$ROOT"

ESP_UUID="$(blkid -s UUID -o value "$ESP")"
ROOT_UUID="$(blkid -s UUID -o value "$ROOT")"
[ -n "$ESP_UUID" ] && [ -n "$ROOT_UUID" ] || die "failed to read filesystem UUIDs"

# Create Btrfs subvolumes (@, @home, @snapshots, @var-log)
mount "$ROOT" "$MNT"
btrfs subvolume create "$MNT/@" >/dev/null
btrfs subvolume create "$MNT/@home" >/dev/null
btrfs subvolume create "$MNT/@snapshots" >/dev/null
btrfs subvolume create "$MNT/@var-log" >/dev/null
umount "$MNT"

# Mount only subvol=@ before mmdebstrap so $MNT stays empty as mmdebstrap requires.
BTRFS_OPTS="compress=zstd:3,noatime,space_cache=v2"
mount -o "subvol=@,$BTRFS_OPTS" "$ROOT" "$MNT"

# ------------------------------- bootstrap -----------------------------------
log "Bootstrapping Debian $SUITE (profile=$PROFILE)"
mmdebstrap --variant=minbase --components="main non-free-firmware" \
  --include="systemd-sysv,udev,dbus,kmod,initramfs-tools,btrfs-progs,cryptsetup,zstd,locales,ca-certificates,sudo,iproute2,network-manager,e2fsprogs,dosfstools,parted,gdisk,cloud-guest-utils,python3,systemd-zram-generator,ufw,unattended-upgrades,rfkill,nano,less,procps,util-linux-extra" \
  "$SUITE" "$MNT" "$MIRROR"

# Migrate any bootstrap-created files into @home / @var-log, then mount all subvolumes.
migrate_subvol() {
  local sub="$1"
  local rel="$2"
  local subtmp
  subtmp="$(mktemp -d /tmp/vixen-subvol.XXXXXX)"
  mount -o "subvol=${sub},${BTRFS_OPTS}" "$ROOT" "$subtmp"
  mkdir -p "${MNT}/${rel}"
  cp -a "${MNT}/${rel}/." "${subtmp}/"
  umount "$subtmp"
  rmdir "$subtmp"
  find "${MNT}/${rel}" -mindepth 1 -delete
  mount -o "subvol=${sub},${BTRFS_OPTS}" "$ROOT" "${MNT}/${rel}"
}

migrate_subvol "@home" "home"
migrate_subvol "@var-log" "var/log"
mkdir -p "$MNT/.snapshots" "$MNT/boot/efi"
mount -o "subvol=@snapshots,$BTRFS_OPTS" "$ROOT" "$MNT/.snapshots"
mount "$ESP" "$MNT/boot/efi"
for d in dev dev/pts proc sys run; do
  mount --bind "/$d" "$MNT/$d"
done
printf '#!/bin/sh\nexit 101\n' > "$MNT/usr/sbin/policy-rc.d"
chmod +x "$MNT/usr/sbin/policy-rc.d"

in_target() {
  chroot "$MNT" /usr/bin/env DEBIAN_FRONTEND=noninteractive LC_ALL=C PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin "$@"
}

# Write /etc/fstab with UUIDs and Btrfs zstd:3 subvolumes.
cat > "$MNT/etc/fstab" <<EOF
# Vixen OS v2.0 — GPT + Btrfs (zstd:3)
UUID=${ROOT_UUID}  /            btrfs  subvol=@,${BTRFS_OPTS}  0 0
UUID=${ROOT_UUID}  /home        btrfs  subvol=@home,${BTRFS_OPTS}  0 0
UUID=${ROOT_UUID}  /.snapshots  btrfs  subvol=@snapshots,${BTRFS_OPTS}  0 0
UUID=${ROOT_UUID}  /var/log     btrfs  subvol=@var-log,${BTRFS_OPTS}  0 0
UUID=${ESP_UUID}   /boot/efi    vfat   umask=0077,noatime,nofail,x-systemd.device-timeout=10s  0 2
EOF

echo "vixen" > "$MNT/etc/hostname"
printf '127.0.0.1 localhost\n127.0.1.1 vixen\n::1 localhost ip6-localhost ip6-loopback\n' > "$MNT/etc/hosts"
: > "$MNT/etc/machine-id"

sed -i -e 's/^# *\(en_US.UTF-8 UTF-8\)/\1/' -e 's/^# *\(ar_SY.UTF-8 UTF-8\)/\1/' "$MNT/etc/locale.gen"
in_target locale-gen >/dev/null
echo 'LANG=en_US.UTF-8' > "$MNT/etc/default/locale"

rm -f "$MNT"/etc/apt/sources.list.d/*.list "$MNT"/etc/apt/sources.list.d/*.sources
cat > "$MNT/etc/apt/sources.list" <<EOF
deb $MIRROR $SUITE main non-free-firmware
deb $MIRROR $SUITE-updates main non-free-firmware
deb http://security.debian.org/debian-security $SUITE-security main non-free-firmware
EOF

if [ ! -s "$MNT/etc/resolv.conf" ]; then
  rm -f "$MNT/etc/resolv.conf"
  cat /etc/resolv.conf > "$MNT/etc/resolv.conf"
  TEMP_RESOLV=1
fi

in_target apt-get update -q
in_target apt-get dist-upgrade -y -q --no-install-recommends

# --------------------------- install Vixen .debs -----------------------------
log "Installing Vixen OS v2 packages"
mkdir -p "$MNT/tmp/vixen-debs"
cp "$DEB_CORE" "$MNT/tmp/vixen-debs/"
DEB_INSTALL=("/tmp/vixen-debs/$(basename "$DEB_CORE")")

if [ "$PROFILE" = "full" ]; then
  cp "$DEB_THEME" "$DEB_APPS" "$DEB_AI" "$MNT/tmp/vixen-debs/"
  DEB_INSTALL+=(
    "/tmp/vixen-debs/$(basename "$DEB_THEME")"
    "/tmp/vixen-debs/$(basename "$DEB_APPS")"
    "/tmp/vixen-debs/$(basename "$DEB_AI")"
  )
fi

in_target apt-get install -y -q --no-install-recommends "${DEB_INSTALL[@]}"
rm -rf "$MNT/tmp/vixen-debs"

if [ "$PROFILE" = "full" ]; then
  log "Installing XFCE 4.20 desktop, fonts, audio, wireless, printing, and firmware (full profile)"
  in_target apt-get install -y -q --no-install-recommends \
    xfce4 picom lightdm lightdm-gtk-greeter xfce4-screensaver \
    papirus-icon-theme xfce4-whiskermenu-plugin \
    xfce4-pulseaudio-plugin xfce4-power-manager-plugins xfce4-xkb-plugin \
    xfce4-genmon-plugin xfce4-clipman xfce4-clipman-plugin xfce4-docklike-plugin \
    libpam-systemd polkitd snapd apparmor apparmor-utils flatpak xdg-desktop-portal-gtk \
    xserver-xorg xserver-xorg-video-all xserver-xorg-input-all libgl1-mesa-dri \
    x11-xserver-utils x11-utils xauth dbus-x11 \
    xfce4-terminal xfce4-power-manager udisks2 gvfs thunar-volman tumbler upower \
    librsvg2-common mate-polkit \
    python3-gi python3-gi-cairo gir1.2-gtk-3.0 gir1.2-pango-1.0 xdotool wmctrl scrot libnotify-bin dunst \
    nodejs npm \
    network-manager-gnome blueman pavucontrol brightnessctl \
    wpasupplicant wireless-regdb iw rfkill \
    firmware-linux firmware-iwlwifi firmware-realtek firmware-atheros firmware-brcm80211 \
    firmware-misc-nonfree firmware-amd-graphics amd64-microcode \
    pipewire-audio alsa-utils dbus-user-session xdg-user-dirs \
    ntfs-3g exfatprogs bluez \
    fonts-noto-core fonts-noto-color-emoji fonts-hosny-amiri \
    cups printer-driver-gutenprint

  # Optional packages (not present in every archive section — install cleanly if offered).
  for opt_pkg in \
    fonts-ibm-plex fonts-jetbrains-mono \
    intel-microcode firmware-intel-graphics firmware-intel-misc \
    firmware-intel-sound firmware-mediatek firmware-nvidia-graphics; do
    if in_target apt-cache show "$opt_pkg" >/dev/null 2>&1 \
       && [ -n "$(in_target apt-cache policy "$opt_pkg" | awk '/Candidate:/{if($2!="(none)")print $2}')" ]; then
      in_target apt-get install -y -q --no-install-recommends "$opt_pkg" || log "note: optional $opt_pkg not installed"
    else
      log "note: optional $opt_pkg not available in enabled sections"
    fi
  done

  # Enable AppArmor and Snapd + register Flathub so both Snap & Flatpak work out of the box
  in_target systemctl enable apparmor.service snapd.socket snapd.service snapd.apparmor.service >/dev/null 2>&1 || true
  in_target sh -c '[ -e /snap ] || ln -s /var/lib/snapd/snap /snap' || true
  in_target flatpak remote-add --if-not-exists flathub https://dl.flathub.org/repo/flathub.flatpakrepo >/dev/null 2>&1 || log "note: flathub remote will register on first online boot"

  # Best-effort pre-install of @google/gemini-cli for out-of-the-box Google OAuth sign-in.
  if in_target sh -c 'command -v npm >/dev/null 2>&1'; then
    in_target npm install -g --no-audit --no-fund @google/gemini-cli || log "note: @google/gemini-cli will install on first Google sign-in"
  fi

  # Pre-install Google Chrome Stable (official Google .deb downloaded on build host)
  log "Installing Google Chrome Stable"
  if curl -fsSL -o "$MNT/tmp/google-chrome.deb" "https://dl.google.com/linux/direct/google-chrome-stable_current_amd64.deb"; then
    in_target apt-get install -y -q --no-install-recommends /tmp/google-chrome.deb
    in_target update-alternatives --set x-www-browser /usr/bin/google-chrome-stable || true
    rm -f "$MNT/tmp/google-chrome.deb"
  else
    die "failed to download Google Chrome Stable .deb"
  fi

  # Pre-install Proton VPN official Debian repo + desktop client + tray indicator
  log "Installing Proton VPN desktop client"
  PROTON_DEB="$(curl -fsSL 'https://repo.protonvpn.com/debian/dists/stable/main/binary-all/' \
    | grep -oE 'protonvpn-stable-release_[0-9.]+_all\.deb' | sort -V | tail -n 1 || true)"
  [ -n "$PROTON_DEB" ] || PROTON_DEB="protonvpn-stable-release_1.0.10_all.deb"
  if curl -fsSL -o "$MNT/tmp/protonvpn-release.deb" "https://repo.protonvpn.com/debian/dists/stable/main/binary-all/${PROTON_DEB}"; then
    in_target dpkg -i /tmp/protonvpn-release.deb
    rm -f "$MNT/tmp/protonvpn-release.deb"
    in_target apt-get update -q
    in_target apt-get install -y -q --no-install-recommends proton-vpn-gnome-desktop libayatana-appindicator3-1
  else
    die "failed to download Proton VPN repo package (${PROTON_DEB})"
  fi

  if [ -z "$DEBUG_PUBKEY" ]; then
    # Enable UFW firewall on release builds only so debug CI SSH tests are not blocked.
    if [ -f "$MNT/etc/ufw/ufw.conf" ]; then
      sed -i 's/^ENABLED=.*/ENABLED=yes/' "$MNT/etc/ufw/ufw.conf"
    fi
    in_target systemctl enable ufw >/dev/null 2>&1 || true
  fi

  date -u +%FT%TZ > "$MNT/etc/vixen-first-boot"
  log "Configuring first-boot autologin wizard (vixen-setup)"
  if ! in_target id vixen-setup >/dev/null 2>&1; then
    in_target useradd -m -s /bin/bash -G video,audio,netdev vixen-setup
    in_target passwd -d vixen-setup >/dev/null 2>&1 || true
  fi
  in_target groupadd -f autologin
  in_target usermod -aG autologin vixen-setup
  mkdir -p "$MNT/etc/lightdm/lightdm.conf.d"
  cat > "$MNT/etc/lightdm/lightdm.conf.d/50-vixen-firstboot.conf" <<'EOF'
[Seat:*]
autologin-user=vixen-setup
autologin-user-timeout=0
autologin-session=vixen-setup
EOF
  cat > "$MNT/etc/sudoers.d/vixen-setup" <<'EOF'
vixen-setup ALL=(root) NOPASSWD: /usr/local/sbin/vixen-setup-apply
EOF
  chmod 0440 "$MNT/etc/sudoers.d/vixen-setup"
fi

# --------------------------- kernel + GRUB -----------------------------------
log "Installing kernel and hybrid BIOS+UEFI GRUB"
in_target debconf-set-selections <<'EOF'
grub-efi-amd64 grub2/force_efi_extra_removable boolean true
grub-efi-amd64 grub2/update_nvram boolean false
EOF
in_target apt-get install -y -q --no-install-recommends \
  linux-image-amd64 grub-efi-amd64 grub-efi-amd64-signed shim-signed grub-pc-bin

# BIOS boot code goes into the IMAGE MBR + p1 bios_grub.
in_target grub-install --target=i386-pc --recheck "$LOOP"
# UEFI fallback path EFI/BOOT/BOOTX64.EFI with zero host NVRAM edits.
in_target grub-install --target=x86_64-efi --efi-directory=/boot/efi --bootloader-id=debian \
  --force-extra-removable --no-nvram --uefi-secure-boot --recheck
# Copy v2 GRUB wallpaper now that /boot/grub exists, then generate grub.cfg.
if [ "$PROFILE" = "full" ] && [ -f "$MNT/usr/share/vixen/wallpaper-v2.jpg" ]; then
  install -m 0644 "$MNT/usr/share/vixen/wallpaper-v2.jpg" "$MNT/boot/grub/vixen-v2.jpg"
fi
in_target update-grub

# ------------------------ optional debug access (CI/tests) -------------------
if [ -n "$DEBUG_PUBKEY" ]; then
  [ -f "$DEBUG_PUBKEY" ] || die "debug pubkey file not found: $DEBUG_PUBKEY"
  log "DEBUG BUILD: enabling key-only SSH for QEMU verification — never publish this image"
  in_target apt-get install -y -q --no-install-recommends openssh-server
  in_target useradd -m -s /bin/bash -G sudo vixen
  echo 'vixen:vixen' | in_target chpasswd
  mkdir -p "$MNT/etc/ssh/sshd_config.d"
  printf 'PasswordAuthentication no\nKbdInteractiveAuthentication no\nPermitRootLogin no\n' \
    > "$MNT/etc/ssh/sshd_config.d/10-vixen-debug.conf"
  install -d -m 700 "$MNT/home/vixen/.ssh"
  cp "$DEBUG_PUBKEY" "$MNT/home/vixen/.ssh/authorized_keys"
  chmod 600 "$MNT/home/vixen/.ssh/authorized_keys"
  in_target chown -R vixen:vixen /home/vixen/.ssh
  echo 'vixen ALL=(ALL) NOPASSWD:ALL' > "$MNT/etc/sudoers.d/vixen-debug"
  chmod 440 "$MNT/etc/sudoers.d/vixen-debug"
  rm -f "$MNT"/etc/ssh/ssh_host_*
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
rm -rf "$MNT"/var/lib/apt/lists/* "$MNT"/root/.npm "$MNT"/tmp/* "$MNT"/var/tmp/*

# --------------------------- factory Btrfs snapshot --------------------------
log "Creating factory clean Btrfs snapshot (0000-factory-base)"
btrfs subvolume snapshot -r "$MNT" "$MNT/.snapshots/0000-factory-base" >/dev/null
KVER="$(find "$MNT/boot" -maxdepth 1 -name 'vmlinuz-*' -printf '%f\n' | sort -V | tail -n 1 | sed 's/^vmlinuz-//')"
cat > "$MNT/.snapshots/0000-factory-base.meta.json" <<EOF
{
  "id": "0000-factory-base",
  "created_at": "$(date -u +%Y-%m-%dT%H:%M:%SZ)",
  "tag": "factory",
  "label": "Factory clean Vixen OS v2 (${VERSION} ${PROFILE})",
  "kernel": "${KVER}"
}
EOF

# ------------------------------ self-checks ----------------------------------
log "Running strict self-checks"
FAIL=0
chk() { if eval "$2"; then echo "  ok    $1"; else echo "  FAIL  $1"; FAIL=1; fi; }

# shellcheck disable=SC2034
E="$MNT/boot/efi/EFI"
chk "UEFI fallback loader EFI/BOOT/BOOTX64.EFI"  '[ -s "$E/BOOT/BOOTX64.EFI" ]'
chk "UEFI fallback grub EFI/BOOT/grubx64.efi"    '[ -s "$E/BOOT/grubx64.efi" ]'
chk "ESP grub.cfg references ROOT_UUID"          'grep -rqs "$ROOT_UUID" "$E"'
chk "BIOS core image in /boot/grub/i386-pc"      '[ -s "$MNT/boot/grub/i386-pc/core.img" ]'
chk "grub.cfg references rootflags=subvol=@"     'grep -qs "rootflags=subvol=@" "$MNT/boot/grub/grub.cfg"'
chk "grub.cfg references ROOT_UUID"              'grep -qs "$ROOT_UUID" "$MNT/boot/grub/grub.cfg"'
chk "grub.cfg has no console=ttyS"               '! grep -qs "console=ttyS" "$MNT/boot/grub/grub.cfg"'
chk "grub.cfg has no other OS entries"           '! grep -qsiE "menuentry .*(windows|ubuntu)" "$MNT/boot/grub/grub.cfg"'
chk "initramfs policy is MODULES=most"           'grep -qs "^MODULES=most" "$MNT/etc/initramfs-tools/conf.d/vixen-portable.conf"'
chk "machine-id is empty"                        '[ ! -s "$MNT/etc/machine-id" ]'
chk "no swap entry in /etc/fstab"                '! grep -qsE "^[^#].*\sswap\s" "$MNT/etc/fstab"'
chk "vixen-core installed via dpkg"              '[ "$(in_target dpkg-query -W -f="\${Status}" vixen-core 2>/dev/null)" = "install ok installed" ]'
chk "dirty cache cap configured"                 'grep -qs "vm.dirty_bytes = 67108864" "$MNT/etc/sysctl.d/60-vixen.conf"'
chk "fstrim.timer masked for USB safety"         '[ "$(readlink "$MNT/etc/systemd/system/fstrim.timer")" = /dev/null ]'
if [ "$PROFILE" = "full" ]; then
  for p in vixen-theme vixen-apps vixen-ai; do
    chk "$p installed via dpkg" '[ "$(in_target dpkg-query -W -f="\${Status}" '"$p"' 2>/dev/null)" = "install ok installed" ]'
  done
  for b in lightdm xfce4-session picom vixen-hud vixen-companion vixen-control vixen-setup vixen-setup-session vixen-execd vixen-power-menu vixen-topbar-island vixen-topbar-stats google-chrome-stable snap; do
    chk "program $b" 'in_target sh -c "command -v '"$b"' >/dev/null || [ -x /usr/sbin/'"$b"' ] || [ -x /usr/local/bin/'"$b"' ] || [ -x /usr/local/sbin/'"$b"' ]"'
  done
  chk "Xorg server installed"                      '[ -x "$MNT/usr/bin/Xorg" ] || [ -x "$MNT/usr/lib/xorg/Xorg" ]'
  chk "Vixen-CyberGlass GTK3 theme present"        '[ -s "$MNT/usr/share/themes/Vixen-CyberGlass/gtk-3.0/gtk.css" ]'
  chk "Vixen-CyberGlass XFWM4 theme present"       '[ -s "$MNT/usr/share/themes/Vixen-CyberGlass/xfwm4/themerc" ]'
  chk "Fox #4 companion asset present"             '[ -s "$MNT/usr/share/vixen/assets/vixen-fox-companion.png" ]'
  chk "Vixen logo asset present"                   '[ -s "$MNT/usr/share/vixen/assets/vixen-logo.png" ]'
  chk "lightdm default session is xfce"            'grep -qs "user-session=xfce" "$MNT/etc/lightdm/lightdm.conf.d/40-vixen-session.conf"'
  chk "vixen-execd.service enabled"              '[ -L "$MNT/etc/systemd/system/multi-user.target.wants/vixen-execd.service" ]'
  chk "first-boot flag present"                  '[ -e "$MNT/etc/vixen-first-boot" ]'
  chk "first-boot autologin configured"          'grep -qs "autologin-user=vixen-setup" "$MNT/etc/lightdm/lightdm.conf.d/50-vixen-firstboot.conf"'
  chk "first-boot sudoers valid"                 'in_target visudo -cf /etc/sudoers.d/vixen-setup >/dev/null'
  if [ -z "$DEBUG_PUBKEY" ]; then
    chk "release: ufw firewall enabled"            'grep -qs "^ENABLED=yes" "$MNT/etc/ufw/ufw.conf"'
    chk "release: no openssh-server"             '[ "$(in_target dpkg-query -W -f="\${Status}" openssh-server 2>/dev/null)" != "install ok installed" ]'
    chk "release: no debug user vixen"           '! in_target id vixen >/dev/null 2>&1'
  fi
fi
chk "factory snapshot 0000-factory-base exists"  '[ -d "$MNT/.snapshots/0000-factory-base" ]'

for sv in @ @home @snapshots @var-log; do
  chk "Btrfs subvolume $sv exists" 'btrfs subvolume list "$MNT" | grep -qE " path ${sv}$"'
done

INITRD="$(ls "$MNT"/boot/initrd.img-* 2>/dev/null | head -n 1 || true)"
KCONF="$(ls "$MNT"/boot/config-* 2>/dev/null | head -n 1 || true)"
if [ -n "$INITRD" ] && [ -n "$KCONF" ]; then
  LIST="$(in_target lsinitramfs "${INITRD#$MNT}")"
  echo "  initramfs: $(du -h "$INITRD" | cut -f1), $(grep -c '\.ko' <<<"$LIST") modules"
  for pair in \
    usb-storage:USB_STORAGE \
    uas:USB_UAS \
    xhci-pci:USB_XHCI_PCI \
    ehci-pci:USB_EHCI_PCI \
    ahci:SATA_AHCI \
    nvme:BLK_DEV_NVME \
    sdhci-pci:MMC_SDHCI_PCI \
    mmc_block:MMC_BLOCK \
    sd_mod:BLK_DEV_SD \
    btrfs:BTRFS_FS \
    dm-crypt:DM_CRYPT; do
    m="${pair%%:*}"
    c="${pair##*:}"
    alt="$(echo "$m" | tr '_-' '-_')"
    if grep -qE "/($m|$alt)\.ko" <<<"$LIST"; then
      echo "  ok    driver $m (module in initramfs)"
    elif grep -qs "^CONFIG_${c}=y" "$KCONF"; then
      echo "  ok    driver $m (built into kernel)"
    else
      echo "  FAIL  driver $m missing"
      FAIL=1
    fi
  done
else
  echo "  FAIL  initramfs or kernel config missing"
  FAIL=1
fi

[ "$FAIL" -eq 0 ] || die "self-checks failed"
log "BUILD_V2_DONE: $OUT_IMG"
