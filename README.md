<!-- TANA-LAB-BRAND-V2-START -->
<p align="center">
  <img src="https://raw.githubusercontent.com/tareknahas85-star/tareknahas85-star/main/assets/banners/vixen-os.png" alt="Vixen OS — TaNa Lab" width="100%">
</p>

<p align="center">
  <a href="https://github.com/tareknahas85-star"><img src="https://img.shields.io/badge/TaNa_Lab-Open_Source-0B192C?style=for-the-badge&logo=github&logoColor=00B4D8" alt="TaNa Lab"></a>
  <a href="https://www.youtube.com/@tanalabtech"><img src="https://img.shields.io/badge/YouTube-Channel-F15A24?style=for-the-badge&logo=youtube&logoColor=white" alt="YouTube Channel"></a>
  <a href="https://github.com/tareknahas85-star/Vixen-OS/releases/latest"><img src="https://img.shields.io/badge/Download-Latest_Release-00B4D8?style=for-the-badge&logo=github&logoColor=white" alt="Latest Release"></a>
</p>
<!-- TANA-LAB-BRAND-V2-END -->

<h1 align="center">Vixen OS v2.2.0</h1>

<p align="center">
  <b>AI-Native Portable Debian 13 on a USB Stick — Interactive Fox #4 Companion, Full Gemini Control & Instant Btrfs Rollback</b><br>
  <b>نظام Debian 13 محمول عالفلاشة مع الثعلب التفاعلي وتحكم كامل عبر Gemini وتراجع فوري بـ Btrfs</b>
</p>

<p align="center">
  <a href="#whats-new-in-v210">What's New</a> &nbsp;·&nbsp;
  <a href="#english">English</a> &nbsp;·&nbsp;
  <a href="#arabic">بالعربي (شامي)</a> &nbsp;·&nbsp;
  <a href="CHANGELOG.md">Changelog</a>
</p>

<p align="center">
  <img src="docs/screenshots/06-fox-ai-popup.png" alt="Vixen OS v2.1.2 — Option B Dynamic Island Top Bar, Live Telemetry & Style 1 Spotlight Fox #4" width="90%">
</p>

## Screenshots / لقطات شاشة حقيقية

> All screenshots below were captured directly from the live **`vixen-os-2.1.2-full.img.xz`** release running in QEMU — zero mockups.

