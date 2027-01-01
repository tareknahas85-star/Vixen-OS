"""Gemini API / gemini-cli OAuth / Offline Intent bridge for Vixen OS v2.0."""
from __future__ import annotations

import base64
import json
import re
import shutil
import subprocess
import urllib.error
import urllib.request
from typing import Dict, List, Optional

TOOL_DECLARATIONS: List[Dict[str, object]] = [
    {
        "name": "run_shell",
        "description": "Execute a system or desktop shell command on Vixen OS through the audited vixen-execd daemon.",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "command": {"type": "STRING", "description": "Shell command to run"},
                "summary": {"type": "STRING", "description": "Short explanation shown in the popup"},
                "as_user": {
                    "type": "BOOLEAN",
                    "description": "Set true for desktop/GUI/XFCE commands (xfconf-query, pactl, xrandr, chrome, protonvpn-app, etc.)",
                },
            },
            "required": ["command", "summary"],
        },
    },
    {
        "name": "system_telemetry",
        "description": "Collect hardware, battery, disk, network, and Drive Guard health info.",
        "parameters": {"type": "OBJECT", "properties": {}},
    },
    {
        "name": "capture_screen",
        "description": "Capture an on-demand screenshot of the desktop for visual troubleshooting.",
        "parameters": {"type": "OBJECT", "properties": {}},
    },
    {
        "name": "manage_snapshots",
        "description": "Create, list, or roll back Btrfs system snapshots.",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "action": {"type": "STRING", "enum": ["list", "create", "rollback"]},
                "label": {"type": "STRING"},
            },
            "required": ["action"],
        },
    },
    {
        "name": "manage_vault",
        "description": "Check status, unlock, or lock the LUKS2 encrypted vixen-vault.",
        "parameters": {
            "type": "OBJECT",
            "properties": {"action": {"type": "STRING", "enum": ["status", "unlock", "lock"]}},
            "required": ["action"],
        },
    },
]

