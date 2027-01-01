#!/usr/bin/env bash
# Vixen OS v2.0 — Cold QEMU Boot Smoke Tester (BIOS + UEFI).
# Boots disposable copies with cache=none so the host page cache cannot fake a PASS.
set -euo pipefail

IMAGE=""
SSH_KEY=""
TIMEOUT_SEC=240
RAM_MB=2048

usage() {
  cat <<'EOF'
Usage: test-qemu-boot.sh --image <path> --ssh-key <private-key-path> [--timeout <sec>]
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --image) IMAGE="$2"; shift 2 ;;
    --ssh-key) SSH_KEY="$2"; shift 2 ;;
    --timeout) TIMEOUT_SEC="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "FATAL: unknown option $1" >&2; usage; exit 2 ;;
  esac
done

[ -f "$IMAGE" ] || { echo "FATAL: image not found: $IMAGE" >&2; exit 1; }
[ -f "$SSH_KEY" ] || { echo "FATAL: ssh key not found: $SSH_KEY" >&2; exit 1; }
chmod 600 "$SSH_KEY"

find_ovmf() {
  for cand in \
    /usr/share/OVMF/OVMF_CODE_4M.fd \
    /usr/share/OVMF/OVMF_CODE.fd \
    /usr/share/ovmf/x64/OVMF_CODE.fd \
    /usr/share/edk2/ovmf/OVMF_CODE.fd; do
    [ -f "$cand" ] && { echo "$cand"; return 0; }
  done
  return 1
}

find_ovmf_vars() {
  for cand in \
    /usr/share/OVMF/OVMF_VARS_4M.fd \
    /usr/share/OVMF/OVMF_VARS.fd \
    /usr/share/ovmf/x64/OVMF_VARS.fd \
    /usr/share/edk2/ovmf/OVMF_VARS.fd; do
    [ -f "$cand" ] && { echo "$cand"; return 0; }
  done
  return 1
}

OVMF_CODE="$(find_ovmf || true)"
OVMF_VARS="$(find_ovmf_vars || true)"
[ -n "$OVMF_CODE" ] || { echo "FATAL: OVMF firmware not found" >&2; exit 1; }

ACCEL_ARGS=(-accel tcg)
if [ -r /dev/kvm ] && [ -w /dev/kvm ]; then
  ACCEL_ARGS=(-accel kvm -cpu host)
fi

WORK="$(mktemp -d /tmp/vixen-qemu-test.XXXXXX)"
cleanup() {
  set +e
  if [ -n "${QEMU_PID:-}" ]; then
    kill "$QEMU_PID" 2>/dev/null || true
    wait "$QEMU_PID" 2>/dev/null || true
  fi
  rm -rf "$WORK"
}
trap cleanup EXIT

