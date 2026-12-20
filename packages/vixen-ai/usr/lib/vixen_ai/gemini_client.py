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
        "description": "Execute a system shell command on Vixen OS through the audited vixen-execd daemon.",
        "parameters": {
            "type": "OBJECT",
            "properties": {
                "command": {"type": "STRING", "description": "Shell command to run"},
                "summary": {"type": "STRING", "description": "Short explanation shown in the HUD timeline"},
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

    # Open core apps
    if any(k in low for k in ("open terminal", "افتح الترمنال", "ترمنال")):
        return {"intent": "open_terminal", "command": "xfce4-terminal", "summary": "Open terminal"}
    if any(k in low for k in ("open files", "افتح الملفات", "ملفات")):
        return {"intent": "open_files", "command": "thunar", "summary": "Open file manager"}
    if any(k in low for k in ("open settings", "control center", "افتح الإعدادات", "مركز التحكم")):
        return {"intent": "open_control", "command": "/usr/local/bin/vixen-control", "summary": "Open Vixen Control Center"}

    return None


class GeminiClient:
    """Unified client supporting Gemini API, Google OAuth via gemini-cli, and offline mode."""

    def __init__(self, provider: str = "offline_local", model: str = "gemini-2.5-flash", api_key: str = "", local_llm_url: str = "") -> None:
        self.provider = provider
        self.model = model
        self.api_key = api_key
        self.local_llm_url = local_llm_url

    def ask(self, prompt: str, screenshot_path: Optional[str] = None, system_context: str = "") -> Dict[str, object]:
        # Always try fast deterministic offline intent first.
        local = parse_offline_intent(prompt)
        if local is not None and not screenshot_path:
            return {
                "provider": "offline_intent",
                "reply": local["summary"],
                "actions": [{"tool": "run_shell", "command": local["command"], "summary": local["summary"]}],
            }

        if self.provider == "gemini_api" and self.api_key:
            return self._call_gemini_api(prompt, screenshot_path, system_context)
        if self.provider == "gemini_cli_oauth" and shutil.which("gemini"):
            return self._call_gemini_cli(prompt, system_context)
        if self.provider == "offline_local" and self.local_llm_url:
            return self._call_local_llm(prompt, system_context)

        return {
            "provider": "offline_fallback",
            "reply": "No online AI provider configured yet. Connect Google Account or a free Gemini API key in Vixen Control Center.",
            "actions": [],
        }

    def _call_gemini_api(self, prompt: str, screenshot_path: Optional[str], system_context: str) -> Dict[str, object]:
        parts: List[Dict[str, object]] = [{"text": prompt}]
        if screenshot_path:
            try:
                with open(screenshot_path, "rb") as fh:
                    b64 = base64.b64encode(fh.read()).decode("ascii")
                parts.append({"inline_data": {"mime_type": "image/png", "data": b64}})
            except OSError:
                pass

        sys_text = (
            "You are Vixen AI, the system assistant for Vixen OS v2 (Debian 13 + Btrfs + XFCE). "
            "Reply concisely in the user's language (Levantine Shami Arabic if asked in Arabic). "
            "Never run apt autoremove --purge and never modify host internal disks or UEFI NVRAM. "
            + system_context
        )
        body = {
            "system_instruction": {"parts": [{"text": sys_text}]},
            "contents": [{"role": "user", "parts": parts}],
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
                        })
        return {"provider": "gemini_api", "reply": "\n".join(texts).strip(), "actions": actions}

    def _call_gemini_cli(self, prompt: str, system_context: str) -> Dict[str, object]:
        full = f"{system_context}\n\nUser request: {prompt}".strip()
        try:
            out = subprocess.check_output(
                ["gemini", "-p", full, "--output-format", "json"],
                text=True,
                stderr=subprocess.STDOUT,
                timeout=90,
            )
            try:
                parsed = json.loads(out)
                reply = str(parsed.get("response") or parsed.get("text") or out)
            except Exception:
                reply = out.strip()
            return {"provider": "gemini_cli_oauth", "reply": reply, "actions": []}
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
