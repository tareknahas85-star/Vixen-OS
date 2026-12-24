#!/usr/bin/env bash
# Vixen OS v2.0 — Release Image Compressor & Checksum Generator.
set -euo pipefail

IN_IMG=""
OUT_DIR=""
ALLOW_DEBUG=0

usage() {
  cat <<'EOF'
Usage: release-img.sh --image <path.img> [--out-dir <dir>] [--allow-debug]
EOF
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --image) IN_IMG="$2"; shift 2 ;;
    --out-dir) OUT_DIR="$2"; shift 2 ;;
    --allow-debug) ALLOW_DEBUG=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) echo "FATAL: unknown option $1" >&2; usage; exit 2 ;;
  esac
done

[ -f "$IN_IMG" ] || { echo "FATAL: image not found: $IN_IMG" >&2; exit 1; }
[ -s "$IN_IMG" ] || { echo "FATAL: image is empty: $IN_IMG" >&2; exit 1; }

if [ "$ALLOW_DEBUG" -eq 0 ] && [[ "$(basename "$IN_IMG")" == *test* || "$(basename "$IN_IMG")" == *debug* ]]; then
  echo "FATAL: refusing to package test/debug image without --allow-debug: $IN_IMG" >&2
  exit 1
fi

[ -n "$OUT_DIR" ] || OUT_DIR="$(dirname "$IN_IMG")"
mkdir -p "$OUT_DIR"

BASE="$(basename "$IN_IMG")"
OUT_XZ="$OUT_DIR/${BASE}.xz"

echo "Compressing $IN_IMG -> $OUT_XZ"
xz -T0 -9 -c "$IN_IMG" > "$OUT_XZ"
[ -s "$OUT_XZ" ] || { echo "FATAL: compressed output is empty" >&2; exit 1; }
SIZE_BYTES="$(stat -c%s "$OUT_XZ")"
echo "Compressed size: ${SIZE_BYTES} bytes (GitHub release limit: 2147483648 bytes)"

(cd "$OUT_DIR" && sha256sum "${BASE}.xz" > SHA256SUMS)
cat "$OUT_DIR/SHA256SUMS"
ls -lh "$OUT_XZ"