| Live Desktop & Transparent Fox #4 | Native Cyber-Glass Power Menu |
| :---: | :---: |
| ![Vixen OS Live Desktop & Fox #4](docs/screenshots/01-desktop-fox-ai.png) | ![Vixen OS Cyber-Glass Power Menu](docs/screenshots/07-power-menu.png) |
| **Modern App Drawer (`Super + D`)** | **Control Center & Snap Store (`Super + S`)** |
| ![Vixen OS App Drawer](docs/screenshots/02-app-drawer.png) | ![Vixen OS Control Center](docs/screenshots/03-control-center.png) |
| **Fox #4 Avatar Studio (7 Poses)** | **First-Boot Bilingual Setup Wizard** |
| ![Vixen OS Fox Avatar Studio](docs/screenshots/04-avatar-studio.png) | ![Vixen OS First-Boot Setup Wizard](docs/screenshots/05-setup-wizard.png) |

---

## What's New in v2.1.0

| Area | Earlier (`v2.0.0`) | **Vixen OS v2.1.0** |
|---|---|---|
| **Top Bar** | Basic panel clock & controls | **Option B Ultra-Slim Dynamic Island** — Drive Guard dot, Time, Day, Date, cached weather, **live `CPU%` / `RAM` / `SD/USB R/W` / `NET ↓/↑` telemetry**, clipboard (`Super + V`), `AR/EN`, and circular `#F15A24` Power button |
| **Fox #4 AI Popup** | Full frosted card | **Style 1 Minimal Spotlight Pill** — transparent outer shell, glowing pill bar (`✦`, `🎤`, `✂`, `📷`, send orb), 4 circular icon orbs (Mode / Snapshot / Update / Settings), on-demand reply bubble |
| **Power & Restart** | Restart blocked in XFCE | **Fixed Restart/Shutdown** (`libpam-systemd` + Polkit `login1`/`xfsm` rules) + native **Cyber-Glass Power Menu** (`Lock`, `Suspend`, `Restart`, `Shutdown`, `Logout`) |
| **App Ecosystem** | `apt` + Chrome + Proton VPN | Added **Snap Store** (`snapd` + `apparmor` + `/snap/bin`), Snap search/install inside **Control Center**, and Snap discovery in **App Drawer** (`~110 MB` smaller image by removing duplicate `firefox-esr`) |

---

<a id="english"></a>

## English

**Vixen OS** is a real, full **Debian 13 ("trixie")** installation on a USB stick or SD card (named after the 1984 *Osborne Vixen* portable computer). Plug it into almost any 64-bit BIOS or UEFI PC, boot your own desktop, files, and encrypted vault — and leave zero trace on the host machine.

### Interactive Fox #4 Companion & Vixen AI (`vixen-ai`)
Click **Fox #4** (or press **`Super + Space`**) to open its inline frosted popup — no bulky window. It speaks Levantine Shami Arabic and English (rendered cleanly via `PangoCairo` RTL), supports **Google Gemini API keys (`AIza...`)**, **Google Account (`gemini-cli` OAuth)**, and fast **offline intents** (battery, storage, Wi-Fi, brightness, snapshots, Chrome, Proton VPN, avatar studio, app drawer, updates).

- **Voice Commands (`🎤`)** — record directly from your mic and send audio straight to Google Gemini.
- **Region Screenshot Crop (`✂️`)** — select any area on screen and attach it straight to Fox #4.
- **Memory & Multi-Step Agentic Loop** — remembers the last 12 messages and executes up to 4 sequential tool steps automatically.
- **Auto-Update Alerts** — silently checks GitHub Pages for newer Vixen OS `.deb` releases and offers 1-click installation.
- **3 Autonomy Modes:** **⚡ Full-Auto** (default, `#F15A24`), **🛡️ Guarded** (`#F4A261`), **🔒 Read-Only** (`#00B4D8`).

**Four silent architectural guardrails stay active even in Full-Auto:**
1. **Automatic Btrfs checkpoint** before every mutating AI task + 1-click **Rollback** (and boot rollback in GRUB).
2. **Host Disk Protection Wall (`vixen-host-guard`)** — blocks writes to host internal disks, UEFI NVRAM, Vixen `p1`/`p2` boot partitions, and `apt autoremove --purge`.
3. **Instant Kill Switch (`Super + Esc`)** — terminates the active command tree immediately.
4. **Indirect Prompt-Injection & Exfiltration Guard** — flags untrusted external content and pauses before mutating or sending vault/secret data over the network.

### Core Packages (`packages/`)
- **`vixen-core`** — Flash-friendly tuning (`zram`, volatile `journald`, USB/MMC `udev` rules), `vixen-host-guard`, `vixen-drive-guard`, `vixen-snapshot`, `vixen-vault`, `vixen-hw-adapt`, `vixen-update` (direct HTTPS updates from GitHub Pages with SHA-256 verification + automatic Btrfs snapshot), and GRUB snapshot menu.
- **`vixen-theme`** — Official v2 wallpaper, `tokens.json`, `vixen.css`, `Vixen-CyberGlass` GTK3 & transparent XFWM4 theme, LightDM/Lock screen styling, `AR/EN` (`Alt + Shift`) keyboard config + `xkb` panel indicator, 7 Fox #4 avatar poses, and `vixen-lock`.
- **`vixen-apps`** — Native Python/GTK3 **First-Boot Wizard** (`vixen-setup`), **Control Center** (`vixen-control` with inline Gemini API key box, DPI 100%/125%/150%, keyboard & language settings), **App Drawer** (`vixen-app-drawer`), **Fox Avatar Studio** (`vixen-avatar-picker`, linked as `mugshot`), curated **Store & Kits**, and **Privacy Mode** (`vixen-privacy`).
- **`vixen-ai`** — `vixen-execd` audited daemon (root for system commands, `runuser` for desktop/XFCE settings), `vixen-google-auth`, Gemini API/OAuth/audio/offline bridge, `vixen-ai-ctl` CLI, and **Fox #4** (`vixen-companion`).

### Build, Verify & Flash
On Windows (easiest — **no terminal needed**):
1. Download **`Vixen-Installer.exe`** from the [Latest Release page](https://github.com/tareknahas85-star/Vixen-OS/releases/latest).
2. Plug in a **16 GB+** USB drive or SD card, select it, and click **Start Install**. It health-checks the drive, downloads & verifies the image with resumable parallel chunks, streams `.img.xz` directly onto the stick with full read-back verification, and says **Done!**.

From source (CLI):
```bash
# Run local unit tests (Windows or Linux)
python -m unittest discover -s tests -v

# Build all 4 .deb packages (Linux / CI / WSL)
bash packages/build-debs.sh

# Build bootable Btrfs zstd:3 image (core or full; full includes Chrome & Proton VPN)
sudo bash build/v2/build-image.sh --profile full --size-gb 10

# Cold-boot verification in QEMU (BIOS + UEFI, cache=none)
bash build/v2/test-qemu-boot.sh --image out/vixen-test.img --ssh-key /tmp/test_key

# Update an installed Vixen OS USB drive directly from GitHub (no re-flashing needed)
sudo vixen-update check
sudo vixen-update apply
```

### Keyboard Shortcuts
| Keys | Action |
|---|---|
| `Super + Space` | Toggle Fox #4 AI Popup |
| `Super + A` | Fox #4 AI Popup with screenshot vision |
| `Super + D` | Modern App Drawer |
| `Super + Q` | Quick Controls (Volume, Brightness, Night Light, VPN, Dock Mode) |
| `Super + V` | Clipboard History (`xfce4-clipman`) |
| `Super + Arrows` | Smart Window Snapping (Left / Right / Maximize / Minimize) |
| `Super + Esc` | Instant AI Kill Switch |
| `Super + S` | Vixen Control Center |
| `Super + E` | File Manager (Thunar) |
| `Super + Enter` | Terminal |
| `Super + L` | Lock screen (+ optional Vault auto-lock) |
| `Alt + Shift` | Switch keyboard layout (English / Arabic) |

---

<a id="arabic"></a>

<div dir="rtl">

## بالعربي (لهجة شامية)

**Vixen OS v2.1.0** هو نظام **Debian 13** حقيقي وكامل على فلاشة USB أو كرت ذاكرة SD، مستوحى من كمبيوتر **Osborne Vixen (1984)**. بتحط الفلاشة بأي كمبيوتر تقريباً (BIOS أو UEFI)، بتقلّع على سطح مكتبك وملفاتك وخزنتك المشفّرة، وما بتترك ولا أثر عالجهاز المضيف.

### شو الجديد بالنسخة الرسمية v2.1.0؟
- **الشريط العلوي Dynamic Island (الخيار B):** شريط رفيع جداً بيعرض نقطة صحة الفلاشة، الساعة واليوم والتاريخ والطقس، ومراقبة لحظية لـ **`CPU%` / `RAM` / قراءة وكتابة `SD/USB` / سرعة `NET`**، سجل الحافظة **`Super + V`**، مؤشر **`AR / EN`**، وزر طاقة دائري `#F15A24`.
- **نافذة الثعلب Spotlight (الستايل 1):** كبسولة شفافة بسيطة ومتوهجة فوق **Fox #4** مع `✦` و`🎤` و`✂` و`📷` و4 أزرار دائرية سريعة (الوضع / لقطة / تحديث / إعدادات) وفقاعة رد بتطلع عند الحاجة بس.
- **إصلاح إعادة التشغيل والإطفاء + قائمة طاقة Cyber-Glass:** إضافة `libpam-systemd` وقواعد Polkit `login1`/`xfsm` مع نافذة `vixen-power-menu` الجديدة (قفل، تعليق، إعادة تشغيل، إطفاء، تسجيل خروج).
- **متجر Snap جاهز:** تثبيت وتفعيل `snapd` و`apparmor` وربط البحث والتثبيت مباشرة داخل **مركز التحكم** و**درج البرامج (`Super + D`)** (وحجم صورة أصغر بـ ~110 MB بعد إزالة `firefox-esr` المكرّر).
- **وكل ميزات v2.0.0:** Google Chrome (افتراضي)، Proton VPN، ربط حساب Google / Gemini API، 3 أوضاع صلاحيات + 4 حواجز أمان صامتة، استوديو 7 وضعيات لصور الثعلب، مثبّت `Vixen-Installer.exe`، وتخزين **Btrfs (`zstd:3`)** مع تحديث مباشر من GitHub.

</div>

---

## Credits & License
- **Credits:** Tarek Nahas, AI
- **License:** MIT (see [`LICENSE`](LICENSE)). Debian packages keep their respective licenses.
- Docs: [`docs/v2/ARCHITECTURE.md`](docs/v2/ARCHITECTURE.md) · [`docs/v2/DESIGN-SYSTEM.md`](docs/v2/DESIGN-SYSTEM.md) · [`build/v2/README.md`](build/v2/README.md)
