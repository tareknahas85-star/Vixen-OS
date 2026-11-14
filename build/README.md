# Building the image · بناء الصورة

## English

The image is built inside a Debian builder VM, on a raw disk image file attached to that VM. A build never touches a physical disk of your computer.

### Stages (`guest/`)

| Script | What it does |
|---|---|
| `10-base.sh` | GPT image (BIOS boot, ESP, root), Debian 13 "trixie" base, hybrid BIOS+UEFI GRUB (removable, no NVRAM entry) |
| `20-desktop.sh` | Desktop, network, audio and flash-friendly tuning |
| `30-finish.sh` | Art, drawer, panel, first-boot wizard, Store, Settings, safety and speed defaults, self-checks |
| `release.sh` | Runs the three stages in order with no debug access |

`30-finish.sh` can be re-run alone on the same image. The assets it installs are in `guest/assets/`.

### Run a build (Windows host)

You need PowerShell 7, an existing QEMU install, a Debian 13 `genericcloud` qcow2 image and an SSH key pair named `buildkey` in the build folder (create it with `ssh-keygen`; it is never committed).

1. `host/Start-Builder.ps1` starts the builder VM with `vixen.img` as a second disk (SSH on port 2222).
2. Copy `guest/` to the VM and, as root there: `VIXEN_IMG_BYTES=6442450944 bash release.sh`. The last line is `RELEASE_DONE`.
3. `host/Test-Boot.ps1 -Mode UEFI` (or `BIOS`) boots a copy-on-write overlay of the image in QEMU, so the image itself stays untouched.
4. `tools/flash/Write-VixenImage.ps1` writes the image to a USB stick, with a safety gate and a byte-for-byte read-back.

Edit the default paths at the top of the host scripts (`-BuildDir`, `-QemuDir`) to match your machine.

## بالعربي

الصورة بتنبني جوا جهاز افتراضي Debian، عملف صورة قرص خام مربوط فيه. البناء عمرو ما بيلمس قرص حقيقي بكمبيوترك.

### المراحل (`guest/`)

| السكربت | شو بيعمل |
|---|---|
| `10-base.sh` | صورة GPT (إقلاع BIOS، ESP، الجذر)، نظام Debian 13 "trixie" الأساسي، وGRUB هجين BIOS+UEFI (removable، بدون إدخال NVRAM) |
| `20-desktop.sh` | سطح المكتب والشبكة والصوت وإعدادات بتريّح الفلاشة |
| `30-finish.sh` | الرسومات والدرج والشريط وويزرد أول تشغيل والمتجر والإعدادات وإعدادات الأمان والسرعة وفحوصات ذاتية |
| `release.sh` | بيشغّل المراحل التلاتة بالترتيب بدون وصول للتصحيح |

بتقدر تعيد تشغيل `30-finish.sh` لحالو عنفس الصورة. الملفات يلي بينزّلها بـ `guest/assets/`.

### شغّل بناء (ويندوز)

بتحتاج PowerShell 7 وQEMU منصّب وصورة Debian 13 `genericcloud` بصيغة qcow2 وزوج مفاتيح SSH اسمو `buildkey` بمجلد البناء (اعملو بـ `ssh-keygen`، وعمرو ما بينرفع عالريبو).

1. `host/Start-Builder.ps1` بيشغّل الجهاز الافتراضي مع `vixen.img` كقرص تاني (SSH عالبورت 2222).
2. انسخ `guest/` للجهاز الافتراضي، وهناك كـ root: `VIXEN_IMG_BYTES=6442450944 bash release.sh`. آخر سطر بيكون `RELEASE_DONE`.
3. `host/Test-Boot.ps1 -Mode UEFI` (أو `BIOS`) بيقلّع نسخة overlay من الصورة بـ QEMU، فالصورة نفسها بتضل سليمة.
4. `tools/flash/Write-VixenImage.ps1` بتكتب الصورة عفلاشة USB، مع بوابة أمان وقراءة رجعية بايت ببايت.

عدّل المسارات الافتراضية بأول سكربتات `host` (`-BuildDir` و`-QemuDir`) لتناسب جهازك.
