"""Unit tests for Vixen OS direct GitHub updater (`vixen-update`)."""
from __future__ import annotations

import hashlib
import importlib.machinery
import importlib.util
import json
import os
import sys
import tempfile
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT / "packages" / "vixen-ai" / "usr" / "lib"))

from vixen_ai.gemini_client import parse_offline_intent  # noqa: E402


def load_updater():
    path = REPO_ROOT / "packages/vixen-core/usr/local/sbin/vixen-update"
    loader = importlib.machinery.SourceFileLoader("vixen_update_mod", str(path))
    spec = importlib.util.spec_from_loader("vixen_update_mod", loader)
    assert spec and spec.loader
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


vup = load_updater()


class TestVixenUpdate(unittest.TestCase):
    def test_compare_deb_versions(self):
        self.assertEqual(vup.compare_deb_versions("2.0.0~alpha1", "2.0.0~git202612200540.abc1234"), -1)
        self.assertEqual(vup.compare_deb_versions("2.0.0~git202612200540.abc1234", "2.0.0~git202612200600.def5678"), -1)
        self.assertEqual(vup.compare_deb_versions("2.0.0~git202612200600.def5678", "2.0.0"), -1)
        self.assertEqual(vup.compare_deb_versions("2.0.0", "2.0.0"), 0)
        self.assertEqual(vup.compare_deb_versions("2.0.1", "2.0.0"), 1)

    def test_verify_manifest_and_sums(self):
        sha = "a" * 64
        manifest = {
            "channel": "v2",
            "version": "2.0.0~git202612200540.abc1234",
            "packages": {
                "vixen-core": {
                    "version": "2.0.0~git202612200540.abc1234",
                    "filename": "vixen-core_2.0.0~git202612200540.abc1234_all.deb",
                    "sha256": sha,
                    "size": 12345,
                }
            },
        }
        sums = f"{sha}  vixen-core_2.0.0~git202612200540.abc1234_all.deb\n"
        verified = vup.verify_manifest_and_sums(manifest, sums)
        self.assertIn("vixen-core", verified)

        with self.assertRaises(ValueError):
            vup.verify_manifest_and_sums(manifest, f"{'b' * 64}  vixen-core_2.0.0~git202612200540.abc1234_all.deb\n")
        with self.assertRaises(ValueError):
            vup.verify_manifest_and_sums(manifest, "")

    def test_verify_file_sha256(self):
        with tempfile.TemporaryDirectory() as tmp:
            p = os.path.join(tmp, "pkg.deb")
            data = b"fake-deb-payload"
            Path(p).write_bytes(data)
            digest = hashlib.sha256(data).hexdigest()
            vup.verify_file_sha256(p, digest)

            with self.assertRaises(ValueError):
                vup.verify_file_sha256(p, "0" * 64)

            empty = os.path.join(tmp, "empty.deb")
            Path(empty).write_bytes(b"")
            with self.assertRaises(ValueError):
                vup.verify_file_sha256(empty, hashlib.sha256(b"").hexdigest())

    def test_compute_updates_only_installed(self):
        verified = {
            "vixen-core": {"version": "2.0.0~git2", "filename": "c.deb", "sha256": "a" * 64, "size": 10},
            "vixen-theme": {"version": "2.0.0~git2", "filename": "t.deb", "sha256": "b" * 64, "size": 10},
            "vixen-apps": {"version": "2.0.0~git2", "filename": "a.deb", "sha256": "c" * 64, "size": 10},
            "vixen-ai": {"version": "2.0.0~git1", "filename": "i.deb", "sha256": "d" * 64, "size": 10},
        }
        installed = {"vixen-core": "2.0.0~git1", "vixen-ai": "2.0.0~git1"}
        updates = vup.compute_updates(installed, verified)
        self.assertEqual([u["package"] for u in updates], ["vixen-core"])

    def test_fetch_channel_metadata_fallback(self):
        sha = "c" * 64
        manifest = {
            "channel": "v2",
            "version": "2.0.0~git2",
            "packages": {
                "vixen-core": {"version": "2.0.0~git2", "filename": "c.deb", "sha256": sha, "size": 99}
            },
        }
        sums = f"{sha}  c.deb\n"

        def mock_fetch(url: str) -> bytes:
            if "primary.example" in url:
                raise RuntimeError("HTTP 404")
            if url.endswith("/manifest.json"):
                return json.dumps(manifest).encode("utf-8")
            if url.endswith("/SHA256SUMS"):
                return sums.encode("utf-8")
            raise AssertionError(f"unexpected url: {url}")

        active, got_m, _sums, verified = vup.fetch_channel_metadata(
            ["https://primary.example/apt/v2", "https://fallback.example/apt/v2"],
            fetch_fn=mock_fetch,
        )
        self.assertEqual(active, "https://fallback.example/apt/v2")
        self.assertEqual(got_m["version"], "2.0.0~git2")
        self.assertIn("vixen-core", verified)

    def test_offline_update_intents(self):
        self.assertEqual(parse_offline_intent("حدّث Vixen")["command"], "/usr/local/sbin/vixen-update apply")
        self.assertEqual(parse_offline_intent("update vixen")["command"], "/usr/local/sbin/vixen-update apply")
        self.assertEqual(parse_offline_intent("check vixen updates")["command"], "/usr/local/sbin/vixen-update check")
        self.assertEqual(parse_offline_intent("فحص التحديثات")["command"], "/usr/local/sbin/vixen-update check")


if __name__ == "__main__":
    unittest.main()
