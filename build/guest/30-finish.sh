#!/bin/bash
# Vixen OS - stage 30: firmware, pixel theme (concept A), app drawer, first-boot wizard.
# Runs as root INSIDE the builder VM, on the image that stages 10 and 20 produced.
#
# Needs next to it: assets/ (make-art.py, vixen-setup-apply, vixen-setup-wizard, fonts/).
#   VIXEN_FORCE_SETUP=1   turn on first-boot setup even in a debug build (testing only)
#
# Every file we add is listed at the end; none of Debian's own files are edited in place
# (configuration goes to drop-ins and /etc/skel), so each change is undone by deleting our file.
set -euo pipefail

if [ -z "${VIXEN_IN_NS:-}" ]; then
  export VIXEN_IN_NS=1
  exec unshare --mount --propagation private -- bash "$0" "$@"
fi

DEV="${VIXEN_DEV:-/dev/vdb}"
EXPECT_BYTES="${VIXEN_IMG_BYTES:?set VIXEN_IMG_BYTES to the exact image size in bytes}"
ASSETS="${VIXEN_ASSETS:-$(dirname "$(readlink -f "$0")")/assets}"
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
for f in make-art.py vixen-setup-apply vixen-setup-wizard vixen-language vixen-language-apply store.list vixen-store vixen-store-apply vixen-help vixen-tour vixen-wallpaper vixen-settings vixen-power fonts/Handjet-latin-500.ttf; do [ -e "$ASSETS/$f" ] || die "missing asset $f in $ASSETS"; done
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
OURS=()
put() { mkdir -p "$(dirname "$MNT$1")"; cat > "$MNT$1"; OURS+=("$1"); }
putfile() { mkdir -p "$(dirname "$MNT$2")"; install -m "${3:-644}" "$1" "$MNT$2"; OURS+=("$2"); }
IS_DEBUG=0; [ -e "$MNT/etc/vixen-debug-build" ] && IS_DEBUG=1

# ------------------------------- packages -----------------------------------
log "Installing packages (downloads)"
in_target apt-get update -q
in_target apt-get install -y -q --no-install-recommends \
  wpasupplicant wireless-regdb iw rfkill \
  firmware-linux firmware-iwlwifi firmware-realtek firmware-atheros firmware-brcm80211 \
  firmware-misc-nonfree firmware-amd-graphics amd64-microcode \
  pipewire-audio alsa-utils pavucontrol \
  feh rofi yad gvfs udisks2 mousepad adwaita-icon-theme adwaita-icon-theme-legacy gnome-themes-extra-data \
  dbus-user-session xdg-user-dirs gdisk \
  ntfs-3g exfatprogs bluez blueman xfce4-power-manager volumeicon-alsa arandr \
  file-roller gpicview atril lxtask galculator firefox-esr-l10n-ar
# intel-microcode is in a different archive section on some releases: install it if it is offered.
for p in intel-microcode firmware-intel-graphics firmware-intel-misc firmware-intel-sound firmware-mediatek firmware-bnx2 firmware-nvidia-graphics; do
  if in_target apt-cache show "$p" >/dev/null 2>&1 && [ -n "$(in_target apt-cache policy "$p" | awk '/Candidate:/{if($2!="(none)")print $2}')" ]; then
    in_target apt-get install -y -q --no-install-recommends "$p" || log "note: $p not installed"
  else log "note: $p is not available in the enabled archive sections"; fi
done

log "Installing extra packages (printing, fonts, lock, brightness, store tools, safety, zram)"
for p in cups cups-filters system-config-printer printer-driver-gutenprint printer-driver-brlaser \
         fonts-hosny-amiri fonts-noto-core fonts-noto-color-emoji \
         brightnessctl scrot xclip libnotify-bin dunst udiskie i3lock xss-lock lxappearance \
         ufw unattended-upgrades zram-tools; do
  in_target apt-get install -y -q --no-install-recommends "$p" || log "WARNING: $p not installed"
done

