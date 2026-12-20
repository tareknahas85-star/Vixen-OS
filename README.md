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

<h1 align="center">Vixen OS v2.0</h1>

<p align="center">
  <b>AI-Native Portable Debian 13 on a USB Stick — Full Gemini Control with Instant Btrfs Rollback</b><br>
  <b>نظام Debian 13 محمول عالفلاشة مع تحكم كامل عبر Gemini وتراجع فوري بـ Btrfs</b>
</p>

<p align="center">
  <a href="#whats-new-in-v20">What's New</a> &nbsp;·&nbsp;
  <a href="#english">English</a> &nbsp;·&nbsp;
  <a href="#arabic">بالعربي (شامي)</a> &nbsp;·&nbsp;
  <a href="CHANGELOG.md">Changelog</a>
</p>

<p align="center">
  <img src="packages/vixen-theme/usr/share/vixen/wallpaper-v2.jpg" alt="Vixen OS v2 cyber-glass visual identity" width="75%">
</p>

---

## What's New in v2.0

| Area | v0.1.0-rc1 | **Vixen OS v2.0** |
|---|---|---|
| **Visual Identity** | Pixel dark theme | **Cyber-glass navy/cyan/orange design system** (`#0B192C`, `#00B4D8`, `#F15A24`, `#F4A261`) from GRUB to desktop |
| **Desktop Stack** | Openbox + `tint2` + `yad` dialogs | **XFCE 4.20 + Picom** (rounded corners & subtle translucency, top bar, no Windows look) + **native Python/GTK3 apps** |
| **Storage & Safety** | `ext4` | **Btrfs (`compress=zstd:3,noatime`)** with `@`, `@home`, `@snapshots`, `@var-log` + **GRUB rollback menu** |
| **Updates & Build** | Single 864-line script | **4 modular `.deb` packages** (`vixen-core`, `vixen-theme`, `vixen-apps`, `vixen-ai`) + **GitHub Actions CI** |
| **AI Integration** | None | **Full-system Gemini control plane** (`vixen-execd` + `Super + Space` HUD) with **3 autonomy modes** & **4 silent guardrails** |
| **Portable Extras** | Basic wizard & store | **Hardware Doctor**, **Drive Guard**, **Privacy Mode**, **Rescue Mode**, and **Vixen Control Center** |

---

<a id="english"></a>

## English

**Vixen OS** is a real, full **Debian 13 ("trixie")** installation on a USB stick (named after the 1984 *Osborne Vixen* portable computer). Plug it into almost any 64-bit BIOS or UEFI PC, boot your own desktop, files, and encrypted vault — and leave zero trace on the host machine.

### Vixen AI (`vixen-ai`) — Full Control, Safely Engineered
Press **`Super + Space`** to open the glass **Command HUD** powered by your free **Google Account (`gemini-cli` OAuth)**, a free **Gemini API key**, or built-in **offline intents** (Shami Arabic & English, zero internet needed).

Switch autonomy mode anytime:
- **⚡ Full-Auto (`#F15A24`)** — direct full-system execution with zero per-step prompts and live timeline progress.
- **🛡️ Guarded (`#F4A261`)** — full power, with preview and 1-click approval before mutating commands.
- **🔒 Read-Only (`#00B4D8`)** — diagnostics, logs, and Q&A only.

**Four silent architectural guardrails stay active even in Full-Auto:**
1. **Automatic Btrfs checkpoint** before every mutating AI task + 1-click **Rollback** (and boot rollback in GRUB).
2. **Host Disk Protection Wall (`vixen-host-guard`)** — blocks writes to host internal disks, UEFI NVRAM, Vixen `p1`/`p2` boot partitions, and `apt autoremove --purge`.
3. **Instant Kill Switch (`Super + Esc`)** — terminates the active command tree immediately.
4. **Indirect Prompt-Injection & Exfiltration Guard** — flags untrusted external content and pauses before mutating or sending vault/secret data over the network.

### Core Packages (`packages/`)
- **`vixen-core`** — Flash-friendly tuning (`zram`, volatile `journald`, USB/MMC `udev` rules), `vixen-host-guard`, `vixen-drive-guard`, `vixen-snapshot`, `vixen-vault`, `vixen-hw-adapt`, `vixen-update` (direct HTTPS updates from GitHub with SHA-256 verification + automatic Btrfs snapshot), and GRUB snapshot menu.
- **`vixen-theme`** — Official v2 wallpaper, `tokens.json`, `vixen.css`, Picom config, LightDM & GRUB styling, XFCE 4.20 defaults, and `vixen-lock`.
- **`vixen-apps`** — Native Python/GTK3 **First-Boot Wizard** (`vixen-setup`), **Control Center** (`vixen-control`), curated **Store & Kits** (`daily`, `devops`, `privacy`, `rescue`, `offline_ai`), and **Privacy Mode** (`vixen-privacy`).
- **`vixen-ai`** — `vixen-execd` audited daemon, Gemini/OAuth/offline bridge, `vixen-ai-ctl` CLI, and `vixen-hud` glass overlay.

