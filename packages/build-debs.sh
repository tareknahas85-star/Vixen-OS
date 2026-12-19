#!/usr/bin/env bash
# Build all Vixen OS v2 Debian (.deb) packages into out/debs/.
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PKG_DIR="$ROOT_DIR/packages"
OUT_DIR="$ROOT_DIR/out/debs"
PACKAGES=(vixen-core vixen-theme vixen-apps vixen-ai)

command -v dpkg-deb >/dev/null 2>&1 || {
  echo "FATAL: dpkg-deb is required (run on Debian/Ubuntu or inside CI/WSL)." >&2
  exit 1
}

mkdir -p "$OUT_DIR"

for pkg in "${PACKAGES[@]}"; do
  src="$PKG_DIR/$pkg"
  ctrl="$src/DEBIAN/control"
  if [[ ! -f "$ctrl" ]]; then
    echo "FATAL: missing control file: $ctrl" >&2
    exit 1
  fi

  name="$(awk -F': ' '/^Package:/{print $2}' "$ctrl")"
  ver="$(awk -F': ' '/^Version:/{print $2}' "$ctrl")"
  arch="$(awk -F': ' '/^Architecture:/{print $2}' "$ctrl")"
  if [[ -z "$name" || -z "$ver" || -z "$arch" ]]; then
    echo "FATAL: incomplete metadata in $ctrl" >&2
    exit 1
  fi

  # Ensure maintainer scripts are executable if present.
  for s in preinst postinst prerm postrm; do
    [[ -f "$src/DEBIAN/$s" ]] && chmod 0755 "$src/DEBIAN/$s"
  done

  dest="$OUT_DIR/${name}_${ver}_${arch}.deb"
  echo "Building $dest ..."
  dpkg-deb --build --root-owner-group "$src" "$dest" >/dev/null
  dpkg-deb --info "$dest" | grep -E "Package:|Version:|Architecture:|Depends:" | sed 's/^/  /'
done

echo "All Vixen OS v2 packages built in $OUT_DIR"