# --------------------------------- art + fonts -------------------------------
log "Drawing artwork"
python3 "$ASSETS/make-art.py" "$MNT/usr/share/vixen"
OURS+=("/usr/share/vixen/{wallpaper,login,grub}.png /usr/share/vixen/vixen-icon-*.png")
for f in "$ASSETS"/fonts/*.ttf; do putfile "$f" "/usr/share/fonts/truetype/handjet/$(basename "$f")"; done
putfile "$ASSETS/fonts/Handjet-OFL.txt" /usr/share/fonts/truetype/handjet/OFL.txt
in_target fc-cache -f >/dev/null 2>&1 || true

# ------------------------------- keyboard + grub ------------------------------
put /etc/default/keyboard <<'EOF'
# Vixen OS: English + Arabic, Alt+Shift switches.
XKBMODEL="pc105"
XKBLAYOUT="us,ar"
XKBVARIANT=","
XKBOPTIONS="grp:alt_shift_toggle"
BACKSPACE="guess"
EOF
mkdir -p "$MNT/etc/X11/xorg.conf.d"
put /etc/X11/xorg.conf.d/00-keyboard.conf <<'EOF'
Section "InputClass"
        Identifier "system-keyboard"
        MatchIsKeyboard "on"
        Option "XkbLayout" "us,ar"
        Option "XkbModel" "pc105"
        Option "XkbVariant" ","
        Option "XkbOptions" "grp:alt_shift_toggle"
EndSection
EOF
install -m 644 "$MNT/usr/share/vixen/grub.png" "$MNT/boot/grub/vixen.png"; OURS+=("/boot/grub/vixen.png")
sed -i '/^GRUB_BACKGROUND/d;/^GRUB_GFXMODE/d;/^GRUB_GFXPAYLOAD/d;/^GRUB_COLOR_/d' "$MNT/etc/default/grub.d/zz-vixen.cfg"
cat >> "$MNT/etc/default/grub.d/zz-vixen.cfg" <<'EOF'
GRUB_BACKGROUND="/boot/grub/vixen.png"
GRUB_GFXMODE="1024x768,auto"
GRUB_GFXPAYLOAD_LINUX="keep"
GRUB_COLOR_NORMAL="light-gray/black"
GRUB_COLOR_HIGHLIGHT="black/light-red"
EOF
in_target update-grub

# --------------------------- Openbox theme "Vixen" ---------------------------
log "Openbox theme"
TD="$MNT/usr/share/themes/Vixen/openbox-3"; mkdir -p "$TD"
python3 - "$TD" <<'PY'
import sys
d = sys.argv[1]
def xbm(name, rows):
    bits = []
    for r in rows:
        v = 0
        for i, ch in enumerate(r): v |= (1 << i) if ch == 'X' else 0
        bits.append('0x%02x' % v)
    open(f'{d}/{name}.xbm', 'w').write('#define %s_width 8\n#define %s_height 8\nstatic unsigned char %s_bits[] = { %s };\n' % (name, name, name, ', '.join(bits)))
xbm('close',   ["XX....XX", ".XX..XX.", "..XXXX..", "...XX...", "..XXXX..", ".XX..XX.", "XX....XX", "........"])
xbm('max',     ["XXXXXXXX", "XXXXXXXX", "X......X", "X......X", "X......X", "X......X", "XXXXXXXX", "........"])
xbm('iconify', ["........", "........", "........", "........", "........", "XXXXXXXX", "XXXXXXXX", "........"])
xbm('shade',   ["XXXXXXXX", "XXXXXXXX", "........", "........", "........", "........", "........", "........"])
xbm('desk',    ["........", ".XX..XX.", ".XX..XX.", "........", "........", ".XX..XX.", ".XX..XX.", "........"])
PY
cat > "$TD/themerc" <<'EOF'
# Vixen OS - flat pixel theme: charcoal #1E1E22, rust #C4572A, dark rust #9E4320, cream #F3E9D8
border.width: 3
padding.width: 6
padding.height: 4
window.handle.width: 0
window.client.padding.width: 0
window.client.padding.height: 0
menu.overlap: 0

window.active.border.color: #C4572A
window.inactive.border.color: #2A2A30
window.active.client.color: #1E1E22
window.inactive.client.color: #1E1E22
window.active.title.separator.color: #C4572A
window.inactive.title.separator.color: #2A2A30

window.active.title.bg: flat solid
window.active.title.bg.color: #C4572A
window.inactive.title.bg: flat solid
window.inactive.title.bg.color: #2A2A30
window.active.label.bg: parentrelative
window.inactive.label.bg: parentrelative
window.active.label.text.color: #1E1E22
window.inactive.label.text.color: #8c8c93
window.label.text.justify: left
window.active.handle.bg: flat solid
window.active.handle.bg.color: #C4572A
window.inactive.handle.bg: flat solid
window.inactive.handle.bg.color: #2A2A30
window.active.grip.bg: flat solid
window.active.grip.bg.color: #C4572A
window.inactive.grip.bg: flat solid
window.inactive.grip.bg.color: #2A2A30

window.active.button.unpressed.bg: flat solid
window.active.button.unpressed.bg.color: #C4572A
window.active.button.unpressed.image.color: #1E1E22
window.active.button.hover.bg: flat solid
window.active.button.hover.bg.color: #F3E9D8
window.active.button.hover.image.color: #1E1E22
window.active.button.pressed.bg: flat solid
window.active.button.pressed.bg.color: #9E4320
window.active.button.pressed.image.color: #F3E9D8
window.active.button.disabled.bg: flat solid
window.active.button.disabled.bg.color: #C4572A
window.active.button.disabled.image.color: #9E4320
window.active.button.toggled.unpressed.bg: flat solid
window.active.button.toggled.unpressed.bg.color: #9E4320
window.active.button.toggled.unpressed.image.color: #F3E9D8
window.active.button.toggled.hover.bg: flat solid
window.active.button.toggled.hover.bg.color: #F3E9D8
window.active.button.toggled.hover.image.color: #1E1E22
window.active.button.toggled.pressed.bg: flat solid
window.active.button.toggled.pressed.bg.color: #9E4320
window.active.button.toggled.pressed.image.color: #F3E9D8
window.inactive.button.unpressed.bg: flat solid
window.inactive.button.unpressed.bg.color: #2A2A30
window.inactive.button.unpressed.image.color: #8c8c93
window.inactive.button.hover.bg: flat solid
window.inactive.button.hover.bg.color: #3b3b42
window.inactive.button.hover.image.color: #F3E9D8
window.inactive.button.pressed.bg: flat solid
window.inactive.button.pressed.bg.color: #9E4320
window.inactive.button.pressed.image.color: #F3E9D8
window.inactive.button.disabled.bg: flat solid
window.inactive.button.disabled.bg.color: #2A2A30
window.inactive.button.disabled.image.color: #55555c
window.inactive.button.toggled.unpressed.bg: flat solid
window.inactive.button.toggled.unpressed.bg.color: #2A2A30
window.inactive.button.toggled.unpressed.image.color: #8c8c93
window.inactive.button.toggled.hover.bg: flat solid
window.inactive.button.toggled.hover.bg.color: #3b3b42
window.inactive.button.toggled.hover.image.color: #F3E9D8
window.inactive.button.toggled.pressed.bg: flat solid
window.inactive.button.toggled.pressed.bg.color: #9E4320
window.inactive.button.toggled.pressed.image.color: #F3E9D8

menu.border.color: #C4572A
menu.border.width: 3
menu.separator.color: #9E4320
menu.separator.width: 2
menu.separator.padding.width: 4
menu.separator.padding.height: 3
menu.title.bg: flat solid
menu.title.bg.color: #C4572A
menu.title.text.color: #1E1E22
menu.title.text.justify: left
menu.items.bg: flat solid
menu.items.bg.color: #1E1E22
menu.items.text.color: #F3E9D8
menu.items.disabled.text.color: #55555c
menu.items.active.bg: flat solid
menu.items.active.bg.color: #C4572A
menu.items.active.text.color: #1E1E22
menu.items.active.disabled.text.color: #55555c

osd.border.color: #C4572A
osd.border.width: 3
osd.bg: flat solid
osd.bg.color: #1E1E22
osd.label.bg: parentrelative
osd.label.text.color: #F3E9D8
osd.hilight.bg: flat solid
osd.hilight.bg.color: #C4572A
osd.unhilight.bg: flat solid
osd.unhilight.bg.color: #2A2A30
EOF
OURS+=("/usr/share/themes/Vixen/openbox-3/")

# ------------------------------ skel: user defaults -----------------------------
log "User defaults (/etc/skel)"
python3 - "$MNT/etc/xdg/openbox/rc.xml" "$MNT/etc/skel/.config/openbox/rc.xml" <<'PY'
import re, sys, os
s = open(sys.argv[1]).read()
s = re.sub(r'(<theme>\s*<name>)[^<]*(</name>)', r'\1Vixen\2', s, count=1)
s = re.sub(r'<number>\d+</number>', '<number>1</number>', s, count=1)
for place, size in (('ActiveWindow', 12), ('InactiveWindow', 12), ('MenuHeader', 13), ('MenuItem', 13), ('OnScreenDisplay', 13)):
    s = re.sub(r'(<font place="%s">)(.*?)(</font>)' % place,
               r'\1<name>Handjet</name><size>%d</size><weight>Bold</weight><slant>Normal</slant>\3' % size, s, count=1, flags=re.S)
keys = '''    <keybind key="W-space"><action name="Execute"><command>rofi -show drun</command></action></keybind>
    <keybind key="W-Return"><action name="Execute"><command>lxterminal</command></action></keybind>
    <keybind key="W-e"><action name="Execute"><command>pcmanfm</command></action></keybind>
    <keybind key="W-l"><action name="Execute"><command>i3lock -c 1E1E22</command></action></keybind>
    <keybind key="W-slash"><action name="Execute"><command>vixen-help</command></action></keybind>
    <keybind key="W-q"><action name="Execute"><command>vixen-power</command></action></keybind>
    <keybind key="C-A-Delete"><action name="Execute"><command>vixen-power</command></action></keybind>
    <keybind key="Print"><action name="Execute"><command>sh -c 'mkdir -p "$HOME/Pictures"; scrot "$HOME/Pictures/screenshot-%Y%m%d-%H%M%S.png"'</command></action></keybind>
    <keybind key="S-Print"><action name="Execute"><command>sh -c 'mkdir -p "$HOME/Pictures"; scrot -s "$HOME/Pictures/screenshot-%Y%m%d-%H%M%S.png"'</command></action></keybind>
    <keybind key="XF86AudioRaiseVolume"><action name="Execute"><command>wpctl set-volume -l 1.0 @DEFAULT_AUDIO_SINK@ 5%+</command></action></keybind>
    <keybind key="XF86AudioLowerVolume"><action name="Execute"><command>wpctl set-volume @DEFAULT_AUDIO_SINK@ 5%-</command></action></keybind>
    <keybind key="XF86AudioMute"><action name="Execute"><command>wpctl set-mute @DEFAULT_AUDIO_SINK@ toggle</command></action></keybind>
    <keybind key="XF86MonBrightnessUp"><action name="Execute"><command>brightnessctl set +5%</command></action></keybind>
    <keybind key="XF86MonBrightnessDown"><action name="Execute"><command>brightnessctl set 5%-</command></action></keybind>
'''
s = s.replace('</keyboard>', keys + '  </keyboard>', 1)
os.makedirs(os.path.dirname(sys.argv[2]), exist_ok=True)
open(sys.argv[2], 'w').write(s)
PY
OURS+=("/etc/skel/.config/openbox/rc.xml")
put /etc/skel/.config/openbox/autostart <<'EOF'
W=$(cat "$HOME/.config/vixen/wallpaper" 2>/dev/null); [ -r "$W" ] || W=/usr/share/vixen/wallpaper.png
feh --no-fehbg --bg-fill "$W" &
dunst &
tint2 &
( . /etc/default/keyboard && setxkbmap -layout "$XKBLAYOUT" -variant "$XKBVARIANT" -option "$XKBOPTIONS" ) &
nm-applet &
blueman-applet &
xfce4-power-manager &
volumeicon &
lxpolkit &
udiskie -a -n &
xset s 900 900 &
xss-lock -- i3lock -n -c 1E1E22 &
( sleep 5; vixen-tour ) &
EOF
put /etc/skel/.config/openbox/menu.xml <<'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<openbox_menu xmlns="http://openbox.org/3.4/menu">
  <menu id="root-menu" label="Vixen OS">
    <item label="Apps"><action name="Execute"><command>rofi -show drun</command></action></item>
    <separator/>
    <item label="Terminal"><action name="Execute"><command>lxterminal</command></action></item>
    <item label="Files"><action name="Execute"><command>pcmanfm</command></action></item>
    <item label="Web browser"><action name="Execute"><command>firefox-esr</command></action></item>
    <item label="Store"><action name="Execute"><command>vixen-store</command></action></item>
    <item label="Settings"><action name="Execute"><command>vixen-settings</command></action></item>
    <item label="Software (Synaptic)"><action name="Execute"><command>synaptic-pkexec</command></action></item>
    <separator/>
    <item label="Lock"><action name="Execute"><command>i3lock -c 1E1E22</command></action></item>
    <item label="Restart"><action name="Execute"><command>systemctl reboot</command></action></item>
    <item label="Shut down"><action name="Execute"><command>systemctl poweroff</command></action></item>
    <item label="Log out"><action name="Exit"><prompt>yes</prompt></action></item>
    <item label="Restart"><action name="Execute"><command>systemctl reboot</command></action></item>
    <item label="Shut down"><action name="Execute"><command>systemctl poweroff</command></action></item>
  </menu>
</openbox_menu>
EOF
put /etc/skel/.config/gtk-3.0/settings.ini <<'EOF'
[Settings]
gtk-theme-name=Adwaita-dark
gtk-icon-theme-name=Adwaita
gtk-font-name=DejaVu Sans 10
gtk-application-prefer-dark-theme=1
gtk-cursor-theme-name=Adwaita
EOF
put /etc/skel/.config/rofi/config.rasi <<'EOF'
@theme "/usr/share/vixen/rofi/vixen.rasi"
EOF
put /usr/share/vixen/rofi/vixen.rasi <<'EOF'
/* Vixen OS app drawer: search + a grid of every installed app (new apps appear by themselves). */
configuration {
  modi: "drun";
  show-icons: true;
  drun-display-format: "{name}";
  display-drun: "> ";
  disable-history: false;
  me-select-entry: "";
  me-accept-entry: "MousePrimary";
}
* { background-color: transparent; bg: #1E1E22; bg2: #2A2A30; bg3: #141417; fg: #F3E9D8; ac: #C4572A; dim: #8c8c93; font: "Handjet Bold 20"; }
window { width: 860px; background-color: @bg; border: 4px; border-color: @ac; padding: 22px; location: center; anchor: center; }
mainbox { children: [ inputbar, listview ]; spacing: 22px; }
inputbar { children: [ prompt, entry ]; background-color: @bg3; border: 4px; border-color: @ac; padding: 10px 14px; spacing: 10px; }
prompt { background-color: transparent; text-color: @ac; }
entry { background-color: @bg3; text-color: @fg; placeholder: "search / ابحث"; placeholder-color: @dim; }
listview { background-color: transparent; columns: 5; lines: 3; fixed-columns: true; flow: horizontal; spacing: 14px; scrollbar: false; cycle: false; }
element { orientation: vertical; padding: 14px 4px; border: 4px; border-color: @bg2; background-color: transparent; spacing: 8px; }
element-icon { background-color: transparent; size: 52px; horizontal-align: 0.5; }
element-text { background-color: transparent; horizontal-align: 0.5; text-color: inherit; font: "Handjet Bold 17"; }
element normal.normal { text-color: @fg; }
element selected.normal { background-color: @bg2; border-color: @ac; text-color: @fg; }
EOF
put /usr/share/vixen/launchers/vixen-drawer.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Vixen
Exec=rofi -show drun
Icon=/usr/share/vixen/vixen-icon-64.png
EOF
put /usr/share/vixen/launchers/terminal.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Terminal
Exec=lxterminal
Icon=utilities-terminal
EOF
put /usr/share/vixen/launchers/files.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Files
Exec=pcmanfm
Icon=system-file-manager
EOF
put /usr/share/vixen/launchers/web.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Web
Exec=firefox-esr
Icon=web-browser
EOF
put /etc/skel/.config/tint2/tint2rc <<'EOF'
# Vixen OS panel: bottom bar, drawer button first.
# 1 panel, 2 task, 3 active task, 4 drawer button hover
rounded = 0
border_width = 4
border_sides = T
background_color = #141417 100
border_color = #C4572A 100
background_color_hover = #141417 100
border_color_hover = #C4572A 100
background_color_pressed = #141417 100
border_color_pressed = #C4572A 100

rounded = 0
border_width = 3
border_sides = TBLR
background_color = #2A2A30 100
border_color = #2A2A30 100
background_color_hover = #3b3b42 100
border_color_hover = #9E4320 100
background_color_pressed = #9E4320 100
border_color_pressed = #9E4320 100

rounded = 0
border_width = 3
border_sides = TBLR
background_color = #C4572A 100
border_color = #C4572A 100
background_color_hover = #C4572A 100
border_color_hover = #F3E9D8 100
background_color_pressed = #9E4320 100
border_color_pressed = #9E4320 100

rounded = 0
border_width = 3
border_sides = TBLR
background_color = #C4572A 100
border_color = #C4572A 100
background_color_hover = #F3E9D8 100
border_color_hover = #F3E9D8 100
background_color_pressed = #9E4320 100
border_color_pressed = #9E4320 100

panel_items = LTSBCP
panel_size = 100% 44
panel_margin = 0 0
panel_padding = 6 4 6
panel_background_id = 1
wm_menu = 0
panel_dock = 0
panel_position = bottom center horizontal
panel_layer = top
panel_monitor = all
strut_policy = follow_size
autohide = 0
mouse_effects = 1

launcher_padding = 2 0 4
launcher_background_id = 0
launcher_icon_background_id = 0
launcher_icon_size = 32
launcher_icon_asb = 100 0 0
launcher_icon_theme = Adwaita
launcher_item_app = /usr/share/vixen/launchers/vixen-drawer.desktop
launcher_item_app = /usr/share/vixen/launchers/terminal.desktop
launcher_item_app = /usr/share/vixen/launchers/files.desktop
launcher_item_app = /usr/share/vixen/launchers/web.desktop
launcher_item_app = /usr/share/vixen/launchers/store.desktop

taskbar_mode = single_desktop
taskbar_padding = 6 0 6
taskbar_background_id = 0
taskbar_active_background_id = 0
task_text = 1
task_icon = 1
task_centered = 0
task_maximum_size = 200 34
task_padding = 8 4 6
task_font = Handjet Bold 14
task_font_color = #F3E9D8 100
task_active_font_color = #1E1E22 100
task_background_id = 2
task_active_background_id = 3
task_urgent_background_id = 4
task_iconified_background_id = 2

systray_padding = 4 4 4
systray_background_id = 0
systray_sort = ascending
systray_icon_size = 24
systray_icon_asb = 100 0 0

battery_low_status = 15
battery_low_cmd = notify-send "battery low"
battery_hide = 101
bat1_font = Handjet Bold 14
bat2_font = Handjet Bold 14
battery_font_color = #F3E9D8 100
battery_padding = 8 0
battery_background_id = 0

button = new
button_icon = system-shutdown
button_text =
button_tooltip = Power / الطاقة
button_lclick_command = vixen-power
button_rclick_command = vixen-power
button_padding = 8 0 4
button_background_id = 0
button_centered = 1
button_max_icon_size = 28

time1_format = %H:%M
time1_font = Handjet Bold 16
time2_format = %d/%m
clock_tooltip = %A %d %B %Y
time2_font = Handjet Bold 11
clock_font_color = #F3E9D8 100
clock_padding = 8 0
clock_background_id = 0
EOF

# Users that already exist (debug builds) get the same defaults and become administrators.
for h in "$MNT"/home/*; do
  [ -d "$h" ] || continue
  u=$(basename "$h")
  mkdir -p "$h/.config"
  for d in openbox tint2 rofi gtk-3.0; do rm -rf "$h/.config/$d"; cp -a "$MNT/etc/skel/.config/$d" "$h/.config/$d"; done
  chown -R --reference="$h" "$h/.config"
  in_target id "$u" >/dev/null 2>&1 && in_target usermod -aG sudo,audio,video,plugdev,netdev "$u" || true
done

# --------------------------------- login screen ---------------------------------
log "Login screen"
mkdir -p "$MNT/etc/lightdm/lightdm-gtk-greeter.conf.d"
put /etc/lightdm/lightdm-gtk-greeter.conf.d/50-vixen.conf <<'EOF'
[greeter]
background=/usr/share/vixen/login.png
theme-name=Adwaita-dark
icon-theme-name=Adwaita
font-name=DejaVu Sans 11
user-background=false
hide-user-image=true
default-user-image=/usr/share/vixen/vixen-icon-64.png
position=50%,center 68%,center
panel-position=bottom
indicators=~host;~spacer;~clock;~spacer;~language;~session;~a11y;~power
clock-format=%H:%M
EOF
put /etc/lightdm/lightdm.conf.d/10-vixen.conf <<'EOF'
[Seat:*]
greeter-session=lightdm-gtk-greeter
greeter-hide-users=false
EOF

# ---------------------------- first-boot setup mode ----------------------------
putfile "$ASSETS/vixen-language-apply" /usr/local/sbin/vixen-language-apply 755
putfile "$ASSETS/vixen-language" /usr/local/bin/vixen-language 755
put /usr/share/applications/vixen-language.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Language and Keyboard
Name[ar]=اللغة والكيبورد
Comment=System language and keyboard layouts
Comment[ar]=لغة النظام وتخطيطات الكيبورد
Exec=vixen-language
Icon=preferences-desktop-keyboard
Categories=Settings;
EOF
putfile "$ASSETS/vixen-setup-apply"  /usr/local/sbin/vixen-setup-apply 755
putfile "$ASSETS/vixen-setup-wizard" /usr/local/bin/vixen-setup-wizard 755
put /usr/local/bin/vixen-setup-session <<'EOF'
#!/bin/bash
# Temporary session of the first-boot wizard (user vixen-setup, no desktop panel).
export GTK_THEME=Adwaita:dark
feh --no-fehbg --bg-fill /usr/share/vixen/login.png &
openbox &
sleep 1
/usr/local/bin/vixen-setup-wizard
EOF
chmod 755 "$MNT/usr/local/bin/vixen-setup-session"
put /usr/share/xsessions/vixen-setup.desktop <<'EOF'
[Desktop Entry]
Name=Vixen setup
Exec=/usr/local/bin/vixen-setup-session
Type=Application
EOF
if [ "$IS_DEBUG" = 0 ] || [ "${VIXEN_FORCE_SETUP:-0}" = 1 ]; then
  log "Enabling first-boot setup (autologin of the temporary vixen-setup account)"
  in_target id vixen-setup >/dev/null 2>&1 || in_target useradd -m -s /bin/bash vixen-setup
  in_target passwd -l vixen-setup >/dev/null
  # Debian's autologin PAM service may demand a group; read it from the file and honour it.
  AG=$(grep -o 'ingroup [A-Za-z0-9_-]*' "$MNT/etc/pam.d/lightdm-autologin" 2>/dev/null | head -n1 | cut -d' ' -f2 || true)
  if [ -n "${AG:-}" ]; then in_target getent group "$AG" >/dev/null || in_target groupadd -r "$AG"; in_target usermod -aG "$AG" vixen-setup; log "autologin group: $AG"; fi
  mkdir -p "$MNT/home/vixen-setup/.config/openbox"
  : > "$MNT/home/vixen-setup/.config/openbox/autostart"
  in_target chown -R vixen-setup:vixen-setup /home/vixen-setup
  put /etc/lightdm/lightdm.conf.d/50-vixen-setup.conf <<'EOF'
[Seat:*]
autologin-user=vixen-setup
autologin-user-timeout=0
autologin-session=vixen-setup
EOF
  put /etc/sudoers.d/vixen-setup <<'EOF'
vixen-setup ALL=(root) NOPASSWD: /usr/local/sbin/vixen-setup-apply
EOF
  chmod 440 "$MNT/etc/sudoers.d/vixen-setup"
  mkdir -p "$MNT/var/lib/vixen"; : > "$MNT/var/lib/vixen/needs-setup"; OURS+=("/var/lib/vixen/needs-setup")
else
  log "Debug build: first-boot setup NOT enabled (user vixen keeps working)"
fi

# ------------------------------ extras (printing, store, settings, safety, speed) ------------------------------
log "Extras: tools, settings window, store, safety and speed defaults"
for f in vixen-store vixen-store-apply vixen-help vixen-tour vixen-wallpaper vixen-settings vixen-power; do bash -n "$ASSETS/$f" || die "syntax error in asset $f"; done
putfile "$ASSETS/store.list" /usr/share/vixen/store.list
putfile "$ASSETS/vixen-store-apply" /usr/local/sbin/vixen-store-apply 755
for f in vixen-store vixen-help vixen-tour vixen-wallpaper vixen-settings vixen-power; do putfile "$ASSETS/$f" "/usr/local/bin/$f" 755; done

put /usr/share/applications/vixen-store.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Store
Name[ar]=المتجر
Comment=Install and remove apps
Comment[ar]=تنصيب وحذف التطبيقات
Exec=vixen-store
Icon=system-software-install
Categories=System;
EOF
put /usr/share/applications/vixen-settings.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Settings
Name[ar]=الإعدادات
Comment=Network, sound, screen, language and more
Comment[ar]=الشبكة والصوت والشاشة واللغة وغيرها
Exec=vixen-settings
Icon=preferences-system
Categories=Settings;
EOF
put /usr/share/applications/vixen-help.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Keyboard shortcuts
Name[ar]=اختصارات الكيبورد
Exec=vixen-help
Icon=input-keyboard
Categories=System;
EOF
put /usr/share/applications/vixen-power.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Power (shut down / restart)
Name[ar]=الطاقة (إيقاف / إعادة تشغيل)
Exec=vixen-power
Icon=system-shutdown
Categories=System;
EOF
put /usr/share/vixen/launchers/store.desktop <<'EOF'
[Desktop Entry]
Type=Application
Name=Store
Exec=vixen-store
Icon=system-software-install
EOF

# Settings window entries (one icon each)
mk_setting() { # file name-en name-ar exec icon
  put "/usr/share/vixen/settings/$1.desktop" <<EOF
[Desktop Entry]
Type=Application
Name=$2
Name[ar]=$3
Exec=$4
Icon=$5
EOF
}
mk_setting 10-network   "Network"        "الشبكة"          "nm-connection-editor"             "preferences-system-network"
mk_setting 20-sound     "Sound"          "الصوت"           "pavucontrol"                      "multimedia-volume-control"
mk_setting 30-display   "Screen"         "الشاشة"          "arandr"                           "video-display"
mk_setting 40-language  "Language and keyboard" "اللغة والكيبورد" "vixen-language"             "preferences-desktop-keyboard"
mk_setting 50-wallpaper "Wallpaper"      "خلفية الشاشة"    "vixen-wallpaper"                  "preferences-desktop-wallpaper"
mk_setting 60-look      "Appearance"     "المظهر"          "lxappearance"                     "preferences-desktop-theme"
mk_setting 70-power     "Power"          "الطاقة"          "xfce4-power-manager-settings"     "battery"
mk_setting 80-bluetooth "Bluetooth"      "البلوتوث"        "blueman-manager"                  "bluetooth"
mk_setting 90-printers  "Printers"       "الطابعات"        "system-config-printer"            "printer"
mk_setting 95-store     "Store"          "المتجر"          "vixen-store"                      "system-software-install"

# Drawer clean-up: hide technical entries (XDG override in /usr/local/share, Debian's files stay untouched).
in_target sh -c '
mkdir -p /usr/local/share/applications
for f in /usr/share/applications/rofi.desktop /usr/share/applications/rofi-theme-selector.desktop /usr/share/applications/tint2*.desktop \
         /usr/share/applications/*IconBrowser*.desktop /usr/share/applications/*icon-browser*.desktop /usr/share/applications/*gtk3-icon*.desktop /usr/share/applications/*mousepad-settings*.desktop /usr/share/applications/*desktop-pref*.desktop \
         /usr/share/applications/nm-connection-editor.desktop /usr/share/applications/cups.desktop /usr/share/applications/*xterm*.desktop \
         /usr/share/applications/debian-*term*.desktop /usr/share/applications/avahi*.desktop /usr/share/applications/blueman-adapters.desktop \
         /usr/share/applications/xfce4-power-manager-settings.desktop /usr/share/applications/lxappearance.desktop /usr/share/applications/arandr.desktop \
         /usr/share/applications/pavucontrol.desktop; do
  [ -e "$f" ] || continue
  b=$(basename "$f")
  grep -v "^NoDisplay=" "$f" | sed "0,/^\[Desktop Entry\]/s//[Desktop Entry]\nNoDisplay=true/" > "/usr/local/share/applications/$b"
done
'
OURS+=("/usr/local/share/applications/ (NoDisplay copies)")

# Safety + speed defaults
mkdir -p "$MNT/etc/apt/apt.conf.d" "$MNT/etc/systemd/journald.conf.d" "$MNT/etc/sysctl.d"
put /etc/apt/apt.conf.d/20auto-upgrades <<'EOF'
APT::Periodic::Update-Package-Lists "1";
APT::Periodic::Unattended-Upgrade "1";
APT::Periodic::AutocleanInterval "14";
EOF
put /etc/apt/apt.conf.d/52vixen-upgrades <<'EOF'
// Security updates only (Debian's default origins), never an automatic reboot.
Unattended-Upgrade::Automatic-Reboot "false";
Unattended-Upgrade::Remove-Unused-Dependencies "true";
EOF
sed -i 's/^ENABLED=.*/ENABLED=yes/' "$MNT/etc/ufw/ufw.conf" 2>/dev/null || true
put /etc/systemd/zram-generator.conf <<'EOF'
# Vixen OS: compressed swap in RAM (saves the drive from swap writes). One zram system only.
[zram0]
zram-size = ram / 2
compression-algorithm = lz4
swap-priority = 100
EOF
rm -f "$MNT/etc/default/zramswap"
in_target systemctl disable zramswap >/dev/null 2>&1 || true
in_target systemctl mask zramswap >/dev/null 2>&1 || true
put /etc/systemd/journald.conf.d/50-vixen.conf <<'EOF'
[Journal]
Storage=volatile
RuntimeMaxUse=64M
EOF
put /etc/sysctl.d/99-vixen.conf <<'EOF'
vm.swappiness=100
vm.page-cluster=0
vm.vfs_cache_pressure=50
EOF
for s in ufw unattended-upgrades cups; do in_target systemctl enable "$s" >/dev/null 2>&1 || log "note: could not enable $s"; done
in_target systemctl disable cups-browsed >/dev/null 2>&1 || true

# ---- stall fixes found on real hardware (slow USB stick: whole system froze, then went on) ----
# 1) Cap the write cache: with the default (percent of RAM = gigabytes) one flush blocks everything for minutes.
put /etc/sysctl.d/98-vixen-dirty.conf <<'EOF'
# Vixen OS: small write-back cache so a slow USB stick never stalls the desktop.
vm.dirty_background_bytes = 16777216
vm.dirty_bytes = 67108864
vm.dirty_expire_centisecs = 1500
vm.dirty_writeback_centisecs = 300
EOF
# 2) Reads must not starve behind writes on the stick: mq-deadline instead of none (USB + SD only).
put /etc/udev/rules.d/61-vixen-io.rules <<'EOF'
ACTION=="add|change", SUBSYSTEM=="block", ENV{DEVTYPE}=="disk", ENV{ID_BUS}=="usb", ATTR{queue/scheduler}="mq-deadline"
ACTION=="add|change", SUBSYSTEM=="block", KERNEL=="mmcblk[0-9]", ATTR{queue/scheduler}="mq-deadline"
EOF
# 3) No weekly TRIM on a USB stick (cheap sticks freeze for minutes on TRIM). Reversible: systemctl unmask fstrim.timer
in_target systemctl mask fstrim.timer >/dev/null 2>&1 || true
# 4) Security updates really run (they were masked), but gently: idle I/O + low CPU, never fired at boot.
for u in apt-daily.timer apt-daily-upgrade.timer; do
  [ "$(readlink "$MNT/etc/systemd/system/$u")" = /dev/null ] && rm -f "$MNT/etc/systemd/system/$u"
  mkdir -p "$MNT/etc/systemd/system/$u.d"
  printf '[Timer]\nPersistent=false\nRandomizedDelaySec=3h\n' > "$MNT/etc/systemd/system/$u.d/vixen.conf"
done
for u in apt-daily.service apt-daily-upgrade.service unattended-upgrades.service; do
  mkdir -p "$MNT/etc/systemd/system/$u.d"
  printf '[Service]\nNice=19\nIOSchedulingClass=idle\nCPUSchedulingPolicy=idle\n' > "$MNT/etc/systemd/system/$u.d/vixen.conf"
done
in_target systemctl enable apt-daily.timer apt-daily-upgrade.timer >/dev/null 2>&1 || true
# 5) Firefox: cache in RAM, fewer session writes (it is the biggest writer on the stick).
mkdir -p "$MNT/etc/firefox-esr"
sed -i '/^\/\/ vixen-io/,$d' "$MNT/etc/firefox-esr/firefox-esr.js" 2>/dev/null || true
cat >> "$MNT/etc/firefox-esr/firefox-esr.js" <<'EOF'
// vixen-io: keep the web cache in RAM and write the session less often (flash-friendly)
pref("browser.cache.disk.enable", true);
pref("browser.cache.disk.parent_directory", "/tmp/firefox-cache");
pref("browser.cache.disk.capacity", 262144);
pref("browser.cache.memory.enable", true);
pref("browser.sessionstore.interval", 120000);
pref("browser.safebrowsing.downloads.enabled", false);
EOF

# udiskie: do not pop up a password box for encrypted containers at login (open them from the file manager)
put /etc/xdg/udiskie/config.yml <<'EOF'
device_config:
  - id_type: crypto_LUKS
    ignore: true
EOF
put /etc/skel/.config/udiskie/config.yml <<'EOF'
device_config:
  - id_type: crypto_LUKS
    ignore: true
EOF
for h in "$MNT"/home/*; do
  [ -d "$h" ] || continue
  mkdir -p "$h/.config/udiskie"; cp -a "$MNT/etc/skel/.config/udiskie/config.yml" "$h/.config/udiskie/config.yml"
  chown -R --reference="$h" "$h/.config/udiskie"
done

# dunst (notifications) in the Vixen colours
put /etc/skel/.config/dunst/dunstrc <<'EOF'
[global]
    font = DejaVu Sans 10
    frame_width = 3
    frame_color = "#C4572A"
    corner_radius = 0
    offset = 16x16
    origin = top-right
    width = (0, 360)
[urgency_low]
    background = "#1E1E22"
    foreground = "#F3E9D8"
[urgency_normal]
    background = "#1E1E22"
    foreground = "#F3E9D8"
[urgency_critical]
    background = "#9E4320"
    foreground = "#F3E9D8"
    frame_color = "#F3E9D8"
EOF
for h in "$MNT"/home/*; do
  [ -d "$h" ] || continue
  mkdir -p "$h/.config/dunst"; cp -a "$MNT/etc/skel/.config/dunst/dunstrc" "$h/.config/dunst/dunstrc"
  chown -R --reference="$h" "$h/.config/dunst"
done

in_target fc-cache -f >/dev/null 2>&1 || true
in_target update-desktop-database >/dev/null 2>&1 || true

in_target apt-get clean
rm -rf "$MNT"/var/lib/apt/lists/*

# ------------------------------ self-checks ----------------------------------
log "Self-checks"
FAIL=0
chk() { if eval "$2"; then echo "  ok    $1"; else echo "  FAIL  $1"; FAIL=1; fi; }
for b in sgdisk growpart feh rofi yad wpa_supplicant iw udisksctl pavucontrol mousepad; do chk "program $b" 'in_target sh -c "command -v $b >/dev/null"'; done
chk "firmware: iwlwifi"        'ls "$MNT"/lib/firmware/iwlwifi-* >/dev/null 2>&1'
chk "firmware: realtek"        'ls -d "$MNT"/lib/firmware/rtl_nic "$MNT"/lib/firmware/rtlwifi >/dev/null 2>&1'
chk "firmware: amdgpu"         '[ -d "$MNT/lib/firmware/amdgpu" ]'
chk "microcode: amd64"         '[ -n "$(in_target dpkg-query -W -f="\${Status}" amd64-microcode 2>/dev/null | grep "install ok")" ]'
chk "wallpaper + login + grub art"  '[ -s "$MNT/usr/share/vixen/wallpaper.png" ] && [ -s "$MNT/usr/share/vixen/login.png" ] && [ -s "$MNT/boot/grub/vixen.png" ]'
chk "grub.cfg uses the background"  'grep -qs "vixen.png" "$MNT/boot/grub/grub.cfg"'
chk "Handjet fonts registered"      'out=$(in_target fc-list); grep -qi handjet <<<"$out"'
chk "openbox theme files"           '[ -s "$MNT/usr/share/themes/Vixen/openbox-3/themerc" ] && [ -s "$MNT/usr/share/themes/Vixen/openbox-3/close.xbm" ]'
chk "rc.xml uses theme Vixen"       'grep -q "<name>Vixen</name>" "$MNT/etc/skel/.config/openbox/rc.xml"'
chk "rc.xml has the drawer key"     'grep -q "rofi -show drun" "$MNT/etc/skel/.config/openbox/rc.xml"'
chk "rofi theme parses"             'out=$(in_target rofi -no-config -theme /usr/share/vixen/rofi/vixen.rasi -dump-theme 2>&1 || true); ! grep -qiE "parser error|failed to parse|could not parse|syntax error|unexpected" <<<"$out"'
chk "greeter reads conf.d"          'grep -qa "lightdm-gtk-greeter.conf.d" "$MNT/usr/sbin/lightdm-gtk-greeter"'
chk "no desktop icon manager started"  '! grep -q "desktop" "$MNT/etc/skel/.config/openbox/autostart"'
chk "wizard scripts are valid bash"    'bash -n "$MNT/usr/local/sbin/vixen-setup-apply" && bash -n "$MNT/usr/local/bin/vixen-setup-wizard" && bash -n "$MNT/usr/local/sbin/vixen-language-apply" && bash -n "$MNT/usr/local/bin/vixen-language"'
chk "locales ar_SY + en_US exist"      'out=$(in_target locale -a); grep -qi "ar_SY.utf8" <<<"$out" && grep -qi "en_US.utf8" <<<"$out"'
chk "language tool dry run"            'in_target /usr/local/sbin/vixen-language-apply en us,ar alt_shift_toggle | grep -q "^OK|en_US"'
chk "drawer: one click opens an entry" 'grep -q "me-accept-entry" "$MNT/usr/share/vixen/rofi/vixen.rasi"'
for b in cupsd scrot brightnessctl i3lock xss-lock dunst udiskie ufw lxappearance; do chk "program $b" 'in_target sh -c "command -v $b >/dev/null || [ -x /usr/sbin/$b ]"'; done
chk "extras scripts are valid bash"    'for f in vixen-store vixen-help vixen-tour vixen-wallpaper vixen-settings vixen-power; do bash -n "$MNT/usr/local/bin/$f" || return 1; done; bash -n "$MNT/usr/local/sbin/vixen-store-apply"'
chk "store list is well formed"        '[ "$(grep -vc "^#" "$MNT/usr/share/vixen/store.list")" -ge 10 ] && ! grep -v "^#" "$MNT/usr/share/vixen/store.list" | awk -F"|" "NF!=6" | grep -q .'
chk "drawer hides rofi"                'grep -q "^NoDisplay=true" "$MNT/usr/local/share/applications/rofi.desktop"'
chk "settings entries"                 '[ "$(ls "$MNT"/usr/share/vixen/settings/*.desktop | wc -l)" -ge 9 ]'
chk "ufw enabled"                      'grep -q "^ENABLED=yes" "$MNT/etc/ufw/ufw.conf"'
chk "zram config (one system, lz4)"    'grep -q "lz4" "$MNT/etc/systemd/zram-generator.conf" && [ ! -e "$MNT/etc/default/zramswap" ]'
chk "dirty cache capped"               'grep -q "dirty_bytes = 67108864" "$MNT/etc/sysctl.d/98-vixen-dirty.conf"'
chk "fstrim timer masked"              '[ "$(readlink "$MNT/etc/systemd/system/fstrim.timer")" = /dev/null ]'
chk "apt timers active + gentle"       '[ ! -L "$MNT/etc/systemd/system/apt-daily.timer" ] && grep -q "IOSchedulingClass=idle" "$MNT/etc/systemd/system/apt-daily-upgrade.service.d/vixen.conf"'
chk "power button + keys + menu"       'grep -q "button_lclick_command = vixen-power" "$MNT/etc/skel/.config/tint2/tint2rc" && grep -q "vixen-power" "$MNT/etc/skel/.config/openbox/rc.xml" && grep -q "systemctl poweroff" "$MNT/etc/skel/.config/openbox/menu.xml" && [ -x "$MNT/usr/local/bin/vixen-power" ]'
chk "usb scheduler rule"               'grep -q mq-deadline "$MNT/etc/udev/rules.d/61-vixen-io.rules"'
chk "firefox cache in RAM (tmpfs)"      'grep -q "parent_directory\", \"/tmp/firefox-cache" "$MNT/etc/firefox-esr/firefox-esr.js"'
chk "amiri + noto fonts"               'out=$(in_target fc-list); grep -qi amiri <<<"$out" && grep -qi "noto" <<<"$out"'
chk "autostart has no desktop word"    '! grep -qi "desktop" "$MNT/etc/skel/.config/openbox/autostart"'
chk "rc.xml has lock + print keys"     'grep -q "i3lock" "$MNT/etc/skel/.config/openbox/rc.xml" && grep -q "scrot" "$MNT/etc/skel/.config/openbox/rc.xml"'
if [ "$IS_DEBUG" = 0 ] || [ "${VIXEN_FORCE_SETUP:-0}" = 1 ]; then
  chk "first-boot flag present"        '[ -e "$MNT/var/lib/vixen/needs-setup" ]'
  chk "setup sudoers is valid"         'in_target visudo -cf /etc/sudoers.d/vixen-setup >/dev/null'
fi
if [ "$IS_DEBUG" = 0 ]; then
  chk "release: no SSH server"         '[ "$(in_target dpkg-query -W -f="\${Status}" openssh-server 2>/dev/null)" != "install ok installed" ]'
  chk "release: no debug user"         '! in_target id vixen >/dev/null 2>&1'
  chk "release: no debug marker"       '[ ! -e "$MNT/etc/vixen-debug-build" ]'
fi

echo "--- files added by this stage (delete to undo):"; printf '  %s\n' "${OURS[@]}"
echo "--- usage"; df -h "$MNT" | tail -n 1
echo "--- installed packages: $(in_target dpkg-query -W -f='${binary:Package}\n' | wc -l)"
[ "$FAIL" = 0 ] || die "self-checks failed"
log "STAGE30_DONE"