run_mode() {
  local mode="$1"
  local port="$2"
  local disk="$WORK/${mode}.img"
  cp --sparse=always "$IMAGE" "$disk"

  local fw_args=()
  if [ "$mode" = "uefi" ]; then
    local vars="$WORK/OVMF_VARS_${mode}.fd"
    if [ -n "$OVMF_VARS" ]; then
      cp "$OVMF_VARS" "$vars"
      fw_args=(-drive "if=pflash,format=raw,readonly=on,file=$OVMF_CODE" -drive "if=pflash,format=raw,file=$vars")
    else
      fw_args=(-bios "$OVMF_CODE")
    fi
  fi

  echo "=== QEMU cold boot test: ${mode^^} (cache=none, port=${port}) ==="
  qemu-system-x86_64 \
    "${ACCEL_ARGS[@]}" \
    -m "$RAM_MB" -smp 2 -display none -vga std -serial "file:$WORK/${mode}-serial.log" \
    "${fw_args[@]}" \
    -drive "file=$disk,format=raw,cache=none,if=virtio" \
    -netdev "user,id=net0,hostfwd=tcp:127.0.0.1:${port}-:22" \
    -device virtio-net-pci,netdev=net0 \
    >/dev/null 2>&1 &
  QEMU_PID=$!

  local ssh_opts=(-i "$SSH_KEY" -p "$port" -o StrictHostKeyChecking=no -o UserKnownHostsFile=/dev/null -o ConnectTimeout=5 -o BatchMode=yes -o LogLevel=ERROR)
  local start
  start="$(date +%s)"
  local connected=0
  while [ $(( $(date +%s) - start )) -lt "$TIMEOUT_SEC" ]; do
    if ! kill -0 "$QEMU_PID" 2>/dev/null; then
      echo "FATAL: QEMU exited prematurely in $mode mode" >&2
      return 1
    fi
    if ssh "${ssh_opts[@]}" vixen@127.0.0.1 "true" 2>/dev/null; then
      connected=1
      break
    fi
    sleep 3
  done

  if [ "$connected" -ne 1 ]; then
    echo "FATAL: SSH timeout after ${TIMEOUT_SEC}s in $mode mode" >&2
    tail -n 40 "$WORK/${mode}-serial.log" 2>/dev/null || true
    kill "$QEMU_PID" 2>/dev/null || true
    wait "$QEMU_PID" 2>/dev/null || true
    QEMU_PID=""
    return 1
  fi

  ssh "${ssh_opts[@]}" vixen@127.0.0.1 'sudo bash -s' <<'REMOTE'
set -euo pipefail
FSTYPE="$(findmnt -no FSTYPE /)"
OPTS="$(findmnt -no OPTIONS /)"
echo "  root fstype=$FSTYPE opts=$OPTS"
[ "$FSTYPE" = "btrfs" ]
grep -q "zstd" <<<"$OPTS"
grep -q "noatime" <<<"$OPTS"

grep -q "zram0" /proc/swaps
echo "  ok    zram0 active"

systemctl is-active --quiet vixen-drive-guard.service
systemctl is-active --quiet vixen-hw-adapt.service
echo "  ok    vixen core services active"

# Drive Guard: another disk's error is ignored, the boot drive's error is not.
GUARD=/run/vixen-drive-guard.json
ROOT_PART="$(basename "$(findmnt -no SOURCE / | cut -d'[' -f1)")"
journalctl -u vixen-drive-guard.service -o cat --no-pager | grep "Watching boot drive: ${ROOT_PART%%[0-9]*}"
echo "<3>Buffer I/O error on dev fd0, logical block 0, async page read" >/dev/kmsg
sleep 3
journalctl -k -o cat --no-pager | grep "error.* dev fd0" | tail -n 1
grep -q '"status": "healthy"' "$GUARD" || { cat "$GUARD"; exit 5; }
echo "<3>Buffer I/O error on dev ${ROOT_PART}, logical block 1, lost async page write" >/dev/kmsg
sleep 3
grep -q '"status": "critical"' "$GUARD" || { cat "$GUARD"; exit 6; }
echo "  ok    drive-guard ignores other disks and flags $ROOT_PART"

VDISK="$(/usr/local/sbin/vixen-host-guard vixen-disk)"
echo "  ok    vixen-disk=$VDISK"
case "$VDISK" in /dev/vd*|/dev/sd*) ;; *) exit 1 ;; esac

set +e
/usr/local/sbin/vixen-host-guard check-command "apt-get autoremove --purge" >/dev/null
RC=$?
set -e
[ "$RC" -eq 10 ]
echo "  ok    host-guard blocked apt-get autoremove --purge (exit=$RC)"

/usr/local/sbin/vixen-snapshot list | grep -q "0000-factory-base"
echo "  ok    factory snapshot present"

/usr/local/sbin/vixen-update --help >/dev/null
echo "  ok    vixen-update CLI available"

if dpkg-query -W -f='${Status}' vixen-ai 2>/dev/null | grep -q "install ok installed"; then
  if ! systemctl is-active --quiet vixen-execd.service; then
    systemctl status vixen-execd.service --no-pager || true
    journalctl -u vixen-execd.service -n 30 --no-pager || true
    exit 3
  fi
  [ -S /run/vixen-execd.sock ]
  su -s /bin/bash vixen -c "/usr/local/bin/vixen-ai-ctl status" | grep -q '"ok": true'
  echo "  ok    vixen-execd active, socket accessible to sudo user vixen"
fi

if dpkg-query -W -f='${Status}' vixen-apps 2>/dev/null | grep -q "install ok installed"; then
  python3 -c "import sys; sys.path.insert(0, '/usr/lib'); import vixen_apps.i18n, vixen_apps.kits, vixen_ai.security, vixen_ai.gemini_client"
  echo "  ok    vixen_apps and vixen_ai modules import cleanly"
