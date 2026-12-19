# Vixen OS v2.0 — Design System & Visual Identity

A unified dark cyber-glass visual identity carried seamlessly across **every screen** of Vixen OS v2.0:
**GRUB → Plymouth Splash → LightDM Login → XFCE 4.20 Desktop + Picom → Native GTK Apps & Vixen AI HUD**.

---

## ملخص سريع (بالشامي)

الهوية البصرية الجديدة لـ **Vixen OS v2.0** مبنية على خلفية ليلية كحلية عميقة (`#0B192C`) مع بطاقات زجاجية شفافة بحدود ناعمة (`#1E355A`)، وتفاعل باللون البرتقالي الحيوي (`#F15A24`) والذهبي الدافئ (`#F4A261`)، ومسارات وإضاءة سيان (`#00B4D8`) مخصصة للذكاء الاصطناعي والروابط. الهدف إنه تحس إنك فاتح نظام واحد متكامل ومصقول من أول ما يقلّع الجهاز لحد ما تشتغل عليه يومياً.

---

## 1. Color Palette

| Token | Hex | Role | Usage |
|---|---|---|---|
| `bg.base` | `#0B192C` | Base Background | Deep midnight navy canvas for desktop, login, GRUB, and windows |
| `bg.surface` | `#10233E` | Glass Surface | Cards, HUD, panels (`rgba(16, 35, 62, 0.82)` with subtle translucency) |
| `bg.surface_alt` | `#142B4D` | Elevated Surface | Hover states, active rows, input fields |
| `border.stroke` | `#1E355A` | Card Stroke & Border | `1px` crisp frame around cards, modals, buttons, and HUD |
| `accent.primary` | `#F15A24` | Primary Accent | Primary CTAs, active tabs, Kill Switch, `Full-Auto` badge |
| `accent.gold` | `#F4A261` | Highlight Gold | Metrics, percentages, progress highlights, `Guarded` badge |
| `accent.cyan` | `#00B4D8` | Secondary Teal / Cyan | AI HUD glow, focus rings, circuit lines, links, `Read-Only` badge |
| `text.primary` | `#FFFFFF` | Primary Text | Headings, body copy, high-contrast labels |
| `text.secondary` | `#A9BCD0` | Secondary Text | Captions, hints, inactive labels |
| `text.muted` | `#6E849F` | Muted Text | Disabled states, timestamps, subtle dividers |
| `status.success` | `#2EC4B6` | Success | Verified checks, healthy drive state, completed steps |
| `status.danger` | `#E63946` | Danger | Drive errors, blocked unsafe commands, failed steps |

### Autonomy Mode Badge Mapping
- **Full-Auto (`⚡`):** `#F15A24` (Primary Orange) — full system execution with silent Btrfs checkpointing
- **Guarded (`🛡️`):** `#F4A261` (Highlight Gold) — preview & 1-click confirmation on privileged actions
- **Read-Only (`🔒`):** `#00B4D8` (Secondary Cyan) — diagnostics and Q&A only

---

## 2. Typography & Hierarchy

- **Primary UI Font (Arabic RTL + Latin):** `IBM Plex Sans Arabic`
  - Fallbacks: `Noto Sans Arabic`, `DejaVu Sans`
- **Monospace / Terminal / Code:** `JetBrains Mono`
  - Fallbacks: `DejaVu Sans Mono`, `monospace`
- **Display / Brand Wordmark (optional accent):** `Handjet` (retained for legacy pixel fox badge accents)

| Level | Size | Weight | Notes |
|---|---|---|---|
| Main Title | `28pt` | Bold (`700`) | First-boot wizard headers, splash screens, major views |
| Phase / Section Heading | `18pt` | Medium (`500`) | Card headers, Control Center sections, HUD step titles |
| Body / Helper Text | `14pt` | Regular (`400`) | Primary readable UI copy, descriptions, Arabic RTL body |
| Metrics & Percentages | `14pt`–`20pt` | Medium/Bold (`tabular-nums`) | Progress (`0% → 100%`), disk health, CPU/RAM stats |

---

## 3. UI Components & Visual Patterns

### Glass Cards & Containers
- Background: `rgba(16, 35, 62, 0.82)` (`#10233E` translucent)
- Border: `1px solid #1E355A`
- Radius: `12px` (`8px` for compact buttons/inputs, `999px` for pill badges)
- Subtle glow accent on active/focused cards: `0 0 0 1px #00B4D8` or top accent strip (`#F15A24` / `#00B4D8`)
- Minimal corner-bracket framing used sparingly in the AI HUD and splash screen

### Timeline & Phase Stepper (`0% → 100%`)
- Track gradient: `linear-gradient(90deg, #00B4D8, #F4A261, #F15A24)` (reversed automatically in RTL)
- Circular phase nodes with hollow inactive border (`#1E355A`), cyan active ring (`#00B4D8`), and filled orange/gold completion indicator
- Used consistently across:
  - **Vixen AI HUD** (live execution plan & step progress)
  - **First-Boot Wizard** (Language → Account → Vault → Google/Gemini → Done)
  - **Hardware Doctor** (Scan → Diagnose → Checkpoint → Fix → Verify)

### Iconography & Pill Badges
- Clean thin-stroke line icons inside circular dark-navy frames with subtle `#1E355A` / `#00B4D8` / `#F4A261` borders
- Pill-shaped status badges for mode switching, drive health, encryption lock state, and snapshot counts
- Hexagonal outline badges reserved for profile/kit indicators (e.g. DevOps Kit, Rescue Mode, AI Ready)

---

## 4. Continuity Across the Boot & Desktop Experience

| Stage | Visual Treatment |
|---|---|
| **GRUB Bootloader** | `#0B192C` dimmed wallpaper variant, `#00B4D8` highlight selection, clean minimal entries including Btrfs Snapshot rollback |
| **Plymouth Splash** | `#0B192C` base with minimal glowing Vixen fox emblem and `#00B4D8 → #F15A24` thin progress line |
| **LightDM Greeter** | Official v2 wallpaper + centered translucent glass card (`#10233E` / `#1E355A` border) + `#F15A24` sign-in button |
| **XFCE 4.20 + Picom** | Official v2 wallpaper (`/usr/share/vixen/wallpaper-v2.jpg`), sleek top panel (no Windows-style taskbar), `12px` rounded corners, subtle compositor translucency & shadows |
| **Vixen Native Apps & AI HUD** | Unified GTK CSS (`packages/vixen-theme/usr/share/vixen/theme/vixen.css`) driven by `tokens.json` with true Arabic RTL mirroring |

---

## 5. Source Files

- Official wallpaper: `packages/vixen-theme/usr/share/vixen/wallpaper-v2.jpg`
- Design tokens: `packages/vixen-theme/usr/share/vixen/theme/tokens.json`
- GTK stylesheet: `packages/vixen-theme/usr/share/vixen/theme/vixen.css`
- Compositor config: `packages/vixen-theme/etc/skel/.config/picom/picom.conf`