# Deterministic offline intents (Arabic Shami + English) — work with zero internet.
def parse_offline_intent(prompt: str) -> Optional[Dict[str, str]]:
    """Match common desktop/system intents without calling any LLM."""
    text = (prompt or "").strip()
    low = text.lower()
    if not text:
        return None

    # Brightness: "brightness 40" / "سطوع 40" / "خفّض السطوع"
    m_br = re.search(r"(?:brightness|سطوع|السطوع|إضاءة)\D{0,10}(\d{1,3})", low)
    if m_br:
        pct = max(5, min(100, int(m_br.group(1))))
        return {"intent": "brightness", "command": f"brightnessctl set {pct}%", "summary": f"Set brightness to {pct}%"}

    # Volume: "volume 60" / "صوت 60" / "كتم" / "mute"
    if any(k in low for k in ("mute", "كتم", "اكتم")):
        return {"intent": "volume_mute", "command": "pactl set-sink-mute @DEFAULT_SINK@ toggle", "summary": "Toggle audio mute"}
    m_vol = re.search(r"(?:volume|صوت|الصوت)\D{0,10}(\d{1,3})", low)
    if m_vol:
        pct = max(0, min(150, int(m_vol.group(1))))
        return {"intent": "volume", "command": f"pactl set-sink-volume @DEFAULT_SINK@ {pct}%", "summary": f"Set volume to {pct}%"}

    # Lock screen
    if any(k in low for k in ("lock screen", "lock pc", "اقفل الشاشة", "قفل الشاشة", "قفل")):
        return {"intent": "lock", "command": "/usr/local/bin/vixen-lock", "summary": "Lock screen"}

    # Vault status / lock
    if any(k in low for k in ("vault status", "حالة الخزنة")):
        return {"intent": "vault_status", "command": "/usr/local/sbin/vixen-vault status", "summary": "Check encrypted vault status"}
    if any(k in low for k in ("lock vault", "اقفل الخزنة", "قفل الخزنة")):
        return {"intent": "vault_lock", "command": "/usr/local/sbin/vixen-vault lock", "summary": "Lock encrypted vault"}

    # Snapshots
    if any(k in low for k in ("list snapshots", "show snapshots", "اللقطات", "اعرض اللقطات")):
        return {"intent": "snapshot_list", "command": "/usr/local/sbin/vixen-snapshot list", "summary": "List Btrfs snapshots"}
    if any(k in low for k in ("take snapshot", "create snapshot", "خذ لقطة", "اعمل لقطة", "لقطة جديدة")):
        return {"intent": "snapshot_create", "command": "/usr/local/sbin/vixen-snapshot create --manual hud-checkpoint", "summary": "Create Btrfs snapshot"}

    # Privacy mode
    if any(k in low for k in ("privacy on", "enable privacy", "شغّل الخصوصية", "شغل الخصوصية", "وضع الخصوصية")):
        return {"intent": "privacy_on", "command": "/usr/local/sbin/vixen-privacy on", "summary": "Enable Privacy Mode"}
    if any(k in low for k in ("privacy off", "disable privacy", "طفّي الخصوصية", "طفي الخصوصية")):
        return {"intent": "privacy_off", "command": "/usr/local/sbin/vixen-privacy off", "summary": "Disable Privacy Mode"}

    # Hardware report
    if any(k in low for k in ("hardware report", "hardware doctor", "فحص العتاد", "تقرير العتاد", "طبيب العتاد")):
        return {"intent": "hw_report", "command": "/usr/local/sbin/vixen-hw-adapt report", "summary": "Run hardware report"}

    # Direct GitHub updates
    if any(k in low for k in ("check update", "check updates", "check vixen updates", "فحص التحديثات", "في تحديث")):
        return {"intent": "vixen_update_check", "command": "/usr/local/sbin/vixen-update check", "summary": "Check GitHub for Vixen OS updates"}
    if any(k in low for k in ("update vixen", "upgrade vixen", "حدّث vixen", "حدث vixen", "حدّث النظام", "حدث النظام")):
        return {"intent": "vixen_update_apply", "command": "/usr/local/sbin/vixen-update apply", "summary": "Update Vixen OS from GitHub"}

    # Greetings & Help (instant reply, no shell command needed)
    if any(k in low for k in ("مرحبا", "أهلا", "اهلا", "هلا", "السلام عليكم", "كيفك", "شو بتقدر", "مساعدة", "hello", "hi ", "help")) or low in {"hi", "hey"}:
        is_ar = any("\u0600" <= ch <= "\u06ff" for ch in text)
        return {
            "intent": "greeting",
            "command": "",
            "summary": (
                "هلا! أنا رفيقك Vixen AI. بتقدر تقلي:\n"
                "• بطارية / مساحة / واي فاي / الساعة\n"
                "• سطوع 50 / صوت 60 / كتم\n"
                "• فحص العتاد / خذ لقطة / حدّث Vixen\n"
                "• ربط غوغل (لتفعيل الذكاء الكامل من Google Gemini)"
                if is_ar
                else "Hey! I'm Vixen AI. Try:\n"
                "• battery / disk space / wifi / date\n"
                "• brightness 50 / volume 60 / mute\n"
                "• hardware report / take snapshot / update vixen\n"
                "• google login (to connect full Gemini AI)"
            ),
        }

    # Battery status
    if any(k in low for k in ("بطارية", "البطارية", "الشحن", "battery")):
        return {
            "intent": "battery",
            "command": "upower -i $(upower -e | grep -m1 BAT) 2>/dev/null | grep -E 'state|percentage|time' || echo 'AC / Desktop PC'",
            "summary": "Check battery status",
        }

    # Disk space / storage
    if any(k in low for k in ("مساحة", "القرص", "التخزين", "disk space", "storage")):
        return {"intent": "disk_space", "command": "df -h / /home", "summary": "Check disk space"}

    # Wi-Fi / Network / IP
    if any(k in low for k in ("واي فاي", "الشبكة", "انترنت", "الإنترنت", "wifi", "network", "ip address")):
        return {
            "intent": "network",
            "command": "nmcli -t -f DEVICE,TYPE,STATE,CONNECTION dev status; ip -brief addr",
            "summary": "Check Wi-Fi & network status",
        }

    # Date / Time
    if any(k in low for k in ("الساعة", "الوقت", "التاريخ", "what time", "date")):
        return {"intent": "datetime", "command": "date", "summary": "Show date and time"}

    # Open Chrome / Firefox / Proton VPN / Avatar / App Drawer / Settings
    if any(k in low for k in ("افتح كروم", "كروم", "open chrome", "google chrome")):
        return {"intent": "open_chrome", "command": "google-chrome-stable >/dev/null 2>&1 &", "summary": "Open Google Chrome", "as_user": "1"}
    if any(k in low for k in ("بروتون", "proton vpn", "افتح vpn", "open vpn")) or low == "vpn":
        return {"intent": "open_protonvpn", "command": "protonvpn-app >/dev/null 2>&1 &", "summary": "Open Proton VPN", "as_user": "1"}
    if any(k in low for k in ("تغيير الصورة", "صورة الملف", "صورتي", "change avatar", "profile picture")):
        return {"intent": "avatar_picker", "command": "/usr/local/bin/vixen-avatar-picker >/dev/null 2>&1 &", "summary": "Open Fox Avatar Studio", "as_user": "1"}
    if any(k in low for k in ("درج البرامج", "كل البرامج", "التطبيقات", "app drawer", "all apps")):
        return {"intent": "app_drawer", "command": "/usr/local/bin/vixen-app-drawer >/dev/null 2>&1 &", "summary": "Open App Drawer", "as_user": "1"}
    if any(k in low for k in ("اعدادات النظام", "إعدادات النظام", "system settings")):
        return {"intent": "system_settings", "command": "xfce4-settings-manager >/dev/null 2>&1 &", "summary": "Open System Settings", "as_user": "1"}
    if any(k in low for k in ("متجر سناب", "سناب", "snap store", "open snap")):
        return {"intent": "open_snap_store", "command": "/usr/local/bin/vixen-control >/dev/null 2>&1 &", "summary": "Open Vixen Store (Snap Store)", "as_user": "1"}
    if any(k in low for k in ("افتح المتصفح", "فايرفوكس", "open browser", "open firefox")):
        return {"intent": "open_browser", "command": "google-chrome-stable >/dev/null 2>&1 || firefox-esr >/dev/null 2>&1 &", "summary": "Open Browser", "as_user": "1"}

    # Keyboard layout AR <-> EN toggle
    if any(k in low for k in ("تبديل اللغة", "كيبورد عربي", "كيبورد انكليزي", "لغة الكيبورد", "switch keyboard")):
        return {
            "intent": "switch_keyboard",
            "command": "setxkbmap -layout us,ara -variant , -option grp:alt_shift_toggle",
            "summary": "Enabled AR/EN keyboard switching (Alt+Shift)",
            "as_user": "1",
        }

    # Dock display modes (normal / autohide / translucent)
    if any(k in low for k in ("خفي الشريط", "إخفاء الشريط", "اخفاء الشريط", "خفي الدوك", "hide dock", "autohide dock", "auto hide dock")):
        return {
            "intent": "dock_autohide",
            "command": "/usr/local/bin/vixen-dock-mode autohide",
            "summary": "Enable smart auto-hide for bottom dock",
            "as_user": "1",
        }
    if ("شفاف" in low and ("شريط" in low or "دوك" in low)) or any(k in low for k in ("translucent dock", "transparent dock", "glass dock")):
        return {
            "intent": "dock_translucent",
            "command": "/usr/local/bin/vixen-dock-mode translucent",
            "summary": "Switch bottom dock to translucent glass mode",
            "as_user": "1",
        }
    if any(k in low for k in ("رجع الشريط", "رجّع الشريط", "اظهار الشريط", "إظهار الشريط", "normal dock", "show dock")):
        return {
            "intent": "dock_normal",
            "command": "/usr/local/bin/vixen-dock-mode normal",
            "summary": "Restore bottom dock to always-visible normal mode",
            "as_user": "1",
        }

    # Night Light toggle
    if any(k in low for k in ("الوضع الليلي", "وضع ليلي", "فلتر ليلي", "night light", "night mode")):
        return {
            "intent": "night_light",
            "command": "/usr/local/bin/vixen-quick-controls --toggle-night-light",
            "summary": "Toggle Night Light warm screen filter",
            "as_user": "1",
        }

    # Google / Gemini Sign-In
    if any(k in low for k in ("حساب غوغل", "حساب جوجل", "ربط غوغل", "ربط جوجل", "تسجيل دخول", "google login", "sign in google")):
        return {"intent": "google_login", "command": "/usr/local/bin/vixen-google-auth >/dev/null 2>&1 &", "summary": "Open Google / Gemini Sign-In"}

    # Open core apps
    if any(k in low for k in ("open terminal", "افتح الترمنال", "ترمنال")):
        return {"intent": "open_terminal", "command": "xfce4-terminal", "summary": "Open terminal"}
    if any(k in low for k in ("open files", "افتح الملفات", "ملفات")):
        return {"intent": "open_files", "command": "thunar", "summary": "Open file manager"}
    if any(k in low for k in ("open settings", "control center", "افتح الإعدادات", "مركز التحكم")):
        return {"intent": "open_control", "command": "/usr/local/bin/vixen-control", "summary": "Open Vixen Control Center"}

    return None


