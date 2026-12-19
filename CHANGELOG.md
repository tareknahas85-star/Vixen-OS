# Changelog

All notable changes to **Vixen OS** are documented here.

---

## [2.0.0-dev] — Unreleased

Complete architectural redesign focused on daily reliability, visual polish, and AI-native system control.

### شو الجديد بالنسخة v2.0 (بالشامي)
- **هوية بصرية جديدة كلياً:** خلفية كحلية ليلية (`#0B192C`) مع بطاقات زجاجية بحدود `#1E355A`، لمسات برتقالي (`#F15A24`) وذهبي (`#F4A261`)، وإضاءة سيان (`#00B4D8`) للذكاء الاصطناعي من لحظة الإقلاع (GRUB) لحد سطح المكتب.
- **سطح مكتب أثبت للاستخدام اليومي:** الانتقال من Openbox العاري لـ **XFCE 4.20 + Picom** مع حواف دائرية وشفافية ناعمة وتوافق ممتاز مع الأجهزة القديمة والحديثة.
- **تخزين Btrfs بضغط `zstd:3` + تراجع فوري:** أسرع عالفلاشة وأخف كتابة، مع Snapshots تلقائية قبل التعديلات وإمكانية الرجوع من الـ HUD أو من قائمة GRUB.
- **تحكم كامل عبر Gemini (`vixen-ai`):** شريط أوامر زجاجي (`Super + Space`) مرتبط بحساب Google أو مفتاح API مجاني، مع 3 أوضاع صلاحيات (`Full-Auto` / `Guarded` / `Read-Only`) و4 حواجز أمان صامتة بتحمي الجهاز المضيف (جدار عزل الأقراص الداخلية، Snapshot تلقائي، زر إيقاف فوري `Super + Esc`، وحماية ضد الـ Prompt Injection).
- **بنية حزم `.deb` نظيفة وبناء آلي:** تقسيم النظام لـ 4 حزم (`vixen-core`، `vixen-theme`، `vixen-apps`، `vixen-ai`) مع إمكانية التحديث المباشر بدون إعادة حرق الفلاشة، وبناء تلقائي عبر GitHub Actions.
- **ميزات جديدة للنظام المحمول:** طبيب العتاد (`Hardware Doctor`)، مراقب صحة الفلاشة (`Drive Guard`)، ووضع إنقاذ الأجهزة (`Rescue Mode`).

### Added (English)
- Unified v2 visual design system (`docs/v2/DESIGN-SYSTEM.md`), official wallpaper (`wallpaper-v2.jpg`), design tokens (`tokens.json`), GTK stylesheet (`vixen.css`), and lightweight Picom config.
- Complete v2 architecture blueprint (`docs/v2/ARCHITECTURE.md`) covering Btrfs `zstd:3` subvolumes, XFCE 4.20 desktop stack, and the `vixen-ai` control plane.
- Debian package scaffolds (`packages/vixen-core`, `vixen-theme`, `vixen-apps`, `vixen-ai`) and builder script (`packages/build-debs.sh`).
- Build/CI workspace scaffold (`build/v2/README.md`).

### Changed
- Repository now tracks `v2` development cleanly alongside `v0.1.0-rc1` on `main`.
- Updated `.gitignore` to keep build outputs (`.deb`, `dist/`, `out/`, caches) and local workspace notes out of version control.

---

## [0.1.0-rc1] — 2026-11-14

First test build of Vixen OS.

### Added
- Bootable Debian 13 (`trixie`) portable USB image (hybrid BIOS + UEFI via `grub-install --removable --no-nvram`).
- Lightweight Openbox + `tint2` + `rofi` desktop with pixel-art theme and Handjet Arabic/Latin font.
- Bilingual (`yad`-based) first-boot wizard, simple Store, language switcher, and optional LUKS2 encrypted data partition.
- Flash-friendly tuning drop-ins (`noatime`, `zram`, volatile `journald`, USB/MMC `udev` rules).
- Windows media verification and flashing utilities (`tools/media-test`, `tools/flash`).
