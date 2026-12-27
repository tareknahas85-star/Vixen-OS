<!-- TANA-LAB-BRAND-V2-START -->
<p align="center">
  <img src="https://raw.githubusercontent.com/tareknahas85-star/tareknahas85-star/main/assets/banners/vixen-os.png" alt="Vixen OS — TaNa Lab" width="100%">
</p>

<p align="center">
  <a href="https://github.com/tareknahas85-star"><img src="https://img.shields.io/badge/TaNa_Lab-Open_Source-0B192C?style=for-the-badge&logo=github&logoColor=00B4D8" alt="TaNa Lab"></a>
  <a href="https://www.youtube.com/playlist?list=PLerwK-nUUMSI"><img src="https://img.shields.io/badge/YouTube-Playlist-F15A24?style=for-the-badge&logo=youtube&logoColor=white" alt="YouTube Playlist"></a>
  <a href="https://github.com/tareknahas85-star/Vixen-OS/releases/latest"><img src="https://img.shields.io/badge/Download-Latest_Release-00B4D8?style=for-the-badge&logo=github&logoColor=white" alt="Latest Release"></a>
</p>
<!-- TANA-LAB-BRAND-V2-END -->

<h1 align="center">Vixen OS v2.1.0</h1>

<p align="center">
  <b>AI-Native Portable Debian 13 on a USB Stick — Interactive Fox #4 Companion, Full Gemini Control & Instant Btrfs Rollback</b><br>
  <b>نظام Debian 13 محمول عالفلاشة مع الثعلب التفاعلي وتحكم كامل عبر Gemini وتراجع فوري بـ Btrfs</b>
</p>

<p align="center">
  <a href="#whats-new-in-v200">What's New</a> &nbsp;·&nbsp;
  <a href="#english">English</a> &nbsp;·&nbsp;
  <a href="#arabic">بالعربي (شامي)</a> &nbsp;·&nbsp;
  <a href="CHANGELOG.md">Changelog</a>
</p>

<p align="center">
  <img src="docs/screenshots/06-fox-ai-popup.png" alt="Vixen OS v2.0.0 — Live Desktop with Fox #4 AI Popup, Voice Mic, Region Crop & Floating Dock" width="90%">
</p>

## Screenshots / لقطات شاشة حقيقية

> All screenshots below were captured directly from the live **`vixen-os-2.0.0-full.img.xz`** release running in QEMU — zero mockups.