def extract_cli_actions(raw_text: str) -> tuple[str, List[Dict[str, object]]]:
    """Parse structured JSON {"reply": "...", "actions": [...]} from gemini-cli output."""
    text = (raw_text or "").strip()
    if not text:
        return ("", [])

    candidates: List[str] = [text]
    m_fence = re.search(r"```(?:json)?\s*(\{.*?\})\s*```", text, re.DOTALL)
    if m_fence:
        candidates.insert(0, m_fence.group(1))
    else:
        start = text.find("{")
        end = text.rfind("}")
        if start != -1 and end > start:
            candidates.append(text[start : end + 1])

    for cand in candidates:
        try:
            obj = json.loads(cand)
        except Exception:
            continue
        if not isinstance(obj, dict):
            continue
        # Handle gemini-cli envelope {"response": "..."} recursively once
        if "response" in obj and isinstance(obj["response"], str) and "actions" not in obj:
            inner = obj["response"].strip()
            if inner != text:
                return extract_cli_actions(inner)
            return (inner, [])
        reply = str(obj.get("reply") or obj.get("text") or "").strip()
        raw_actions = obj.get("actions")
        actions: List[Dict[str, object]] = []
        if isinstance(raw_actions, list):
            for item in raw_actions:
                if isinstance(item, dict) and item.get("command"):
                    actions.append({
                        "tool": "run_shell",
                        "command": str(item["command"]),
                        "summary": str(item.get("summary") or item["command"]),
                        "as_user": bool(item.get("as_user", False)),
                    })
        if reply or actions:
            return (reply, actions)
    return (text, [])


