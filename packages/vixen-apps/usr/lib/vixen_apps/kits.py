"""Vixen Store & Kits catalog loader and explicit package diff calculator."""
from __future__ import annotations

import json
from pathlib import Path
from typing import Dict, Iterable, List, Set, Tuple

DEFAULT_KITS_PATH = "/usr/share/vixen/kits.json"
REQUIRED_KIT_KEYS = ("id", "category", "name_en", "name_ar", "desc_en", "desc_ar", "packages")


def load_kits(path: str = DEFAULT_KITS_PATH) -> Dict[str, object]:
    data = json.loads(Path(path).read_text(encoding="utf-8"))
    validate_catalog(data)
    return data


def validate_catalog(catalog: Dict[str, object]) -> None:
    if not isinstance(catalog, dict) or "kits" not in catalog:
        raise ValueError("kits catalog must be a dict containing 'kits'")
    kits = catalog["kits"]
    if not isinstance(kits, list) or not kits:
        raise ValueError("'kits' must be a non-empty list")
    seen: Set[str] = set()
    for item in kits:
        for k in REQUIRED_KIT_KEYS:
            if k not in item:
                raise ValueError(f"kit missing key '{k}': {item}")
        kid = str(item["id"])
        if kid in seen:
            raise ValueError(f"duplicate kit id: {kid}")
        seen.add(kid)
        pkgs = item["packages"]
        if not isinstance(pkgs, list) or not pkgs:
            raise ValueError(f"kit '{kid}' must define a non-empty packages list")


def compute_package_diff(
    selected_ids: Iterable[str],
    installed_packages: Set[str],
    catalog: Dict[str, object],
) -> Tuple[List[str], List[str]]:
    """Return (to_install, to_remove) explicit Debian package names.

    Never emits autoremove; packages are installed or removed by exact name only.
    """
    selected = set(selected_ids)
    to_install: List[str] = []
    to_remove: List[str] = []
    keep_set: Set[str] = set()

    kits: List[Dict[str, object]] = catalog["kits"]  # type: ignore[assignment]
    for kit in kits:
        if str(kit["id"]) in selected:
            for pkg in kit["packages"]:  # type: ignore[attr-defined]
                keep_set.add(str(pkg))

    for kit in kits:
        kid = str(kit["id"])
        pkgs = [str(p) for p in kit["packages"]]  # type: ignore[attr-defined]
        if kid in selected:
            for p in pkgs:
                if p not in installed_packages and p not in to_install:
                    to_install.append(p)
        else:
            for p in pkgs:
                if p in installed_packages and p not in keep_set and p not in to_remove:
                    to_remove.append(p)

    return to_install, to_remove
