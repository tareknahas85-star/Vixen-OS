"""Configuration and secret storage helpers for Vixen AI."""
from __future__ import annotations

import json
import os
from pathlib import Path
from typing import Dict

VALID_MODES = ("full_auto", "guarded", "read_only")
VALID_PROVIDERS = ("gemini_api", "gemini_cli_oauth", "offline_local")

SYSTEM_CONFIG_PATH = Path("/etc/vixen/ai-config.json")
USER_CONFIG_PATH = Path.home() / ".config" / "vixen-ai" / "config.json"
VAULT_SECRET_PATH = Path("/mnt/vixen-vault/.vixen-secrets/gemini.json")
USER_SECRET_PATH = Path.home() / ".config" / "vixen-ai" / "secrets.json"

DEFAULT_CONFIG: Dict[str, object] = {
    "mode": "full_auto",
    "provider": "offline_local",
    "model": "gemini-2.5-flash",
    "auto_snapshot": True,
    "local_llm_url": "http://127.0.0.1:8080/v1/chat/completions",
}


def load_config(path: Path | None = None) -> Dict[str, object]:
    cfg = dict(DEFAULT_CONFIG)
    candidates = [path] if path is not None else [SYSTEM_CONFIG_PATH, USER_CONFIG_PATH]
    for p in candidates:
        if p is not None and p.is_file():
            try:
                loaded = json.loads(p.read_text(encoding="utf-8"))
                if isinstance(loaded, dict):
                    cfg.update(loaded)
            except Exception:
                pass
    if cfg.get("mode") not in VALID_MODES:
        cfg["mode"] = "guarded"
    if cfg.get("provider") not in VALID_PROVIDERS:
        cfg["provider"] = "offline_local"
    return cfg


def save_config(cfg: Dict[str, object], path: Path | None = None) -> Path:
    if cfg.get("mode") not in VALID_MODES:
        raise ValueError(f"invalid mode: {cfg.get('mode')}")
    if cfg.get("provider") not in VALID_PROVIDERS:
        raise ValueError(f"invalid provider: {cfg.get('provider')}")
    target = path or (SYSTEM_CONFIG_PATH if os.geteuid() == 0 else USER_CONFIG_PATH) if hasattr(os, "geteuid") else (path or USER_CONFIG_PATH)
    target.parent.mkdir(parents=True, exist_ok=True)
    tmp = target.with_suffix(".tmp")
    tmp.write_text(json.dumps(cfg, indent=2) + "\n", encoding="utf-8")
    os.replace(tmp, target)
    return target


def load_api_key() -> str:
    env_key = os.environ.get("GEMINI_API_KEY", "").strip()
    if env_key:
        return env_key
    for p in (VAULT_SECRET_PATH, USER_SECRET_PATH):
        try:
            if p.is_file():
                data = json.loads(p.read_text(encoding="utf-8"))
                key = str(data.get("api_key", "")).strip()
                if key:
                    return key
        except OSError:
            continue
        except Exception:
            continue
    return ""


def save_api_key(api_key: str, prefer_vault: bool = True) -> Path:
    payload = json.dumps({"api_key": api_key.strip()}) + "\n"
    candidates: list[Path] = []
    if prefer_vault:
        try:
            if VAULT_SECRET_PATH.parent.parent.is_dir():
                candidates.append(VAULT_SECRET_PATH)
        except OSError:
            pass
    candidates.append(USER_SECRET_PATH)

    last_err: Exception | None = None
    for target in candidates:
        try:
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_text(payload, encoding="utf-8")
            try:
                os.chmod(target, 0o600)
            except OSError:
                pass
            return target
        except OSError as exc:
            last_err = exc
            continue
    if last_err is not None:
        raise last_err
    return USER_SECRET_PATH
