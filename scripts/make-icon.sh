#!/usr/bin/env bash
# Generates scripts/AppIcon.icns from the sdcard SF Symbol. Run this any time
# the icon design changes; the resulting .icns is checked in so smoke-test.sh
# can copy it without needing to render at build time.
set -euo pipefail

cd "$(dirname "$0")/.."

# Intermediate iconset in a private temp dir, NOT under dist/: smoke-test.sh
# treats dist/ as its build root and rm -rf's it, so sharing it invites
# cross-talk if both scripts run in the same tree.
WORK_DIR=$(mktemp -d)
trap 'rm -rf "${WORK_DIR}"' EXIT
ICONSET="${WORK_DIR}/AppIcon.iconset"
OUT="scripts/AppIcon.icns"

mkdir -p "${ICONSET}"

# size_on_disk : filename
declare -a SIZES=(
    "16:icon_16x16.png"
    "32:icon_16x16@2x.png"
    "32:icon_32x32.png"
    "64:icon_32x32@2x.png"
    "128:icon_128x128.png"
    "256:icon_128x128@2x.png"
    "256:icon_256x256.png"
    "512:icon_256x256@2x.png"
    "512:icon_512x512.png"
    "1024:icon_512x512@2x.png"
)

for entry in "${SIZES[@]}"; do
    size="${entry%%:*}"
    name="${entry##*:}"
    swift scripts/generate-icon.swift "${size}" "${ICONSET}/${name}"
done

iconutil -c icns "${ICONSET}" -o "${OUT}"

# Glyph layer for the Icon Composer document. macOS 26 composites this over
# the plate itself, so it is the glyph alone on transparent, not the full icon.
swift scripts/generate-glyph.swift "scripts/WhatSD.icon/Assets/glyph.png"

echo "Wrote ${OUT}"
