# Vixen OS v2.0 — Build & CI Workspace

This directory will house the modular **Vixen OS v2.0** image builder and verification pipeline (implemented in Phase 2):

1. **Package build (`packages/build-debs.sh`):** compiles `vixen-core`, `vixen-theme`, `vixen-apps`, and `vixen-ai` into `out/debs/`.
2. **Base & desktop image assembly:** uses `mmdebstrap` on Debian 13 (`trixie`) targeting a GPT disk image with:
   - `p1` `bios_grub` (`1 MiB`)
   - `p2` `VIXEN-ESP` FAT32 (`512 MiB`, `grub-install --force-extra-removable --no-nvram --uefi-secure-boot`)
   - `p3` `vixen-root` Btrfs (`compress=zstd:3,noatime`) with `@`, `@home`, `@snapshots`, `@var-log`
3. **Automated QEMU smoke tests:** cold-boots the built image with `cache=none` in both **BIOS** and **UEFI** modes.
4. **Release artifacts:** compresses to `.img.xz` with `SHA256SUMS` via free GitHub Actions CI.

Legacy `v0.1.0-rc1` build scripts remain untouched under `build/guest/` and `build/host/` until `v2.0.0` completes real-hardware verification.

See [`docs/v2/ARCHITECTURE.md`](../../docs/v2/ARCHITECTURE.md) and [`docs/v2/DESIGN-SYSTEM.md`](../../docs/v2/DESIGN-SYSTEM.md).
