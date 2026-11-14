#!/bin/bash
# Vixen OS - release build: base system, desktop, finish stage, in order, with no debug access.
# Run as root inside the builder VM:  VIXEN_IMG_BYTES=6442450944 bash release.sh
set -uo pipefail
cd "$(dirname "$(readlink -f "$0")")"
: "${VIXEN_IMG_BYTES:?set VIXEN_IMG_BYTES}"
unset VIXEN_DEBUG_PUBKEY VIXEN_FORCE_SETUP
for s in 10-base.sh 20-desktop.sh 30-finish.sh; do
  echo "=== $s $(date +%T)"
  bash "./$s" || { echo "RELEASE_FAILED at $s"; exit 1; }
done
echo "RELEASE_DONE $(date +%T)"
