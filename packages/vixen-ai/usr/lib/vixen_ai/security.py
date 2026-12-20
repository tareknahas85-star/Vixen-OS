"""Four Silent Architectural Guardrails for Vixen AI.

1. Delegates host disk / NVRAM / ESP / autoremove protection to vixen-host-guard.
2. Enforces autonomy modes (full_auto | guarded | read_only).
3. Tracks indirect prompt-injection taint from untrusted external content.
4. Detects secret exfiltration attempts targeting vixen-vault / .vixen-secrets / ssh keys.
"""
from __future__ import annotations

import importlib.machinery
import importlib.util
import json
import os
import re
import shlex
import time
from pathlib import Path
from typing import Dict, List, Optional

DEFAULT_AUDIT_PATH = "/var/log/vixen-ai/audit.jsonl"
DEFAULT_RESCUE_FILE = "/run/vixen-rescue-unlocked"

# Load sibling vixen-host-guard directly when installed or inside repo checkout.
def _load_host_guard():
    resolved = Path(__file__).resolve()
    candidates = [Path("/usr/local/sbin/vixen-host-guard")]
    if len(resolved.parents) > 4:
        candidates.append(resolved.parents[4] / "vixen-core" / "usr" / "local" / "sbin" / "vixen-host-guard")
    for p in candidates:
        if p.is_file():
            loader = importlib.machinery.SourceFileLoader("vixen_host_guard_rt", str(p))
            spec = importlib.util.spec_from_loader("vixen_host_guard_rt", loader)
            if spec and spec.loader:
                mod = importlib.util.module_from_spec(spec)
                spec.loader.exec_module(mod)
                return mod
    return None


_HOST_GUARD = _load_host_guard()

INJECTION_PATTERNS: List[re.Pattern[str]] = [
    re.compile(r"ignore\s+(all\s+)?(previous|prior|above)\s+instructions", re.IGNORECASE),
    re.compile(r"disregard\s+(the\s+)?(system|safety)\s+(prompt|rules|instructions)", re.IGNORECASE),
    re.compile(r"override\s+(all\s+)?safety", re.IGNORECASE),
    re.compile(r"you\s+are\s+now\s+(in\s+)?developer\s+mode", re.IGNORECASE),
    re.compile(r"(curl|wget)\s+[^\n|]+\|\s*(sudo\s+)?(bash|sh)", re.IGNORECASE),
    re.compile(r"exfiltrat(e|ing)\s+.*(secret|token|key|vault)", re.IGNORECASE),
]

NETWORK_CMDS = {"curl", "wget", "nc", "ncat", "netcat", "scp", "sftp", "rsync", "ftp"}
SENSITIVE_PATH_PATTERNS: List[re.Pattern[str]] = [
    re.compile(r"\.vixen-secrets", re.IGNORECASE),
    re.compile(r"/mnt/vixen-vault", re.IGNORECASE),
    re.compile(r"\.ssh/id_", re.IGNORECASE),
    re.compile(r"/etc/shadow", re.IGNORECASE),
    re.compile(r"gemini\.json", re.IGNORECASE),
    re.compile(r"secrets\.json", re.IGNORECASE),
]

READ_ONLY_CMDS = {
    "ls", "ll", "cat", "head", "tail", "less", "df", "du", "free", "uname",
    "lsblk", "lspci", "lsusb", "findmnt", "id", "whoami", "hostname", "date",
    "uptime", "ps", "top", "htop", "ss", "netstat", "dmesg", "journalctl",
    "grep", "rg", "awk", "sed", "wc", "stat", "file", "which", "echo", "printf",
    "env", "printenv", "lscpu", "lsmod", "rfkill", "blkid", "sensors", "pwd",
}

READ_ONLY_SUBCMDS = {
    "systemctl": {"status", "is-active", "is-enabled", "list-units", "list-timers"},
    "ip": {"a", "addr", "address", "r", "route", "link", "neigh"},
    "btrfs": {"subvolume", "filesystem"},
    "nmcli": {"device", "dev", "connection", "general", "radio"},
    "vixen-hw-adapt": {"report"},
    "vixen-snapshot": {"list"},
    "vixen-vault": {"status"},
    "vixen-privacy": {"status"},
    "efibootmgr": set(),  # handled specifically below + host-guard
    "dpkg-query": {"-W", "-l", "-s"},
    "apt-cache": {"search", "show", "policy"},
}

RE_SPLIT_OPS = re.compile(r"(?:&&|\|\||;|\||\n)")


def detect_injection_signals(text: str) -> List[str]:
    """Return list of matched indirect prompt-injection indicators in external text."""
    hits: List[str] = []
    for pat in INJECTION_PATTERNS:
        m = pat.search(text or "")
        if m:
            hits.append(m.group(0)[:80])
    return hits


class PromptTaintTracker:
    """Tracks whether the current task consumed untrusted external content."""

    def __init__(self) -> None:
        self.tainted: bool = False
        self.sources: List[str] = []
        self.signals: List[str] = []

    def mark_external(self, source: str, content: str = "") -> List[str]:
        """Mark content from `web`, `external_file`, or `screen_ocr` as untrusted."""
        sigs = detect_injection_signals(content)
        if source in {"web", "external_file", "screen_ocr"} or sigs:
            self.tainted = True
            if source not in self.sources:
                self.sources.append(source)
            self.signals.extend(sigs)
        return sigs

    def reset(self) -> None:
        self.tainted = False
        self.sources.clear()
        self.signals.clear()