def looks_like_api_key(text: str) -> bool:
    """Return True if user pasted a Google Gemini API key directly."""
    return bool(re.fullmatch(r"AIza[0-9A-Za-z_-]{20,}", (text or "").strip()))


def build_api_contents(
    prompt: str,
    history: Optional[List[Dict[str, str]]] = None,
    screenshot_path: Optional[str] = None,
    audio_path: Optional[str] = None,
) -> List[Dict[str, object]]:
    """Build multi-turn Gemini API contents with optional PNG screenshot and WAV audio."""
    contents: List[Dict[str, object]] = []
    if history:
        for turn in history[-12:]:
            role = "model" if turn.get("role") == "model" else "user"
            txt = str(turn.get("text", "")).strip()
            if txt:
                contents.append({"role": role, "parts": [{"text": txt}]})

    parts: List[Dict[str, object]] = []
    text = (prompt or "").strip()
    if audio_path and not text:
        text = (
            "Listen to this voice command from the user (Levantine Shami Arabic or English). "
            "Understand it, reply concisely in the user's language, and call run_shell if any system or desktop action is requested."
        )
    if text:
        parts.append({"text": text})
    if screenshot_path:
        try:
            with open(screenshot_path, "rb") as fh:
                b64 = base64.b64encode(fh.read()).decode("ascii")
            parts.append({"inline_data": {"mime_type": "image/png", "data": b64}})
        except OSError:
            pass
    if audio_path:
        try:
            with open(audio_path, "rb") as fh:
                b64 = base64.b64encode(fh.read()).decode("ascii")
            parts.append({"inline_data": {"mime_type": "audio/wav", "data": b64}})
        except OSError:
            pass
    if not parts:
        parts.append({"text": "Hello"})
    contents.append({"role": "user", "parts": parts})
    return contents


