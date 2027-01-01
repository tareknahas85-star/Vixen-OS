# Changelog

All notable changes to **Vixen OS** are documented here.

---

## [2.2.0] — 2027-01-02

Major reliability, Dock, Unified App Store & UX release fixing Chrome/Proton VPN launchers, Snap Store runtime/GUI launch, Fox #4 auto-recovery, false Drive Guard alerts, and adding **Docklike** bottom taskbar with 3 fullscreen modes, **Flatpak (Flathub)**, **Quick Controls + Night Light**, and **Smart Window Snapping**.

### شو الجديد بالنسخة v2.2.0 (بالشامي)
- **إصلاح Chrome و Proton VPN جذرياً (`vixen-launch-app`):** إذا البرنامج موجود بيفتح فوراً؛ وإذا الفلاشة تحدّثت من نسخة قديمة وناقص عليها، بيطلع زر واحد **«تثبيت تلقائي الآن»** من المصدر الرسمي.
- **إصلاح متجر Snap 100% + إضافة Flatpak (Flathub) + متجر موحّد:**
  - إضافة `/snap/bin` وFlatpak لمسارات الجلسة الرسومية (`Xsession.d` + `environment.d`) ورابط `/snap` الكلاسيكي ودعم `--classic` تلقائياً.
  - إصلاح تشغيل `snap-store` كمستخدم عادي (مش `root`!) حتى تفتح نافذة المتجر وكل البرامج بدون مشاكل.
  - قسم **تطبيقات شهيرة بضغطة زر** (Chrome، Proton VPN، Telegram، VLC، VS Code، OBS، GIMP، LibreOffice، Discord) + بحث وتثبيت موحّد داخل **مركز التحكم**.
- **الثعلب ما عاد يختفي (`systemd --user` + صفحة إعدادات):** صار يشتغل كخدمة مراقبة تلقائية (`Restart=always`) مع تنظيف الـ socket العالق وأوامر `--show` / `--reset-pos` / `--ensure` وبطاقة **إعدادات الثعلب** كاملة (الحجم + التصرف بالفول سكرين) داخل مركز التحكم.
- **شريط علوي نظيف + Dock سفلي تفاعلي (`xfce4-docklike-plugin`):** شلنا قائمة النوافذ من أعلى اليسار، وصارت كل البرامج المفتوحة تظهر بالشريط السفلي (ضغطة وحدة لتصغير/تكبير) مع **3 أوضاع للفول سكرين** (`دائماً ظاهر` / `إخفاء ذكي` / `شفاف زجاجي فوق النافذة`).
- **التحكم السريع (`Super + Q`) + الوضع الليلي + تقسيم النوافذ (`Super + أسهم`) + إصلاح `Drive CRITICAL!` الكاذب.**

