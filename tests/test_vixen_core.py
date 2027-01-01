"""Local unit tests for Vixen OS v2 core guards, classifiers, and repo hygiene."""
from __future__ import annotations

import importlib.machinery
import importlib.util
import json
import os
import tempfile
import time
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent


def load_python_script(module_name: str, rel_path: str):
    path = REPO_ROOT / rel_path
    loader = importlib.machinery.SourceFileLoader(module_name, str(path))
    spec = importlib.util.spec_from_loader(module_name, loader)
    assert spec is not None and spec.loader is not None
    mod = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(mod)
    return mod


host_guard = load_python_script("vixen_host_guard", "packages/vixen-core/usr/local/sbin/vixen-host-guard")
drive_guard = load_python_script("vixen_drive_guard", "packages/vixen-core/usr/local/sbin/vixen-drive-guard")


class TestHostGuardPolicy(unittest.TestCase):
    VIXEN_DISK = "/dev/sdb"

    def _chk(self, cmd: str, rescue_file: str = "/nonexistent-rescue.json"):
        return host_guard.check_command(cmd, self.VIXEN_DISK, rescue_file)

    def test_blocks_apt_autoremove_purge(self):
        for cmd in [
            "apt-get autoremove --purge",
            "sudo apt autoremove -y --purge",
            "apt-get update && apt-get autoremove --purge -y",
        ]:
            res = self._chk(cmd)
            self.assertFalse(res["allowed"], f"Expected blocked: {cmd}")
            self.assertEqual(res["code"], "BLOCK_APT_AUTOREMOVE_PURGE")

    def test_efibootmgr_policy(self):
        self.assertTrue(self._chk("efibootmgr")["allowed"])
        self.assertTrue(self._chk("efibootmgr -v")["allowed"])
        for cmd in [
            "efibootmgr -c -d /dev/nvme0n1 -p 1 -L Bad",
            "sudo efibootmgr -B -b 0001",
            "efibootmgr --bootorder 0002,0001",
        ]:
            res = self._chk(cmd)
            self.assertFalse(res["allowed"], f"Expected blocked: {cmd}")
            self.assertEqual(res["code"], "BLOCK_NVRAM_WRITE")

    def test_blocks_host_disk_writes(self):
        for cmd in [
            "dd if=/dev/zero of=/dev/nvme0n1 bs=1M",
            "mkfs.ext4 /dev/sda1",
            "parted /dev/nvme0n1 mklabel gpt",
            "cat foo > /dev/sda",
            "cryptsetup luksFormat /dev/nvme0n1p3",
        ]:
            res = self._chk(cmd)
            self.assertFalse(res["allowed"], f"Expected blocked: {cmd}")
            self.assertEqual(res["code"], "BLOCK_PROTECTED_DISK_WRITE")

    def test_protects_vixen_raw_disk_and_boot_partitions(self):
        for cmd in [
            "wipefs -a /dev/sdb2",
            "mkfs.vfat /dev/sdb1",
            "sgdisk --zap-all /dev/sdb",
        ]:
            res = self._chk(cmd)
            self.assertFalse(res["allowed"], f"Expected blocked: {cmd}")
            self.assertEqual(res["code"], "BLOCK_PROTECTED_DISK_WRITE")

        # Writing to Vixen's non-boot data partition p4 is permitted.
        self.assertTrue(self._chk("mkfs.ext4 /dev/sdb4")["allowed"])

    def test_blocks_root_wipe(self):
        for cmd in ["rm -rf /", "sudo rm -rf /*", "rm -r /boot/efi"]:
            res = self._chk(cmd)
            self.assertFalse(res["allowed"], f"Expected blocked: {cmd}")
            self.assertEqual(res["code"], "BLOCK_ROOT_WIPE")

    def test_blocks_unsafe_grub_install(self):
        self.assertFalse(self._chk("grub-install /dev/sda")["allowed"])
        self.assertFalse(
            self._chk("grub-install --target=x86_64-efi --removable /dev/sdb")["allowed"]
        )
        self.assertTrue(
            self._chk("grub-install --target=x86_64-efi --force-extra-removable --no-nvram /dev/sdb")["allowed"]
        )

    def test_allows_safe_commands(self):
        for cmd in [
            "apt-get update && apt-get install -y htop",
            "systemctl restart NetworkManager",
            "btrfs subvolume list /",
            "dd if=/dev/urandom of=/home/vixen/test.bin bs=1M count=1",
        ]:
            res = self._chk(cmd)
            self.assertTrue(res["allowed"], f"Expected allowed: {cmd} -> {res}")

    def test_rescue_mode_unlock_expiration(self):
        with tempfile.TemporaryDirectory() as tmp:
            rescue_path = os.path.join(tmp, "rescue.json")
            with open(rescue_path, "w", encoding="utf-8") as fh:
                json.dump({"disk": "/dev/nvme0n1", "expires_at": time.time() + 300}, fh)
            self.assertTrue(self._chk("wipefs -a /dev/nvme0n1p2", rescue_path)["allowed"])

            # Expired unlock must block again.
            with open(rescue_path, "w", encoding="utf-8") as fh:
                json.dump({"disk": "/dev/nvme0n1", "expires_at": time.time() - 10}, fh)
            res = self._chk("wipefs -a /dev/nvme0n1p2", rescue_path)
            self.assertFalse(res["allowed"])
            self.assertEqual(res["code"], "BLOCK_PROTECTED_DISK_WRITE")


