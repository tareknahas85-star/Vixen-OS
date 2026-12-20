# Changelog

All notable changes to **Vixen OS** are documented here.

---

## [2.0.0-alpha1] — 2026-12-20

Complete architectural redesign focused on daily reliability, visual polish, and AI-native system control.

### شو الجديد بالنسخة v2.0 (بالشامي)
- **هوية بصرية جديدة كلياً:** خلفية كحلية ليلية (`#0B192C`) مع بطاقات زجاجية بحدود `#1E355A`، لمسات برتقالي (`#F15A24`) وذهبي (`#F4A261`)، وإضاءة سيان (`#00B4D8`) للذكاء الاصطناعي من لحظة الإقلاع (GRUB) لحد سطح المكتب.
- **سطح مكتب أثبت للاستخدام اليومي:** **XFCE 4.20 + Picom** مع حواف دائرية وشفافية ناعمة وشريط علوي نظيف + تطبيقات أصلية بـ **Python/GTK3** (ويزرد أول تشغيل + مركز التحكم الموحّد).
- **تخزين Btrfs بضغط `zstd:3` + تراجع فوري:** أسرع عالفلاشة وأخف كتابة، مع Snapshots تلقائية قبل التعديلات وإمكانية الرجوع من الـ HUD أو من قائمة GRUB.
- **تحكم كامل عبر Gemini (`vixen-ai`):** شريط أوامر زجاجي (`Super + Space`) مرتبط بحساب Google أو مفتاح API مجاني أو أوامر محلية بدون نت، مع 3 أوضاع صلاحيات (`Full-Auto` / `Guarded` / `Read-Only`) و4 حواجز أمان صامتة (جدار عزل الأقراص الداخلية، Snapshot تلقائي، زر إيقاف فوري `Super + Esc`، وحماية ضد الـ Prompt Injection والتسريب).
- **بنية حزم `.deb` نظيفة وبناء آلي:** 4 حزم (`vixen-core`، `vixen-theme`، `vixen-apps`، `vixen-ai`) مع `build-image.sh` و`test-qemu-boot.sh` وGitHub Actions CI.
- **تحديث مباشر من جوا النظام (`vixen-update`):** كل ما نصلّح أو نعدّل شي على GitHub بتنشر الحزم تلقائياً على `gh-pages`، وبتقدر تحدّث فلاشتك من مركز التحكم أو بـ `"حدّث Vixen"` أو بأمر `sudo vixen-update apply` مع فحص SHA-256 ولقطة Btrfs تلقائية قبل التحديث.
- **مثبّت Windows بخطوة وحدة (`Vixen-Installer.exe`):** ملف تنفيذي واحد بيفحص الفلاشة، بيحمّل الصورة من GitHub ويتحقق من `SHA-256`، بيفك `.img.xz` مباشرة عالفلاشة مع تحقق قراءة عكسية كامل، وبيقلك **دن!** بدون أي أوامر ترمنال.
- **ميزات جديدة للنظام المحمول:** طبيب العتاد (`Hardware Doctor`)، مراقب صحة الفلاشة (`Drive Guard`)، وضع الخصوصية (`vixen-privacy`)، وأداة Windows موحّدة (`tools/Vixen-Tool.ps1`).

### Added (English)
- **Design System & `vixen-theme`**: `docs/v2/DESIGN-SYSTEM.md`, `wallpaper-v2.jpg`, `tokens.json`, `vixen.css`, `picom.conf`, LightDM/GRUB themes, X11 keyboard config (`us,ar`), XFCE terminal theme, `vixen-theme-apply`, `vixen-lock`, and autostart entries.
- **Architecture & `vixen-core`**: `docs/v2/ARCHITECTURE.md`, flash-friendly drop-ins (`zram`, volatile `journald`, USB/MMC `udev` rules, `sysctl`, generic `MODULES=most`), `45_vixen_snapshots` GRUB generator, `vixen-host-guard`, `vixen-drive-guard`, `vixen-snapshot`, `vixen-vault`, and `vixen-hw-adapt`.
- **Native Apps & `vixen-apps`**: Bilingual Shami/English `i18n.py`, curated `kits.json` + `kits.py` diff calculator, `vixen-privacy`, `vixen-setup-apply`, GTK3 `vixen-setup` 5-step wizard, unified `vixen-control` Control Center, `.desktop` entries, and polkit rule.
- **AI Control Plane & `vixen-ai`**: `config.py`, `security.py` (4 guardrails + JSONL audit log + prompt-injection taint tracker + exfiltration detector), `gemini_client.py` (Gemini API + `gemini-cli` OAuth + deterministic Shami/English offline intents), `vixen-execd` daemon, `vixen-ai-ctl` CLI, and `vixen-hud` GTK3 overlay.
- **Build, CI & Tests**: `build/v2/build-image.sh` (core & full profiles), `build/v2/test-qemu-boot.sh` (cold BIOS+UEFI `cache=none`), `build/v2/release-img.sh`, `.github/workflows/build-v2.yml`, `tools/Vixen-Tool.ps1`, and local unit test suites (`tests/test_vixen_core.py`, `tests/test_vixen_apps_and_ai.py`).

### Changed
- Rewrote `README.md` for Vixen OS v2.0 while preserving the TaNa Lab Brand Kit v2 header.
- Updated `.gitignore` and moved local private directory rules out of the public ignore file.

---

## [0.1.0-rc1] — 2026-11-14

First test build of Vixen OS.

### Added
- Bootable Debian 13 (`trixie`) portable USB image (hybrid BIOS + UEFI via `grub-install --removable --no-nvram`).
- Lightweight Openbox + `tint2` + `rofi` desktop with pixel-art theme and Handjet Arabic/Latin font.
- Bilingual (`yad`-based) first-boot wizard, simple Store, language switcher, and optional LUKS2 encrypted data partition.
- Flash-friendly tuning drop-ins (`noatime`, `zram`, volatile `journald`, USB/MMC `udev` rules).
- Windows media verification and flashing utilities (`tools/media-test`, `tools/flash`).
