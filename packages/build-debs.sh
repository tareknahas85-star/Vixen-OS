#!/usr/bin/env bash
# Build all Vixen OS v2 Debian (.deb) packages, SHA256SUMS, and manifest.json into out/debs/.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG_DIR="$ROOT_DIR/packages"
OUT_DIR="$ROOT_DIR/out/debs"
PACKAGES=(vixen-core vixen-theme vixen-apps vixen-ai)
OVERRIDE_VERSION="${VIXEN_DEB_VERSION:-}"
CHANNEL="${VIXEN_CHANNEL:-v2}"

usage() {
  cat <<'EOF'
Usage: build-debs.sh [--version <deb-version>] [--channel <channel>]
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --version) OVERRIDE_VERSION="$2"; shift 2 ;;
    --channel) CHANNEL="$2"; shift 2 ;;
    -h|--help) usage; exit 0 ;;
    *) echo "FATAL: unknown option $1" >&2; usage; exit 2 ;;
  esac
done

command -v dpkg-deb >/dev/null 2>&1 || {
  echo "FATAL: dpkg-deb is required (run on Debian/Ubuntu or inside CI/WSL)." >&2
  exit 1
}

STAGE_ROOT="$(mktemp -d /tmp/vixen-debs-stage.XXXXXX)"
cleanup() { rm -rf "$STAGE_ROOT"; }
trap cleanup EXIT

mkdir -p "$OUT_DIR"
rm -f "$OUT_DIR"/*.deb "$OUT_DIR/SHA256SUMS" "$OUT_DIR/manifest.json"

for pkg in "${PACKAGES[@]}"; do
  src="$PKG_DIR/$pkg"
  ctrl="$src/DEBIAN/control"
  if [[ ! -f "$ctrl" ]]; then
    echo "FATAL: missing control file: $ctrl" >&2
    exit 1
  fi

  staged="$STAGE_ROOT/$pkg"
  cp -a "$src" "$staged"
  if [[ -n "$OVERRIDE_VERSION" ]]; then
    sed -i "s/^Version: .*/Version: ${OVERRIDE_VERSION}/" "$staged/DEBIAN/control"
  fi

  name="$(awk -F': ' '/^Package:/{print $2}' "$staged/DEBIAN/control")"
  ver="$(awk -F': ' '/^Version:/{print $2}' "$staged/DEBIAN/control")"
  arch="$(awk -F': ' '/^Architecture:/{print $2}' "$staged/DEBIAN/control")"
  if [[ -z "$name" || -z "$ver" || -z "$arch" ]]; then
    echo "FATAL: incomplete metadata in $staged/DEBIAN/control" >&2
    exit 1
  fi

  for s in preinst postinst prerm postrm; do
    [[ -f "$staged/DEBIAN/$s" ]] && chmod 0755 "$staged/DEBIAN/$s"
  done

  dest="$OUT_DIR/${name}_${ver}_${arch}.deb"
  echo "Building $dest ..."
  dpkg-deb --build --root-owner-group "$staged" "$dest" >/dev/null
  dpkg-deb --info "$dest" | grep -E "Package:|Version:|Architecture:|Depends:" | sed 's/^/  /'
done

(cd "$OUT_DIR" && sha256sum -- *.deb > SHA256SUMS)

COMMIT_SHA="$(git -C "$ROOT_DIR" rev-parse --short HEAD 2>/dev/null || echo "unknown")"
python3 - "$OUT_DIR" "$CHANNEL" "$OVERRIDE_VERSION" "$COMMIT_SHA" <<'PY'
import glob, hashlib, json, os, sys, time

out_dir, channel, override_ver, commit = sys.argv[1:5]
packages = {}
top_ver = override_ver

for deb_path in sorted(glob.glob(os.path.join(out_dir, "*.deb"))):
    fname = os.path.basename(deb_path)
    parts = fname[:-4].split("_", 2)
    if len(parts) != 3:
        continue
    pkg_name, pkg_ver, _arch = parts
    h = hashlib.sha256()
    with open(deb_path, "rb") as fh:
        for chunk in iter(lambda: fh.read(65536), b""):
            h.update(chunk)
    size = os.path.getsize(deb_path)
    packages[pkg_name] = {
        "version": pkg_ver,
        "filename": fname,
        "sha256": h.hexdigest(),
        "size": size,
    }
    if not top_ver:
        top_ver = pkg_ver

manifest = {
    "channel": channel,
    "version": top_ver,
    "commit": commit,
    "published_at": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
    "packages": packages,
}
with open(os.path.join(out_dir, "manifest.json"), "w", encoding="utf-8") as fh:
    json.dump(manifest, fh, indent=2)
    fh.write("\n")
PY

echo "All Vixen OS v2 packages, SHA256SUMS, and manifest.json built in $OUT_DIR"