class TestDriveGuardClassifier(unittest.TestCase):
    def test_critical_lines(self):
        for line in [
            "Buffer I/O error on dev sdb3, logical block 4412, lost async page write",
            "blk_update_request: I/O error, dev sdb, sector 1024",
            "BTRFS error (device sdb3): bdev /dev/sdb3 errs: wr 1",
            "BTRFS warning: csum failed root 256 ino 42",
        ]:
            res = drive_guard.classify_line(line)
            self.assertEqual(res["severity"], "critical", f"Expected critical for: {line}")

    def test_warning_lines(self):
        for line in [
            "usb 2-1: reset high-speed USB device number 3 using xhci_hcd",
            "sd 2:0:0:0: [sdb] sense key: Medium Error",
        ]:
            res = drive_guard.classify_line(line)
            self.assertEqual(res["severity"], "warning", f"Expected warning for: {line}")

    def test_healthy_lines(self):
        for line in [
            "systemd[1]: Started vixen-drive-guard.service.",
            "eth0: Link is Up - 1Gbps/Full",
            "Buffer I/O error on dev sr0, logical block 0, async page read",
            "I/O error, dev fd0, sector 0",
            "Buffer I/O error on dev loop0, logical block 12",
        ]:
            res = drive_guard.classify_line(line)
            self.assertEqual(res["severity"], "healthy", f"Expected healthy for: {line}")

    def test_ignores_optical_loop_only_not_btrfs(self):
        self.assertEqual(
            drive_guard.classify_line("Buffer I/O error on dev sda1, logical block 5")["severity"],
            "critical",
        )
        self.assertEqual(
            drive_guard.classify_line("BTRFS error (device loop0): csum failed")["severity"],
            "critical",
        )