### Added & Fixed (English)
- **Self-Healing Launchers (`vixen-launch-app`)**: Instant exec when Chrome/Proton VPN exist; 1-click official Cyber-Glass installer dialog when missing (non-root GUI launch).
- **Snap Store Fix & Flatpak Integration**: Added `etc/X11/Xsession.d/99vixen-snap`, `etc/environment.d/99-vixen-apps.conf`, classic `/snap` symlink, `flatpak` + `xdg-desktop-portal-gtk` dependencies in `vixen-core`, Flathub remote, Flatpak discovery in `vixen-app-drawer`, fixed non-root `snap-store` launch, automatic `--classic` retry, and Unified Popular Apps + Search/Install Store in `vixen-control`.
- **Self-Healing Fox #4 Companion**: Added `systemd --user` unit (`Restart=always`), stale socket recovery, `--show` / `--reset-pos` / `--ensure` / `--reload-settings`, configurable size & fullscreen behavior, and **Fox #4 Settings** card in `vixen-control`.
- **Docklike Bottom Dock & 3 Fullscreen Modes (`vixen-dock-mode`)**: Removed `tasklist` from `panel-1`, added `xfce4-docklike-plugin` to `panel-2`, added `normal` / `autohide` / `translucent` modes in Control Center, Quick Controls, and Fox offline intents.
- **Quick Controls (`vixen-quick-controls`, `Super + Q`) + Night Light + Window Snapping (`Super + Left/Right/Up/Down`)**.
- **Drive Guard Fix**: Ignored benign read/probe messages from `sr*`, `fd*`, `loop*`, `ram*`, and `zram*` unless `btrfs` is referenced (building on `v2.1.3`'s boot-drive-only filter).

---

## [2.1.3] — 2026-12-29

### شو الجديد بالنسخة v2.1.3 (بالشامي)
- **ما عاد في إنذار كاذب عن الفلاشة:** كان النظام يكتب `Drive CRITICAL!` إذا أي قرص بالكمبيوتر فيه خطأ. هلأ بيراقب بس الفلاشة اللي عم يشتغل منها، ومعها الخزنة المشفّرة.

### Fixed (English)
- **False `Drive CRITICAL!` alarm**: `vixen-drive-guard` now reacts only to errors from the drive Vixen booted from, including its partitions and the encrypted vault. Errors from the computer's other disks and USB devices are ignored. If a device can't be traced, it still alerts.
- **Missed bad-sector warning**: the guard now recognises the kernel's actual `Sense Key : Medium Error` wording.

---

## [2.1.2] — 2026-12-29

### شو الجديد بالنسخة v2.1.2 (بالشامي)
- **أيقونة جديدة** للنظام وزر القائمة والمساعد. شخصية الثعلب اللي بتحكي معك ما تغيّرت.

### Changed (English)
- **New TaNa Lab icon** for the system, the app menu button and the assistant. The talking fox character is unchanged.

---

## [2.1.1] — 2026-12-28

Hotfix release fixing the duplicate clipboard manager login popup, forcing Celsius (`°C`) weather in the Dynamic Island, updating the Setup Wizard heading, and protecting `gh-pages` update channels against branch-run downgrades.

### شو الجديد بالنسخة v2.1.1 (بالشامي)
- **إلغاء رسالة `Xfce Clipboard Manager is already running` عند الإقلاع:** عطّلنا الـ autostart المكرّر (`vixen-clipman.desktop`) لأن إضافة الشريط `xfce4-clipman-plugin` شغّالة أصلاً، ورفعنا `THEME_VERSION` لـ `v2.1.5` حتى يتطبّق الإصلاح تلقائياً على أنظمة `v2.1.0` عبر التحديث المباشر.
- **الطقس دائماً بالدرجة المئوية (`°C`):** عدّلنا رابط `wttr.in` في Dynamic Island لـ `?m&format=%t+%c` مع تجاهل وحذف كاش الفهرنهايت القديم تلقائياً.
- **تحديث عنوان معالج التجهيز الأول:** من `v2.0` إلى `v2.1`.
- **حماية قنوات التحديث على `gh-pages`:** منع أي بناء فرعي أبطأ من إرجاع `apt/v2` لإصدار أقدم بعد نشر Tag أحدث.

### Added & Fixed (English)
- **Duplicate `clipman` Popup Fix**: Disabled redundant `vixen-clipman.desktop` autostart (`Hidden=true`, `X-GNOME-Autostart-enabled=false`) and bumped `vixen-theme-apply` `THEME_VERSION` to `v2.1.5` so existing `v2.1.0` systems sync the fix automatically on upgrade.
- **Celsius (`°C`) Weather**: Switched `vixen-topbar-island` to `https://wttr.in/?m&format=%t+%c`, tagged cached entries with `"unit": "m"`, ignored legacy cache files missing that marker, and cleared `/tmp/vixen-weather.json` during theme sync.
- **Setup Wizard Heading**: Updated `welcome_heading` in `i18n.py` from `v2.0` to `v2.1`.
- **Monotonic Update Publishing**: Added a `dpkg --compare-versions` guard in `.github/workflows/build-v2.yml` so branch CI runs cannot downgrade a newer published tag on `gh-pages`.

---

## [2.1.0] — 2026-12-27

Major UX polish release featuring the **Option B Ultra-Slim Dynamic Island Top Bar**, **Style 1 Minimal Spotlight Fox Popup**, fixed **Restart/Shutdown** with a native Cyber-Glass **Power Menu**, **Clipboard History (`Super + V`)**, and pre-configured **Snap Store** support.

### شو الجديد بالنسخة v2.1.0 (بالشامي)
- **إصلاح زر إعادة التشغيل والإطفاء 100%:** أضفنا `libpam-systemd` وقواعد Polkit الصريحة مع **قائمة طاقة زجاجية (`vixen-power-menu`)** في البار العلوي (قفل / تعليق / إعادة تشغيل / إطفاء / تسجيل خروج).
- **بار علوي جديد (`Option B — Ultra-Slim Dynamic Island`):**
  - جزيرة ديناميكية بالنص فيها: **نقطة حالة الفلاشة + الوقت + اليوم + التاريخ + الطقس** (كاش ذكي بدون ما يعلّق بدون نت).
  - مؤشرات حية بالـ RAM فقط (بدون كتابة عالفلاشة!): **CPU% + RAM + سرعة القراءة والكتابة على SD/USB (`R/W`) + سرعة النت (`↓/↑`)**.
  - مؤشر لغة الكيبورد **`AR/EN` (`Alt + Shift`)** + **سجل الحافظة (`Super + V`)** + زر طاقة برتقالي دائري نظيف.
- **نافذة الثعلب الجديدة (`Style 1 — Minimal Spotlight Pill`):** كبسولة إدخال زجاجية وحدة فخمة فوق الثعلب (فيها المايك 🎤 والقص ✂️ والإرسال) + 4 أيقونات دائرية صغيرة تحتها (الوضع / لقطة / تحديث / إعدادات) وفقاعة رد بتطلع بس عند الحاجة — صفر زحمة!
- **متجر Snap جاهز (`snapd` + `apparmor`):** مفعّل من أول إقلاع مع `/snap/bin` في `PATH`، ظهور برامج Snap تلقائياً في **درج البرامج**، قسم بحث وتثبيت **Snap Store** في **مركز التحكم**، وتنزيل مباشر عن طريق الثعلب.

### Added & Changed (English)
- **Power & Restart Fix**: Added `libpam-systemd` to `vixen-core`, Polkit rules for `org.freedesktop.login1.{reboot,power-off,suspend}*` and `xfsm-shutdown-helper`, and native Cyber-Glass `vixen-power-menu`.
- **Option B Top Bar (`vixen-topbar-island` & `vixen-topbar-stats`)**: Ultra-slim 30px bar with centered Dynamic Island (Drive Guard status dot, Time, Day, Date, cached `wttr.in` weather) and RAM-only `/proc` live telemetry (`CPU%`, `RAM`, `SD/USB R/W`, `NET ↓/↑`), plus `xfce4-clipman` clipboard history (`Super + V`).
- **Style 1 Spotlight Fox Popup (`vixen-companion`)**: Floating glowing Spotlight pill bar + 4 minimal icon orbs + on-demand reply bubble while retaining voice commands, region crop, chat memory, 4-step agentic loop, inline API key auto-save, and auto-update alerts.
- **Snap Store Integration**: Pre-installed & enabled `snapd` + `apparmor` + `/etc/profile.d/vixen-snap.sh`, Snap desktop entry discovery in `vixen-app-drawer`, Snap search/install card in `vixen-control`, and Snap instructions in `gemini_client.py`. Removed duplicate `firefox-esr` (Google Chrome is default) to keep `.img.xz` comfortably under GitHub's 2 GiB release limit.

---

## [2.0.0] — 2026-12-26

First stable release of **Vixen OS v2** — AI-Native Portable Debian 13 (`trixie`) with interactive Fox #4 desktop companion, full Gemini system control, pre-installed Google Chrome & Proton VPN, and instant Btrfs rollback.

### شو الجديد بالنسخة الرسمية v2.0.0 (بالشامي)
- **الثعلب التفاعلي (`Fox #4`) على سطح المكتب:** شفافية حقيقية بكومبوزيتور XFWM4 الأصلي، خط عربي متصل RTL عبر `PangoCairo`، وبطاقة زجاجية منبثقة من الثعلب نفسه (بدل نافذة HUD منفصلة).
- **مايكروفون 🎤 وقص شاشة ✂️ وذاكرة محادثة:** أوامر صوتية عبر Google Gemini، قص جزء من الشاشة وإرفاقو مباشرة، ذاكرة 12 رسالة مع حلقة تنفيذ متعدّدة الخطوات (`Agentic Loop`)، وتنبيه تلقائي بس يتوفّر تحديث جديد.
- **تحكم كامل بكل الجهاز والإعدادات + مفتاح Gemini واضح:** الوضع الافتراضي `full_auto` مع 4 حواجز أمان صامتة، تنفيذ أوامر سطح المكتب/XFCE عبر `runuser`، حقل لصق واختبار مفتاح `AIza...` واضح في مركز التحكم ونافذة `vixen-google-auth` وداخل بطاقة الثعلب، ودعم أوامر تنفيذية عبر `gemini-cli` OAuth.
- **واجهة `Vixen-CyberGlass` متكاملة:** أزرار نوافذ `20×20` شفافة، **درج برامج عصري (`vixen-app-drawer`، `Super + D`)** بدل قائمة Start القديمة، **استوديو 7 وضعيات لصور الثعلب (`vixen-avatar-picker`)** مع symlink لـ `mugshot`، مؤشر **`AR/EN` (`Alt + Shift`)** بالشريط العلوي، صفحة **اللغة والشاشة** كاملة (DPI 100/125/150% + كيبورد + لغة)، وشاشة قفل ودخول بزوايا ناعمة.
- **تطبيقات أساسية جاهزة:** **Google Chrome** (المتصفح الافتراضي) و**Proton VPN** مثبّتين مسبقاً في الصورة الرسمية، مع تثبيت `Gdk 3.0` بكل تطبيقات Vixen الـ 7 لتجنّب تعارض `Gdk 4.0`.
- **تثبيت أسهل وتحديث مباشر:** `Vixen-Installer.exe` بخوارزمية تحميل متوازي واستئناف + فحص SHA-256 + تحقق كتابة عكسي (Rufus-style deferred Chunk 0)، وقناتَي تحديث `stable` و`v2` على `gh-pages`.

### Added & Fixed (English)
- **Interactive Fox #4 (`vixen-companion`)**: Unconditional RGBA visual + `composited-changed`, native XFWM4 compositor, `PangoCairo` Arabic RTL shaping, inline `FoxPopup`, single-instance control socket, `VoiceRecorder` (`arecord`/`pw-record`), region crop (`scrot -s`), 12-turn chat history, 4-step agentic loop, inline `AIza...` key auto-save, and background update checker.
- **Full System & Desktop AI Control**: `vixen-execd` desktop `runuser` bridge with env forwarding, `gemini_client.py` `extract_cli_actions()`, `looks_like_api_key()`, `build_api_contents()` (multimodal `image/png` + `audio/wav`), expanded Shami/English offline intents, and `config.py` vault `PermissionError` fallback with `full_auto` default.
- **Desktop Polish (`vixen-theme` & `vixen-apps`)**: 36 regenerated `20×20` transparent XFWM4 button XPMs, `vixen-app-drawer` replacing Whisker Menu, `vixen-avatar-picker` with 7 circular Fox #4 PNGs + default `/etc/skel/.face` + `mugshot` alias, `xfce4-xkb-plugin` + `keyboard-layout.xml` (`us,ara`, `grp:alt_shift_toggle`), complete Display/DPI/Language/Keyboard page in `vixen-control`, rounded LightDM & `xfce4-screensaver` lock CSS, hidden default desktop partition clutter icons.
- **Default Apps & Release Pipeline**: Pre-installed Google Chrome Stable and Proton VPN (`proton-vpn-gnome-desktop` + `libayatana-appindicator3-1`), explicit `gi.require_version("Gdk", "3.0")` pin across all 7 GTK3 apps, `xz -T0 -9` + `/root/.npm` cleanup keeping `.img.xz` safely under GitHub's 2 GiB asset limit, and full stable tag release support (`main` + `--latest` + `apt/stable`).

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
