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

<h1 align="center">Vixen OS</h1>

<p align="center">
  <b>Your whole computer on a USB stick, in your pocket</b><br>
  <b>كمبيوترك كلو بفلاشة بجيبتك</b>
</p>

<div dir="rtl">

> **ليش اسمو Vixen؟** سنة 1984 طلع **Osborne Vixen**، كمبيوتر محمول أصغر وأخف من أول Osborne اللي بلّش القصة. وكلمة vixen معناها أنثى الثعلب، ولهيك أيقونتنا ثعلب بكسلات. الفكرة نفسها: كمبيوترك معك وين ما رحت، بس هالمرة بيفوت بجيبتك.
>
> **وشو هو Vixen OS؟** نظام **Debian 13** حقيقي متنصّب عفلاشة USB: بتحطها بأي كمبيوتر تقريباً، بيقلع بنظامك إنت، بملفاتك وإعداداتك، وبيشتغل بالعربي والإنكليزي من أول مرة.

</div>

> **Why "Vixen"?** In 1984 came the **Osborne Vixen**, a smaller and lighter portable than the Osborne 1 that started the story. A vixen is also a female fox, hence our pixel-fox icon. Same idea: your computer goes wherever you go, and this time it fits in your pocket. **Vixen OS** is a real **Debian 13** install on a USB stick: plug it into almost any computer and it boots your own system, with your files and settings, in Arabic or English from the first boot.

<p align="center">
  <img src="docs/Vixen-OS-poster.png" alt="Vixen OS: your computer, any computer · كمبيوترك بجيبتك، وبيشتغل عأي جهاز" width="60%">
</p>

<p align="center">
  <a href="#english">English</a> &nbsp;·&nbsp; <a href="#arabic">بالعربي</a>
</p>

## Download · التحميل

🚧 **Status · الحالة:** testing. The image is built and boots in QEMU, in VMware and on a real laptop. A first release is coming after more real-hardware tests. · قيد التجربة. الصورة انبنت وبتقلّع بـ QEMU وVMware وعلاب توب حقيقي. أول إصدار رح ينزل بعد تجارب أكتر عأجهزة حقيقية.

