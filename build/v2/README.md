# Vixen OS v2.0 — Build & CI Pipeline

Modular image builder, QEMU verifier, and release packaging for **Vixen OS v2.0** (GPT + Btrfs `zstd:3` + hybrid BIOS/UEFI GRUB).

## Quick Commands

### 1. Run Local Unit Tests (Windows or Linux)
```bash
python -m unittest discover -s tests -v
```

### 2. Build Debian Packages (Linux / CI / WSL)
```bash
bash packages/build-debs.sh
# Outputs: out/debs/vixen-{core,theme,apps,ai}_2.0.0~alpha1_all.deb
```

### 3. Build Bootable Btrfs `zstd:3` Image (Linux / CI)
```bash
# Minimal core test image (4 GiB sparse) with debug SSH key for QEMU tests
sudo bash build/v2/build-image.sh --profile core --debug-pubkey /tmp/test_key.pub

# Full image (8 GiB sparse) including vixen-theme and hardware firmware
sudo bash build/v2/build-image.sh --profile full --size-gb 8
```

### 4. Cold-Boot Smoke Test (BIOS + UEFI, `cache=none`)
```bash
bash build/v2/test-qemu-boot.sh --image out/vixen-os-2.0.0-alpha1-core.img --ssh-key /tmp/test_key
```

### 5. Compress Release Artifact + SHA256SUMS
```bash
bash build/v2/release-img.sh --image out/vixen-os-2.0.0-alpha1-full.img --out-dir dist
```

## Automated CI
See [`.github/workflows/build-v2.yml`](../../.github/workflows/build-v2.yml):
1. **`validate`**: runs `shellcheck`, unit tests, and builds all 4 `.deb` packages.
2. **`build-and-test`**: builds a Debian 13 Btrfs `zstd:3` image and cold-boots it in QEMU under both **BIOS** and **UEFI**.
3. Optional release packaging runs on manual `workflow_dispatch` with `build_release_image: true`.

Legacy `v0.1.0-rc1` scripts remain untouched under `build/guest/` and `build/host/` until `v2.0.0` completes real-hardware verification.