class GeminiClient:
    """Unified client supporting Gemini API, Google OAuth via gemini-cli, and offline mode."""

    def __init__(self, provider: str = "offline_local", model: str = "gemini-2.5-flash", api_key: str = "", local_llm_url: str = "") -> None:
        self.provider = provider
        self.model = model
        self.api_key = api_key
        self.local_llm_url = local_llm_url

    def ask(
        self,
        prompt: str,
        screenshot_path: Optional[str] = None,
        system_context: str = "",
        audio_path: Optional[str] = None,
        history: Optional[List[Dict[str, str]]] = None,
    ) -> Dict[str, object]:
        # Always try fast deterministic offline intent first when text-only.
        local = parse_offline_intent(prompt)
        if local is not None and not screenshot_path and not audio_path:
            if not local.get("command"):
                return {
                    "provider": "offline_intent",
                    "reply": local["summary"],
                    "actions": [],
                }
            return {
                "provider": "offline_intent",
                "reply": local["summary"],
                "actions": [{
                    "tool": "run_shell",
                    "command": local["command"],
                    "summary": local["summary"],
                    "as_user": bool(local.get("as_user")),
                }],
            }

        if self.provider == "gemini_api" and self.api_key:
            return self._call_gemini_api(prompt, screenshot_path, system_context, audio_path=audio_path, history=history)
        if self.provider == "gemini_cli_oauth":
            if shutil.which("gemini"):
                return self._call_gemini_cli(prompt, system_context, audio_path=audio_path, history=history)
            return {
                "provider": "offline_fallback",
                "reply": (
                    "حساب Google مو مربوط بعد (gemini-cli غير مثبّت). افتح «مركز التحكم ← ذكاء Vixen و Gemini» والصق مفتاح AIza... أو سجّل دخول بحساب Google."
                    "\n(Google account not connected yet — paste a free Gemini API key in Control Center → Vixen AI or sign in with Google.)"
                ),
                "actions": [],
            }
        if self.provider == "offline_local" and self.local_llm_url:
            return self._call_local_llm(prompt, system_context)

        return {
            "provider": "offline_fallback",
            "reply": (
                "أهلاً! لسا ما ربطت حساب Google أو مفتاح Gemini.\n"
                "الصق مفتاح Gemini مباشرة هون (AIza...) أو افتح «مركز التحكم ← ذكاء Vixen و Gemini» أو اكبس زر «🔑 ربط حساب Google / Gemini» فوق."
                "\n(Paste your AIza... key right here or open Control Center → Vixen AI!)"
            ),
            "actions": [],
        }

    def _call_gemini_api(
        self,
        prompt: str,
        screenshot_path: Optional[str],
        system_context: str,
        audio_path: Optional[str] = None,
        history: Optional[List[Dict[str, str]]] = None,
    ) -> Dict[str, object]:
        contents = build_api_contents(prompt, history=history, screenshot_path=screenshot_path, audio_path=audio_path)

        sys_text = (
            "You are Vixen AI, the full-control system & desktop assistant for Vixen OS v2 (Debian 13 + Btrfs + XFCE 4.20). "
            "You can change ANY system or desktop setting using run_shell: "
            "XFCE settings/theme/panels/fonts/DPI via xfconf-query (set as_user=true), "
            "keyboard AR/EN via setxkbmap (as_user=true), display via xrandr (as_user=true), audio via pactl (as_user=true), "
            "brightness via brightnessctl, Wi-Fi/network via nmcli, packages via apt-get install -y or snap install <app> (search via snap find <q>), "
            "snapshots via /usr/local/sbin/vixen-snapshot, updates via /usr/local/sbin/vixen-update, "
            "privacy via /usr/local/sbin/vixen-privacy, and apps like google-chrome-stable, protonvpn-app, thunar, "
            "vixen-control, vixen-avatar-picker, vixen-app-drawer (as_user=true). "
            "When command output is fed back to you, summarize the result clearly in the user's language or issue the next run_shell call if another step is still needed; return no tool calls once done. "
            "Reply concisely in the user's language (Levantine Shami Arabic if asked in Arabic). "
            "Never run apt autoremove --purge and never modify host internal disks or UEFI NVRAM. "
            + system_context
        )
        body = {
            "system_instruction": {"parts": [{"text": sys_text}]},
            "contents": contents,
            "tools": [{"function_declarations": TOOL_DECLARATIONS}],
        }
        url = f"https://generativelanguage.googleapis.com/v1beta/models/{self.model}:generateContent?key={self.api_key}"
        req = urllib.request.Request(
            url,
            data=json.dumps(body).encode("utf-8"),
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=45) as resp:
                data = json.loads(resp.read().decode("utf-8"))
        except urllib.error.URLError as exc:
            return {"provider": "gemini_api", "reply": f"Network/API error: {exc}", "actions": []}

        texts: List[str] = []
        actions: List[Dict[str, str]] = []
        for cand in data.get("candidates", []):
            for part in cand.get("content", {}).get("parts", []):
                if "text" in part:
                    texts.append(part["text"])
                if "functionCall" in part:
                    fc = part["functionCall"]
                    args = fc.get("args") or {}
                    if fc.get("name") == "run_shell" and args.get("command"):
                        actions.append({
                            "tool": "run_shell",
                            "command": str(args["command"]),
                            "summary": str(args.get("summary") or args["command"]),
                            "as_user": bool(args.get("as_user", False)),
                        })
        return {"provider": "gemini_api", "reply": "\n".join(texts).strip(), "actions": actions}

    def _call_gemini_cli(
        self,
        prompt: str,
        system_context: str,
        audio_path: Optional[str] = None,
        history: Optional[List[Dict[str, str]]] = None,
    ) -> Dict[str, object]:
        instr = (
            "You are Vixen AI with full control over Vixen OS (Debian 13 + XFCE 4.20). "
            "Respond ONLY with valid JSON: "
            '{"reply":"short answer in user language","actions":[{"command":"shell cmd","summary":"brief","as_user":false}]}. '
            "Set as_user=true for GUI/XFCE commands (xfconf-query, pactl, xrandr, setxkbmap, google-chrome-stable, protonvpn-app, vixen-avatar-picker, vixen-app-drawer). "
            "When command output is fed back, summarize clearly or return the next action needed; return empty actions once done. "
            "Never run apt autoremove --purge or touch host disks."
        )
        hist_block = ""
        if history:
            lines = []
            for turn in history[-6:]:
                who = "Assistant" if turn.get("role") == "model" else "User"
                lines.append(f"{who}: {str(turn.get('text', ''))[:240]}")
            hist_block = "\nRecent conversation:\n" + "\n".join(lines)
        audio_ref = f"\nListen to audio file @{audio_path} and respond to the spoken command." if audio_path else ""
        full = f"{instr}\n{system_context}{hist_block}{audio_ref}\n\nUser request: {prompt or '(voice command)'}".strip()
        try:
            res = subprocess.run(
                ["gemini", "-p", full, "--output-format", "json"],
                stdin=subprocess.DEVNULL,
                capture_output=True,
                text=True,
                timeout=45,
                check=False,
            )
            out = (res.stdout or res.stderr or "").strip()
            low = out.lower()
            if res.returncode != 0 or any(k in low for k in ("please sign in", "not logged in", "unauthorized", "authentication required", "oauth")):
                extra = (
                    "\n(لتحليل الصوت مباشرةً بجودة أعلى، الصق مفتاح Gemini المجاني في مركز التحكم ← ذكاء Vixen.)"
                    if audio_path
                    else ""
                )
                return {
                    "provider": "gemini_cli_oauth",
                    "reply": (
                        "لسا لازم تسجّل دخول بحساب Google عبر زر «🔑 ربط حساب Google / Gemini» فوق."
                        f"{extra}\n{out[:240]}"
                    ).strip(),
                    "actions": [],
                }
            reply, actions = extract_cli_actions(out)
            return {"provider": "gemini_cli_oauth", "reply": reply, "actions": actions}
        except subprocess.TimeoutExpired:
            return {
                "provider": "gemini_cli_oauth",
                "reply": (
                    "انتهت مهلة gemini-cli (غالباً مو مسجّل دخول). اكبس «🔑 ربط حساب Google / Gemini» فوق."
                    "\n(gemini-cli timed out — click Connect Google / Gemini above.)"
                ),
                "actions": [],
            }
        except Exception as exc:
            return {"provider": "gemini_cli_oauth", "reply": f"gemini-cli error: {exc}", "actions": []}

    def _call_local_llm(self, prompt: str, system_context: str) -> Dict[str, object]:
        body = {
            "messages": [
                {"role": "system", "content": "You are Vixen AI offline assistant. " + system_context},
                {"role": "user", "content": prompt},
            ],
            "temperature": 0.2,
        }
        req = urllib.request.Request(
            self.local_llm_url,
            data=json.dumps(body).encode("utf-8"),
            headers={"Content-Type": "application/json"},
            method="POST",
        )
        try:
            with urllib.request.urlopen(req, timeout=45) as resp:
                data = json.loads(resp.read().decode("utf-8"))
            reply = data["choices"][0]["message"]["content"]
            return {"provider": "offline_local", "reply": reply, "actions": []}
        except Exception:
            return {
                "provider": "offline_local",
                "reply": "Offline mode active (local LLM server not reachable). Built-in quick commands still work!",
                "actions": [],
            }