The first test build, `Vixen-OS-0.1.0-rc1.img.xz` with `SHA256SUMS`, is on the [releases page](https://github.com/tareknahas85-star/Vixen-OS/releases/tag/v0.1.0-rc1) (pre-release).
أول نسخة تجريبية `Vixen-OS-0.1.0-rc1.img.xz` مع ملف `SHA256SUMS` نازلة بـ[صفحة الإصدارات](https://github.com/tareknahas85-star/Vixen-OS/releases/tag/v0.1.0-rc1) (تجريبية).

---

<a id="english"></a>

## In English

A light, portable Debian system that lives on a USB stick. You plug it in, boot from it, and you get your own desktop, files and settings. Everything is saved on the stick.

It is a real install on the stick, not a live or test copy. The desktop is small and fast (Openbox with a search-and-grid app drawer), and the first-boot wizard sets it all up for you.

### What you get

- **Debian 13 "trixie"** with a light, fast desktop and an app drawer with search
- **First-boot wizard** in Arabic or English: language, user, password, time zone, and an optional encrypted data space (LUKS2) with your own passphrase
- **Everything stays on the stick.** Boot it on another computer and it is all there
- **Works on UEFI and old BIOS computers.** It does not touch the computer you boot it on
- **Wi-Fi, Bluetooth, sound, printing, USB drives and screen lock** ready to go
- **A simple Store** (LibreOffice, VLC, GIMP, Thunderbird and more) and **one Settings window**
- **Security updates install by themselves** and a firewall is on by default
- **Switch language and keyboard** (Arabic, English and more) from inside the system
- **Power button** on the panel: shut down, restart, log out, lock

### Install (about 5 minutes)

1. Download `Vixen-OS-0.1.0-rc1.img.xz` and `SHA256SUMS` from the releases page.
2. Use a USB stick of 16 GB or more. **Everything on it will be erased.** Any size works: the system grows to fill the stick on first boot.
3. Write the image with [balenaEtcher](https://etcher.balena.io/) (it reads `.img.xz` directly), or with `xzcat` and `dd` on Linux.
4. Boot the computer from the stick (usually F12, F10, Esc or Del at power-on, then pick the USB drive). If it does not boot, turn Secure Boot off in the computer's settings.
5. Follow the wizard.

### Keyboard shortcuts

| Keys | Action |
|---|---|
| Super + Space | App drawer |
| Super + Enter | Terminal |
| Super + E | Files |
| Super + L | Lock screen |
| Super + Q | Power (shut down, restart) |
| Super + / | Shortcuts sheet |
| Alt + Shift | Switch keyboard language |
| Print / Shift + Print | Screenshot / screenshot of an area |

### The files here

- [`build/`](./build) are the scripts that build the image: a base stage, a desktop stage and a finish stage. See [`build/README.md`](./build/README.md)
- [`tools/flash/`](./tools/flash) writes an image to a USB drive on Windows and proves it arrived, with a strict safety check
- [`tools/media-test/`](./tools/media-test) tests a USB stick or card for fake size and silent corruption before you trust it
- [`branding/`](./branding) holds the pixel-fox icon, the poster and the Handjet font

### Good to know

- Your files sit in their own part of the stick, away from the system part, and can be locked with your own passphrase. There is no shared key in the image
- Some settings are added to make the stick live longer and feel smoother: logs stay in RAM, swap is compressed RAM, and the write cache is kept small so a slow stick does not freeze the desktop
- A cheap or old USB stick is the main limit on speed. A fast USB 3 stick feels like a different computer

⚠️ **Before you write the image:** pick the right drive. The writing tool erases it completely.

---

<a id="arabic"></a>

## بالعربي

نظام Debian خفيف ومحمول، ساكن عالفلاشة. بتحطها بأي كمبيوتر وبتقلّع منها، فبيطلعلك سطح مكتبك وملفاتك وإعداداتك. كل شي بينحفظ عالفلاشة.

هو نظام حقيقي عالفلاشة، مو نسخة تجريبية مؤقتة. سطح المكتب صغير وسريع (Openbox مع درج تطبيقات ببحث وشبكة أيقونات)، وويزرد أول تشغيل بيجهّزلك كل شي.

### شو بتاخد

- **Debian 13 "trixie"** مع سطح مكتب خفيف وسريع ودرج تطبيقات ببحث
- **ويزرد أول تشغيل** بالعربي أو الإنكليزي: اللغة، المستخدم، كلمة السر، المنطقة الزمنية، ومساحة بيانات مشفّرة اختيارية (LUKS2) بكلمة سر من عندك
- **كل شي عالفلاشة.** إذا قلّعتها عجهاز تاني بتلاقي كل شي مثل ما هو
- **بتشتغل عأجهزة UEFI وعأجهزة BIOS القديمة.** وما بتغيّر شي بالجهاز يلي بتقلّع عليه
- **الواي فاي والبلوتوث والصوت والطباعة وفلاشات USB وقفل الشاشة** جاهزين
- **متجر بسيط** (ليبر أوفيس، VLC، GIMP، ثاندربيرد وغيرها) و**نافذة إعدادات وحدة**
- **التحديثات الأمنية بتنزل لحالها** وفي جدار ناري شغّال
- **بتبدّل اللغة والكيبورد** (عربي، إنكليزي وغيرهم) من جوا النظام
- **زر طاقة** عالشريط: إيقاف تشغيل، إعادة تشغيل، تسجيل خروج، قفل

### التنصيب (حوالي 5 دقايق)

1. نزّل `Vixen-OS-0.1.0-rc1.img.xz` وملف `SHA256SUMS` من صفحة الإصدارات.
2. خد فلاشة 16 جيجا أو أكتر. **كل شي عليها رح ينمسح.** أي حجم بيزبط: النظام بيكبر ليملي الفلاشة أول تشغيل.
3. اكتب الصورة بـ [balenaEtcher](https://etcher.balena.io/) (بيقرا `.img.xz` مباشرة)، أو بـ `xzcat` و`dd` عاللينكس.
4. قلّع الكمبيوتر من الفلاشة (غالباً F12 أو F10 أو Esc أو Del وقت التشغيل، وبعدين اختار الفلاشة). إذا ما قلّع، طفّي Secure Boot من إعدادات الجهاز.
5. كمّل مع الويزرد.

### اختصارات الكيبورد

| الأزرار | شو بتعمل |
|---|---|
| Super + Space | درج التطبيقات |
| Super + Enter | الترمنال |
| Super + E | الملفات |
| Super + L | قفل الشاشة |
| Super + Q | الطاقة (إيقاف، إعادة تشغيل) |
| Super + / | ورقة الاختصارات |
| Alt + Shift | تبديل لغة الكيبورد |
| Print / Shift + Print | لقطة شاشة / لقطة لجزء منها |

### الملفات الموجودة هون

- [`build/`](./build) سكربتات بتبني الصورة: مرحلة للنظام الأساسي، ومرحلة لسطح المكتب، ومرحلة أخيرة. شوف [`build/README.md`](./build/README.md)
- [`tools/flash/`](./tools/flash) بتكتب الصورة عفلاشة USB عويندوز وبتتأكد إنو انكتبت صح، مع فحص أمان صارم
- [`tools/media-test/`](./tools/media-test) بتفحص الفلاشة أو الكرت من الحجم المزوّر والتلف الصامت قبل ما تعتمد عليه
- [`branding/`](./branding) فيها أيقونة الثعلب وبوستر المشروع وخط Handjet

### شغلات منيح تعرفها

- ملفاتك بقسم خاص فيها عالفلاشة، بعيد عن قسم النظام، وبتقدر تقفلها بكلمة سر من عندك. ما في مفتاح مشترك جوا الصورة
- انضافت كم إعدادات منشان الفلاشة تعيش أطول وتكون أسلس: السجلات بتضل بالرام، والـ swap رام مضغوط، وكاش الكتابة صغير منشان الفلاشة البطيئة ما تجمّد سطح المكتب
- الفلاشة الرخيصة أو القديمة هي أكبر حد للسرعة. فلاشة USB 3 سريعة بتحسها كمبيوتر تاني

⚠️ **قبل ما تكتب الصورة:** اختار القرص الصح. أداة الكتابة بتمسحو كلو.


## Contribute · ساهم معنا

Want to help? Read [CONTRIBUTING.md](CONTRIBUTING.md). The most useful help right now is testing on real computers and telling us what boots and what does not. Questions or ideas are welcome in [Discussions](../../discussions).

بدك تساعد؟ اقرا [CONTRIBUTING.md](CONTRIBUTING.md). أكتر مساعدة بتفرق هلأ هي التجربة عأجهزة حقيقية وإنك تقلنا شو بيقلّع وشو لا. أي سؤال أو فكرة احكيها بـ [Discussions](../../discussions).

## Contributors · المساهمون

Tarek Nahas, AI

## License · الرخصة

[MIT](LICENSE). Debian packages keep their own licenses. The Handjet font is under the SIL Open Font License. · رخصة [MIT](LICENSE). حزم Debian بتضل تحت رخصها. خط Handjet تحت رخصة SIL Open Font License.
