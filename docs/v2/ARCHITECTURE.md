# Vixen OS v2.0 — Architecture Blueprint

> **AI-Native Portable Debian 13 OS — Full System Control via Gemini with Instant Btrfs Rollback & Host Isolation**

---

## ليش عملنا إعادة تصميم كاملة (v2.0)؟

النسخة الأولى (`v0.1.0-rc1`) أثبتت إن الفكرة بتشتغل (Debian 13 محمول بيقلّع BIOS + UEFI)، بس ما كانت مريحة للاعتماد اليومي: سكربت `30-finish.sh` واحد ضخم (864 سطر)، واجهات `yad` متفرقة، ما في تحديثات لـ Vixen نفسه بدون إعادة حرق الفلاشة، وما في شبكة أمان إذا تحديث أو أمر خرّب شي.

**Vixen OS v2.0** يعيد البناء من الصفر بهندسة نظيفة وقابلة للتطوير:
- **حزم `.deb` حقيقية** + مستودع APT مجاني على GitHub Pages للتحديث المباشر.
- **نظام ملفات Btrfs بضغط `zstd:3`** لسرعة أعلى عالفلاشة + **Snapshots وتراجع فوري**.
- **سطح مكتب XFCE 4.20 + Picom** بهوية بصرية زجاجية موحّدة (شوف [`DESIGN-SYSTEM.md`](DESIGN-SYSTEM.md)).
- **طبقة ذكاء اصطناعي متكاملة (`vixen-ai`)** بتعطي Gemini صلاحيات كاملة عالنظام مع **4 حواجز أمان معمارية** ما بتعيقو بس بتحمي جهازك المضيف وفلاشة النظام.

---

## 1. Non-Negotiable Engineering Constraints (Carried Over from v0.1)

1. **The host computer is never modified.** GRUB installs with `--force-extra-removable --no-nvram --uefi-secure-boot` only. Zero NVRAM entries, zero writes to host internal disks.
2. **Full Debian 13 (`trixie`) install** (64-bit only), never live + persistence.
3. **Generic initramfs (`MODULES=most`)** with explicit verification of USB, NVMe, AHCI, SD/MMC, and filesystem drivers so the drive boots across different vendors and ages.
4. **Reversible system changes.** All Vixen components are installed as proper `.deb` packages instead of mutating Debian package files in place.
5. **Never run `apt-get autoremove --purge`.** Package removals are explicit by exact name only.
6. **Mandatory media testing** before writing to any physical USB/SD card (`tools/media-test` + `tools/flash`).
7. **Free and open-source tools only.** Zero paid requirements.
8. **No automatic or scheduled backups.** Snapshots are local CoW checkpoints triggered before mutating AI/system actions or on explicit user request.

---

## 2. Partition & Storage Architecture (GPT + Btrfs `zstd:3` + LUKS2)

```text
Removable Drive (GPT)
├─ p1  1 MiB      bios_grub     EF02    Legacy BIOS boot on GPT
├─ p2  512 MiB    VIXEN-ESP     EF00    FAT32 UEFI fallback (EFI/BOOT/BOOTX64.EFI)
├─ p3  vixen-root Btrfs         8300    compress=zstd:3,noatime,space_cache=v2
│   ├─ @          → /
│   ├─ @home      → /home
│   ├─ @snapshots → /.snapshots         instant CoW rollback points
│   └─ @var-log   → /var/log            (journald stays volatile in RAM)
└─ p4  vixen-vault LUKS2        8300    created at first boot on remaining space
                                        (nofail,timeout=30 in /etc/crypttab)
```

### Why Btrfs + `zstd:3` on USB/SD Flash?
- Flash/SD cards are bottlenecked by low random 4K IOPS (~272 IOPS measured in v0.1).
- Transparent `zstd:3` compression cuts bytes read and written by roughly 35–50%, reducing flash wear and improving real-world responsiveness.
- Subvolume snapshots take <1 second and enable both **1-click rollback inside the AI HUD** and **boot-time rollback straight from GRUB** if an update or command breaks boot.