| Live Desktop & Fox #4 Companion | Modern App Drawer (`Super + D`) |
| :---: | :---: |
| ![Vixen OS Live Desktop & Fox #4](docs/screenshots/01-desktop-fox-ai.png) | ![Vixen OS App Drawer](docs/screenshots/02-app-drawer.png) |
| **Control Center (`Super + S`)** | **Fox #4 Avatar Studio (7 Poses)** |
| ![Vixen OS Control Center](docs/screenshots/03-control-center.png) | ![Vixen OS Fox Avatar Studio](docs/screenshots/04-avatar-studio.png) |

<p align="center">
  <img src="docs/screenshots/05-setup-wizard.png" alt="Vixen OS v2.0.0 — First-Boot Bilingual Setup Wizard" width="70%">
</p>

---

## What's New in v2.0.0

| Area | v0.1.0-rc1 | **Vixen OS v2.0.0** |
|---|---|---|
| **Visual Identity** | Pixel dark theme | **Cyber-Glass navy/cyan/orange design system** (`#0B192C`, `#00B4D8`, `#F15A24`, `#F4A261`) across GRUB, Login/Lock, GTK3 & XFWM4 |
| **Desktop Stack** | Openbox + `tint2` + `yad` dialogs | **XFCE 4.20 (native compositor)** + transparent `20×20` window buttons + sleek **App Drawer (`Super + D`)** + **7-pose Fox Avatar Studio** + **`AR/EN` (`Alt + Shift`)** top-bar indicator |
| **AI Companion** | None | **Interactive Fox #4 Companion (`Super + Space`)** with PangoCairo Arabic RTL, inline frosted popup, **Voice Mic 🎤** (Google Gemini audio), **Region Crop ✂️**, **conversation memory & multi-step agentic loop**, and auto-update alerts |
| **AI Control & Safety** | None | **Full-system Gemini control plane** (`vixen-execd` + desktop `runuser` bridge), inline **Gemini API Key** box + Google Account OAuth, **3 autonomy modes**, and **4 silent guardrails** |
| **Pre-installed Apps** | Basic browser & wizard | **Google Chrome** (default browser) + **Proton VPN** + native Python/GTK3 **Setup Wizard** & **Control Center** |
| **Storage & Updates** | `ext4` + single build script | **Btrfs (`compress=zstd:3,noatime`)** with GRUB rollback snapshots, **4 modular `.deb` packages**, **Direct GitHub Updates (`vixen-update`)**, and **`Vixen-Installer.exe`** |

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
| `Super + V` | Clipboard History (`xfce4-clipman`) |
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

**Vixen OS v2.0.0** هو نظام **Debian 13** حقيقي وكامل على فلاشة USB أو كرت ذاكرة SD، مستوحى من كمبيوتر **Osborne Vixen (1984)**. بتحط الفلاشة بأي كمبيوتر تقريباً (BIOS أو UEFI)، بتقلّع على سطح مكتبك وملفاتك وخزنتك المشفّرة، وما بتترك ولا أثر عالجهاز المضيف.

### شو الجديد بالنسخة الرسمية v2.0.0؟
- **رفيق سطح المكتب الثعلب التفاعلي (`Fox #4`):** شفاف بالكامل مع كومبوزيتور **XFWM4 الأصلي** وخط عربي متّصل عبر `PangoCairo`. بس تكبس عليه (أو `Super + Space`) بتطلع بطاقتو مباشرة فوقو بدون نوافذ كبيرة مزعجة!
- **صوت 🎤 وقص شاشة ✂️ وذاكرة محادثة:** احكي مع الثعلب بالمايك (تحليل عبر Google Gemini)، قص أي مربع عالشاشة واسألو عنو، ومع ذاكرة 12 رسالة وحلقة تنفيذ متعدّدة الخطوات (`Agentic Loop`) + تنبيه تحديثات تلقائي.
- **تحكم كامل عبر Gemini (`vixen-ai`):** افتح **مركز التحكم ← ذكاء Vixen** لتحط مفتاح `AIza...` وتختبرو (أو اربط حساب Google OAuth، أو الصق المفتاح مباشرة بالثعلب)، مع **3 أوضاع صلاحيات** (`Full-Auto` افتراضي / `Guarded` / `Read-Only`) و**4 حواجز أمان صامتة** (Snapshot تلقائي قبل كل تعديل + جدار عزل القرص الداخلي وNVRAM + زر إيقاف `Super + Esc` + حماية ضد الـ Prompt Injection).
- **سطح مكتب `Vixen-CyberGlass` أنيق:** أزرار نوافذ شفافة `20×20`، **درج برامج عصري (`Super + D`)** بدل قائمة Start القديمة، **استوديو 7 وضعيات لصور الثعلب**، مؤشر لغة الكيبورد **`AR / EN` (`Alt + Shift`)** بالشريط العلوي، وشاشة دخول وقفل بزوايا ناعمة.
- **برامج جاهزة من أول إقلاع:** **Google Chrome** (المتصفح الافتراضي) و**Proton VPN** مثبّتين مسبقاً.
- **تثبيت سهل وتحديث مباشر:** مثبّت Windows بخطوة وحدة (`Vixen-Installer.exe`) + تحديث مباشر من GitHub (`sudo vixen-update apply` أو زر مركز التحكم) بدون إعادة حرق الفلاشة.
- **تخزين Btrfs بضغط `zstd:3`:** أخف كتابة عالفلاشة مع تراجع فوري من الثعلب أو من قائمة **GRUB**، ومختبر بـ QEMU على وضعَي **BIOS** و**UEFI**.

</div>

---

## Credits & License
- **Credits:** Tarek Nahas, AI
- **License:** MIT (see [`LICENSE`](LICENSE)). Debian packages keep their respective licenses.
- Docs: [`docs/v2/ARCHITECTURE.md`](docs/v2/ARCHITECTURE.md) · [`docs/v2/DESIGN-SYSTEM.md`](docs/v2/DESIGN-SYSTEM.md) · [`build/v2/README.md`](build/v2/README.md)