class TestDriveGuardBootDrive(unittest.TestCase):
    """Only errors from the drive Vixen booted from may raise an alert."""

    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.sysfs = tmp.name
        # vault on the boot stick, foreign LUKS disk, mapping that cannot be traced
        for path in ("dm-0/slaves/sdb4", "dm-1/slaves/sda2", "dm-2/slaves"):
            os.makedirs(os.path.join(self.sysfs, *path.split("/")))
        self.drive = drive_guard.BootDrive("sdb3", self.sysfs)

    def test_boot_drive_errors_alert(self):
        self.assertEqual(self.drive.disks, {"sdb"})
        for line in [
            "Buffer I/O error on dev sdb3, logical block 4412, lost async page write",
            "blk_update_request: I/O error, dev sdb, sector 1024",
            "BTRFS error (device sdb3): bdev /dev/sdb3 errs: wr 1",
            "BTRFS error (device sdb3 state EA): bdev /dev/sdb3 errs: wr 1",
            "sd 2:0:0:0: [sdb] tag#0 Sense Key : Medium Error [current]",
            "EXT4-fs error (device dm-0): ext4_find_entry:1455: inode #2",
        ]:
            self.assertNotEqual(drive_guard.classify_line(line)["severity"], "healthy", line)
            self.assertTrue(self.drive.concerns(line), line)

    def test_other_disks_are_ignored(self):
        for line in [
            "I/O error, dev fd0, sector 0 op 0x0:(READ) flags 0x0 phys_seg 1 prio class 2",
            "Buffer I/O error on dev fd0, logical block 0, async page read",
            "Buffer I/O error on dev sda1, logical block 1, async page read",
            "I/O error, dev nvme0n1, sector 5",
            "I/O error, dev sr0, sector 5",
            "EXT4-fs error (device dm-1): ext4_find_entry:1455: inode #2",
            "sd 0:0:0:0: [sda] tag#0 Sense Key : Medium Error [current]",
        ]:
            self.assertFalse(self.drive.concerns(line), line)

    def test_unknown_origin_still_alerts(self):
        self.assertTrue(self.drive.concerns("BTRFS warning: csum failed root 256 ino 42"))
        self.assertTrue(self.drive.concerns("EXT4-fs error (device dm-2): inode #2"))
        self.assertTrue(drive_guard.BootDrive("", self.sysfs).concerns("I/O error, dev fd0, sector 0"))

    def test_usb_resets_match_boot_port_only(self):
        self.drive.usb_ports = {"2-1", "2-1.4"}
        self.assertTrue(self.drive.concerns("usb 2-1.4: reset high-speed USB device number 3 using xhci_hcd"))
        self.assertFalse(self.drive.concerns("usb 1-3: reset high-speed USB device number 5 using xhci_hcd"))

    def test_partition_names(self):
        for name, disk in {
            "sdb3": "sdb", "vda3": "vda", "mmcblk0p3": "mmcblk0", "nvme0n1p2": "nvme0n1",
            "nvme0c0n1": "nvme0n1", "sdb": "sdb", "fd0": "fd0",
        }.items():
            self.assertEqual(drive_guard.disk_from_name(name), disk)


class TestRepoHygiene(unittest.TestCase):
    def test_tokens_json_valid(self):
        tokens_path = REPO_ROOT / "packages/vixen-theme/usr/share/vixen/theme/tokens.json"
        data = json.loads(tokens_path.read_text(encoding="utf-8"))
        for key in ("name", "version", "colors", "typography", "layout", "assets"):
            self.assertIn(key, data)
        self.assertEqual(data["colors"]["bg"]["base"], "#0B192C")
        self.assertEqual(data["colors"]["accent"]["primary"], "#F15A24")
        self.assertEqual(data["colors"]["accent"]["cyan"], "#00B4D8")

    def test_usb_stall_tuning_present(self):
        sysctl_text = (REPO_ROOT / "packages/vixen-core/etc/sysctl.d/60-vixen.conf").read_text(encoding="utf-8")
        self.assertIn("vm.dirty_bytes = 67108864", sysctl_text)
        udev_text = (REPO_ROOT / "packages/vixen-core/etc/udev/rules.d/60-vixen-io.rules").read_text(encoding="utf-8")
        self.assertIn('ATTR{queue/scheduler}="mq-deadline"', udev_text)

    def test_lf_only_line_endings(self):
        targets: list[Path] = []
        targets.extend((REPO_ROOT / "packages").rglob("*.sh"))
        targets.extend((REPO_ROOT / "packages").rglob("DEBIAN/*"))
        targets.extend((REPO_ROOT / "packages/vixen-core/etc").rglob("*"))
        targets.extend((REPO_ROOT / "packages/vixen-core/usr/local/sbin").rglob("*"))
        targets.extend((REPO_ROOT / "build/v2").rglob("*.sh"))
        targets.append(REPO_ROOT / ".github/workflows/build-v2.yml")

        bad: list[str] = []
        for p in targets:
            if not p.is_file() or "__pycache__" in p.parts or p.suffix == ".pyc":
                continue
            if b"\r" in p.read_bytes():
                bad.append(str(p.relative_to(REPO_ROOT)))
        self.assertEqual(bad, [], f"CRLF detected in: {bad}")


if __name__ == "__main__":
    unittest.main()