### Flash-Friendly Tuning (Preserved & Packaged in `vixen-core`)
- `noatime` on mounts; `/tmp` on `tmpfs`; `journald` volatile with `RuntimeMaxUse=48M`.
- `zram` swap (`ram / 2`, `lz4`, priority `100`) — zero swap partition on flash.
- `udev` rule scoped strictly to `usb` and `mmcblk*` disks (`rotational=0`, `scheduler=none`, `read_ahead_kb=1024`).
- `sysctl`: `vm.swappiness=100`, `vm.page-cluster=0`, `vm.vfs_cache_pressure=50`, `vm.dirty_expire_centisecs=3000`.
- `crypttab` includes `nofail,timeout=30` so a queued passphrase prompt never hangs `systemctl stop`.

---

## 3. Desktop Stack & User Experience

| Layer | Technology | Rationale |
|---|---|---|
| Window Manager / DE | **XFCE 4.20** | Rock-solid on old BIOS & modern UEFI, Intel/AMD/NVIDIA, light (~350–450 MB RAM), native HiDPI, audio, Wi-Fi, Bluetooth, Thunar |
| Compositor | **Picom (`xrender` default)** | Rounded `12px` corners, crisp shadows, subtle glass opacity without choking older GPUs |
| Login | **LightDM + GTK Greeter** | Official v2 wallpaper + centered dark glass card |
| Native Vixen Apps | **Python 3 + GTK 3/4 + `vixen.css`** | Replaces scattered `yad` shell dialogs with one unified **Vixen Control Center** & RTL-clean **First-Boot Wizard** |
| Command HUD | **`Super + Space`** | Centered glass overlay combining instant app launching, offline quick commands, and the live **Vixen AI** agent |

---

## 4. Vixen AI Control Plane (`vixen-ai`)

> **Full-System Gemini Controller with Instant Btrfs Rollback & Host Isolation**

### 4.1 Free Authentication Options (User Chooses at First Boot)
1. **Google Account OAuth (via official `gemini-cli`)** — no API key copying, no credit card.
2. **Free Gemini API Key (Google AI Studio)** — direct function calling, screenshot vision, and lower latency.
3. **Offline Fallback** — `Super + Space` always works as a local launcher + direct system command bar; optional `llama.cpp` model stored inside `vixen-vault`.

All tokens, API keys, and portable AI memory live **strictly inside the encrypted `vixen-vault` (or locked local USB store)** — zero traces left on the host computer.

### 4.2 Full System + Desktop Control
- **`vixen-execd` (Privileged Execution Daemon):**
  - Listens on `/run/vixen-execd.sock` with Unix peer-UID verification.
  - Exposes full system capabilities to Gemini: root shell commands, `apt` package management, `systemd` services, filesystem editing, network configuration, and hardware inspection.
  - Streams live structured steps (`0% → 100%`) back to the HUD timeline.
- **Desktop & Vision Layer:**
  - On-demand screen capture (`scrot`) for UI troubleshooting.
  - Window management and input automation (`wmctrl`, `xdotool`).
  - Live telemetry feed (CPU, RAM, battery, USB devices, recent kernel warnings).

### 4.3 Three Selectable Autonomy Modes (Top Bar Switch)

| Mode | Color | Behavior |
|---|---|---|
| **⚡ Full-Auto** | `#F15A24` | Executes full system commands (including `root`) directly with zero per-step confirmation, showing live timeline progress |
| **🛡️ Guarded** | `#F4A261` | Full power, with preview and 1-click approval before root or mutating commands |
| **🔒 Read-Only** | `#00B4D8` | Diagnostics, log inspection, and Q&A only — zero system mutations |