### Build, Verify & Flash
On Windows (easiest — **no terminal needed**):
1. Download **`Vixen-Installer.exe`** from the [Releases page](https://github.com/tareknahas85-star/Vixen-OS/releases).
2. Plug in a **16 GB+** USB drive, select it, and click **Start Install**. It health-checks the drive, downloads & verifies the image, streams `.img.xz` directly onto the USB stick with full read-back verification, and says **Done!**.

From source (CLI):
```bash
# Run local unit tests (Windows or Linux)
python -m unittest discover -s tests -v

# Build all 4 .deb packages (Linux / CI / WSL)
bash packages/build-debs.sh

# Build bootable Btrfs zstd:3 image (core or full)
sudo bash build/v2/build-image.sh --profile full --size-gb 8

# Cold-boot verification in QEMU (BIOS + UEFI, cache=none)
bash build/v2/test-qemu-boot.sh --image out/vixen-test.img --ssh-key /tmp/test_key

# Update an installed Vixen OS USB drive directly from GitHub (no re-flashing needed)
sudo vixen-update check
sudo vixen-update apply
```
On Windows, use the unified safety-gated helper:
```powershell
.\tools\Vixen-Tool.ps1 -Action TestAndFlash -DiskNumber 1 -ExpectedBytes <BYTES> -ImagePath .\vixen-os.img
```

### Keyboard Shortcuts
| Keys | Action |
|---|---|
| `Super + Space` | Vixen AI Command HUD |
| `Super + A` | Vixen AI HUD with screenshot vision |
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

**Vixen OS v2.0** هو نظام **Debian 13** حقيقي وكامل على فلاشة USB، مستوحى من كمبيوتر **Osborne Vixen (1984)**. بتحط الفلاشة بأي كمبيوتر تقريباً (BIOS أو UEFI)، بتقلّع على سطح مكتبك وملفاتك وخزنتك المشفّرة، وما بتترك ولا أثر عالجهاز المضيف.

### شو اللي تغيّر وصار أقوى بـ v2.0؟
- **هوية بصرية جديدة:** خلفية ليلية كحلية (`#0B192C`) مع بطاقات زجاجية، سيان (`#00B4D8`) وبرتقالي (`#F15A24`) وذهبي (`#F4A261`) من شاشة الإقلاع لحد سطح المكتب.
- **اعتمادية يومية:** **XFCE 4.20 + Picom** مع تطبيقات Vixen أصلية بـ **Python/GTK3** بدل مربعات `yad` المتفرقة.
- **تخزين Btrfs بضغط `zstd:3`:** قراءة وكتابة أخف عالفلاشة، ولقطات استرجاع فورية من داخل الـ HUD أو من قائمة **GRUB**.
- **تحكم كامل عبر Gemini (`vixen-ai`):** اكبس `Super + Space` واكتب بالشامي أو الإنكليزي — بيشتغل بحساب Google المجاني أو مفتاح API مجاني أو حتى بدون نت للأوامر السريعة.
- **3 أوضاع للصلاحيات:** **تحكم كامل (`Full-Auto`)**، **محمي (`Guarded`)**، **قراءة فقط (`Read-Only`)**.
- **4 حواجز أمان شغّالة دائماً حتى بالتحكم الكامل:** Snapshot تلقائي قبل كل تعديل + **جدار عزل الجهاز المضيف** (ممنوع لمس القرص الداخلي أو NVRAM أو `apt autoremove --purge`) + **زر إيقاف فوري (`Super + Esc`)** + **حماية ضد الـ Prompt Injection وتسريب مفاتيح الخزنة**.
- **ميزات جاهزة للترحال:** **طبيب العتاد** (`Hardware Doctor`)، **مراقب صحة الفلاشة** (`Drive Guard`)، **وضع الخصوصية**، و**وضع إنقاذ الأجهزة** (`Rescue Mode`).

### الأدوات الجاهزة
- **مركز تحكم واحد (`Super + S`):** صحة الفلاشة، أوضاع Gemini، الخزنة والخصوصية، اللقطات والتراجع، طبيب العتاد، المتجر والباقات (Office / DevOps / Privacy / Rescue)، واللغة والشاشة.
- **أداة Windows موحّدة:** `tools\Vixen-Tool.ps1` بتعمل فحص للفلاشة قبل الحرق وبوابة أمان بالحجم الدقيق والـ `BusType=USB`.

</div>

---

## Credits & License
- **Credits:** Tarek Nahas, AI
- **License:** MIT (see [`LICENSE`](LICENSE)). Debian packages keep their respective licenses.
- Docs: [`docs/v2/ARCHITECTURE.md`](docs/v2/ARCHITECTURE.md) · [`docs/v2/DESIGN-SYSTEM.md`](docs/v2/DESIGN-SYSTEM.md) · [`build/v2/README.md`](build/v2/README.md)