fi

if dpkg-query -W -f='${Status}' vixen-ai 2>/dev/null | grep -q "install ok installed"; then
  [ -x /usr/local/bin/vixen-companion ]
  [ -x /usr/local/bin/vixen-google-auth ]
  [ -x /usr/local/bin/vixen-app-drawer ]
  [ -x /usr/local/bin/vixen-avatar-picker ]
  [ -x /usr/local/bin/vixen-power-menu ]
  [ -x /usr/local/bin/vixen-launch-app ]
  [ -x /usr/local/bin/vixen-quick-controls ]
  [ -x /usr/local/bin/vixen-dock-mode ]
  [ -x /usr/local/bin/vixen-topbar-island ]
  [ -x /usr/local/bin/vixen-topbar-stats ]
  [ -x /usr/local/bin/mugshot ]
  [ -s /etc/skel/.face ]
  [ -s /usr/share/vixen/assets/vixen-fox-companion.png ]
  [ -s /usr/share/vixen/assets/avatars/fox-classic.png ]
  [ -s /usr/share/themes/Vixen-CyberGlass/gtk-3.0/gtk.css ]
  [ -f /usr/share/xfce4/panel/plugins/docklike.desktop ]
  [ -f /etc/systemd/user/vixen-companion.service ]
  [ -L /snap ] || [ -d /snap ]
  command -v google-chrome-stable >/dev/null
  command -v protonvpn-app >/dev/null
  command -v snap >/dev/null
  command -v flatpak >/dev/null
  dpkg-query -W proton-vpn-gnome-desktop libpam-systemd xfce4-genmon-plugin xfce4-clipman xfce4-docklike-plugin snapd apparmor flatpak xdg-desktop-portal-gtk >/dev/null
  /usr/local/bin/vixen-topbar-island | grep -q '<txt>'
  /usr/local/bin/vixen-topbar-stats | grep -q 'CPU'
  python3 -c "import gi; gi.require_version('Gdk', '3.0'); gi.require_version('Gtk', '3.0'); gi.require_version('PangoCairo', '1.0'); from gi.repository import Gdk, Gtk, PangoCairo"
  python3 -c "import xml.etree.ElementTree as ET; ET.parse('/etc/skel/.config/xfce4/xfconf/xfce-perchannel-xml/xfce4-panel.xml')"
  dpkg-query -W xfce4-pulseaudio-plugin xfce4-power-manager-plugins xfce4-xkb-plugin papirus-icon-theme >/dev/null
  command -v arecord >/dev/null
  echo "  ok    v2.2.0 Docklike, self-healing launchers, Snap+Flatpak, Fox watchdog, Quick Controls, Chrome, Proton VPN verified"
fi

if dpkg-query -W -f='${Status}' lightdm 2>/dev/null | grep -q "install ok installed"; then
  [ -x /usr/bin/Xorg ] || [ -x /usr/lib/xorg/Xorg ]
  WIZARD_OK=0
  for _i in $(seq 1 15); do
    if systemctl is-active --quiet lightdm.service \
       && pgrep -x Xorg >/dev/null 2>&1 \
       && pgrep -u vixen-setup -f '/usr/local/bin/vixen-setup' >/dev/null 2>&1; then
      WIZARD_OK=1
      break
    fi
    sleep 2
  done
  if [ "$WIZARD_OK" -ne 1 ]; then
    systemctl status lightdm.service --no-pager || true
    tail -n 60 /var/log/lightdm/lightdm.log /var/log/lightdm/x-0.log /tmp/vixen-setup-session.log /home/vixen-setup/.xsession-errors 2>/dev/null || true
    exit 4
  fi
  echo "  ok    lightdm.service active, Xorg running, and vixen-setup autologin wizard live"
fi
REMOTE

  ssh "${ssh_opts[@]}" vixen@127.0.0.1 'sudo systemctl poweroff' >/dev/null 2>&1 || true
  wait "$QEMU_PID" 2>/dev/null || true
  QEMU_PID=""
  echo "=== PASS: ${mode^^} ==="
}

run_mode bios 22221
run_mode uefi 22222
echo "ALL_QEMU_BOOT_TESTS_PASSED"