### 4.4 Four Silent Architectural Guardrails (Active Even in Full-Auto)
1. **Automatic Btrfs Checkpoint (`vixen-snapshot`):** Taken automatically before every mutating AI task (<1 s). Enables 1-click **Rollback** inside the HUD and boot rollback via GRUB.
2. **Host Disk Protection Wall:** Hard-blocks writes to any block device whose parent disk is **not** the booted Vixen USB disk, blocks `efibootmgr`/NVRAM writes, blocks wiping `ESP`/`bios_grub`/LUKS headers, and blocks `apt autoremove --purge`. Host disk writes require explicit **Rescue Mode** unlock.
3. **Instant Kill Switch (`Super + Esc`):** Terminates any running AI command tree immediately, paired with a `#F15A24` Stop button in the HUD.
4. **Indirect Prompt Injection Guard:** Marks external untrusted content (fetched web pages, external files) as *tainted*; if a task influenced by tainted data tries to run privileged mutations or send data from `vixen-vault` over the network, `vixen-execd` pauses and asks explicit user confirmation.

---

## 5. Flagship Portable Features

- **Hardware Doctor:** Because a portable drive meets new hardware every boot, scans `lspci`, `lsusb`, `dmesg`, audio, Wi-Fi, and display DPI, then proposes and applies targeted fixes with an automatic snapshot.
- **Vixen Drive Guard:** Lightweight background watcher monitoring kernel logs for `I/O error` and `lost async page write` on the drive Vixen booted from (other host disks are ignored), alerting the user immediately before silent media corruption spreads.
- **Rescue Mode:** Boot Vixen on an unbootable PC and let Gemini diagnose the internal drive **read-only by default** (writes blocked unless explicitly unlocked).
- **Vixen Vault:** One-click unlock/lock for `p4` LUKS2 encrypted storage, auto-locking on screen lock.
- **Auto Hardware Adapt:** Adjusts display scaling/DPI, touchpad tap-to-click, and default audio sink automatically on every new host machine.

---

## 6. Modular Debian Packaging & Free CI Pipeline

### Packages (`packages/`)
| Package | Responsibility |
|---|---|
| `vixen-core` | Btrfs/snapshot helpers, flash tuning drop-ins, `zram`, `udev` rules, `crypttab` helpers, Drive Guard, host disk protection policy |
| `vixen-theme` | Official v2 wallpaper, `tokens.json`, `vixen.css`, Picom config, GRUB/Plymouth/LightDM/XFCE visual identity |
| `vixen-apps` | First-Boot Wizard, Vixen Control Center, Store & Kits manager, Hardware Doctor UI |
| `vixen-ai` | `vixen-execd` daemon, Gemini OAuth/API bridge, `Super + Space` Command HUD, autonomy mode switcher, prompt-injection guard |

### In-Place Updates & Build Pipeline (`build/v2/`)
- Built into real `.deb` files via `packages/build-debs.sh`.
- Published to a free **GitHub Pages APT repository** so existing USB drives update via standard `apt upgrade` without re-flashing.
- Automated **GitHub Actions CI**: build `.deb`s → assemble Debian 13 Btrfs image with `mmdebstrap` → QEMU boot smoke test (BIOS + UEFI) → publish `.img.xz` + `SHA256SUMS`.

---

## 7. Execution Roadmap

| Phase | Scope | Exit Criteria |
|---|---|---|
| **1 — Foundation (current)** | Git branch `v2`, Design System, Architecture Blueprint, `.deb` scaffolds, `CHANGELOG.md` | Reviewed & approved by Tarek |
| **2 — Core & Builder** | `vixen-core` scripts + Btrfs `zstd:3` image builder + GitHub Actions CI | Image builds cleanly & boots BIOS + UEFI in QEMU |
| **3 — Desktop & Apps** | `vixen-theme` full integration + First-Boot Wizard + Vixen Control Center | Clean RTL/LTR UI matching v2 design system |
| **4 — Vixen AI** | `vixen-execd` + Command HUD + Gemini integration + 4 guardrails + Hardware Doctor | Full-Auto/Guarded/Read-Only verified with Btrfs rollback |
| **5 — Hardware & Release** | Real-hardware boots (modern UEFI + older BIOS), README & `v2.0.0` release | Tag & merge `v2` → `main` |