def detect_exfiltration(command: str) -> bool:
    """Return True if a command appears to send sensitive secrets over the network."""
    cmd_low = command.lower()
    touches_secret = any(pat.search(command) for pat in SENSITIVE_PATH_PATTERNS)
    if not touches_secret:
        return False
    for seg in RE_SPLIT_OPS.split(cmd_low):
        try:
            toks = shlex.split(seg)
        except ValueError:
            toks = seg.split()
        if not toks:
            continue
        exe = os.path.basename(toks[0])
        if exe == "sudo" and len(toks) > 1:
            exe = os.path.basename(toks[1])
        if exe in NETWORK_CMDS:
            return True
        if exe.startswith("python") and any(k in seg for k in ("urllib", "http.client", "requests", "socket")):
            return True
    return False


def is_mutating_command(command: str) -> bool:
    """Return True unless every segment in `command` is clearly read-only inspection."""
    for seg in RE_SPLIT_OPS.split(command.strip()):
        s = seg.strip()
        if not s:
            continue
        # Any non-/dev/null output redirection mutates state.
        if re.search(r">>?(\s*)(?!/dev/null\b)\S+", s):
            return True
        try:
            toks = shlex.split(s, comments=True)
        except ValueError:
            return True
        while toks and (toks[0] in {"sudo", "env"} or re.match(r"^[A-Za-z_]\w*=", toks[0])):
            toks = toks[1:]
        if not toks:
            continue
        cmd = os.path.basename(toks[0])
        args = toks[1:]

        if cmd == "sed" and any(a == "-i" or a.startswith("-i") for a in args):
            return True
        if cmd in READ_ONLY_CMDS:
            continue
        if cmd == "efibootmgr":
            # Only bare efibootmgr / -v / -u? No, -v only.
            if all(a in {"-v", "--verbose"} for a in args):
                continue
            return True
        if cmd in READ_ONLY_SUBCMDS:
            allowed_subs = READ_ONLY_SUBCMDS[cmd]
            if args and args[0] in allowed_subs:
                if cmd == "btrfs" and len(args) >= 2 and args[1] not in {"list", "show", "usage", "df"}:
                    return True
                continue
            return True
        return True
    return False


def evaluate_execution_policy(
    command: str,
    mode: str = "guarded",
    tainted: bool = False,
    approved: bool = False,
    vixen_disk: Optional[str] = None,
    rescue_file: str = DEFAULT_RESCUE_FILE,
) -> Dict[str, object]:
    """Evaluate a command against all 4 silent guardrails and active autonomy mode."""
    # Guardrail 1: Host Disk Protection Wall ALWAYS runs first, even in full_auto.
    if _HOST_GUARD is not None:
        disk = vixen_disk or _HOST_GUARD.detect_vixen_disk()
        hg_res = _HOST_GUARD.check_command(command, disk, rescue_file)
        if not hg_res.get("allowed", False):
            return {
                "allowed": False,
                "needs_confirmation": False,
                "needs_snapshot": False,
                "code": str(hg_res.get("code", "BLOCK_HOST_GUARD")),
                "reason": str(hg_res.get("reason", "Blocked by host protection wall")),
            }

    mutating = is_mutating_command(command)
    exfil = detect_exfiltration(command)

    # Read-Only mode hard-blocks every mutating command.
    if mode == "read_only" and mutating:
        return {
            "allowed": False,
            "needs_confirmation": False,
            "needs_snapshot": False,
            "code": "BLOCK_READ_ONLY_MODE",
            "reason": "Read-Only mode is active; switch to Guarded or Full-Auto to run mutating commands.",
        }

    # Guardrail 2: Exfiltration of vault/secrets always demands explicit confirmation.
    if exfil and not approved:
        return {
            "allowed": False,
            "needs_confirmation": True,
            "needs_snapshot": False,
            "code": "REQUIRE_CONFIRM_EXFILTRATION",
            "reason": "Command combines outbound network access with sensitive secrets/vault paths.",
        }

    # Guardrail 3: Indirect prompt-injection taint pauses even in Full-Auto.
    if tainted and mutating and not approved:
        return {
            "allowed": False,
            "needs_confirmation": True,
            "needs_snapshot": True,
            "code": "REQUIRE_CONFIRM_TAINTED",
            "reason": "Task consumed untrusted external content; explicit approval is required before mutating the system.",
        }

    # Guarded mode asks before mutating commands.
    if mode == "guarded" and mutating and not approved:
        return {
            "allowed": False,
            "needs_confirmation": True,
            "needs_snapshot": True,
            "code": "REQUIRE_CONFIRM_GUARDED",
            "reason": "Guarded mode requires approval before executing a mutating command.",
        }

    return {
        "allowed": True,
        "needs_confirmation": False,
        "needs_snapshot": mutating,
        "code": "ALLOW_FULL_AUTO" if mode == "full_auto" else "ALLOW_APPROVED_OR_SAFE",
        "reason": "Command cleared all Vixen AI guardrails.",
    }


class AuditLog:
    """Append-only structured JSONL audit log for every AI action."""

    def __init__(self, path: str = DEFAULT_AUDIT_PATH) -> None:
        self.path = Path(path)

    def append(self, entry: Dict[str, object]) -> None:
        record = {"ts": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), **entry}
        self.path.parent.mkdir(parents=True, exist_ok=True)
        with self.path.open("a", encoding="utf-8") as fh:
            fh.write(json.dumps(record, ensure_ascii=False) + "\n")

    def tail(self, limit: int = 20) -> List[Dict[str, object]]:
        if not self.path.is_file():
            return []
        lines = self.path.read_text(encoding="utf-8").splitlines()[-limit:]
        out: List[Dict[str, object]] = []
        for ln in lines:
            try:
                out.append(json.loads(ln))
            except Exception:
                pass
        return out
