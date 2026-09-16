#!/usr/bin/env bash
# Build, bundle, ad-hoc sign, and smoke-test WhatSD.app.
#
# Day-to-day verification: proves the app builds as a real .app bundle, stays
# alive as a menu-bar app (doesn't exit on launch), and the CLI runs. Modeled on
# WhatCable's smoke-test.sh but trimmed to what WhatSD has today: no widget, no
# notarisation, no SPM resource bundles.
#
# Modes:
#   - No DEVELOPER_ID set: ad-hoc signed (works locally, Gatekeeper warns elsewhere).
#   - DEVELOPER_ID set:    Developer ID signed + hardened runtime.
set -euo pipefail

cd "$(dirname "$0")/.."

# Load .env if present (for DEVELOPER_ID, later notarisation, etc.)
if [[ -f ".env" ]]; then
    # shellcheck disable=SC1091
    set -a; source .env; set +a
fi

# If DEVELOPER_DIR is not set and xcode-select points to CommandLineTools (which may lack full SPM runtime dylibs),
# fall back to an installed Xcode developer directory if available.
if [[ -z "${DEVELOPER_DIR:-}" ]]; then
    CURRENT_DEV_DIR="$(xcode-select -p 2>/dev/null || true)"
    if [[ "$CURRENT_DEV_DIR" == "/Library/Developer/CommandLineTools"* || ! -d "$CURRENT_DEV_DIR" ]]; then
        for candidate in /Applications/Xcode.app/Contents/Developer /Applications/Xcode-beta.app/Contents/Developer /Applications/Xcode*.app/Contents/Developer; do
            if [[ -d "$candidate" ]]; then
                export DEVELOPER_DIR="$candidate"
                echo "==> Using Xcode developer directory: ${DEVELOPER_DIR}"
                break
            fi
        done
    fi
fi

APP_NAME="WhatSD"
BUNDLE_ID="uk.whatsd.whatsd"
VERSION="0.1.0"
BUILD_NUMBER="1"
MIN_OS="14.0"
GUI_PRODUCT="WhatSDApp"     # SPM product name for the menu-bar app
CLI_PRODUCT="whatsd"        # SPM product + binary name for the CLI
CLI_BIN_NAME="whatsd"

DEVELOPER_ID="${DEVELOPER_ID:-}"

DIST_DIR="dist"
APP_DIR="${DIST_DIR}/${APP_NAME}.app"

BUILD_STAGE="$(mktemp -d -t whatsd-build.XXXXXX)"
trap 'rm -rf "${BUILD_STAGE}"' EXIT

STAGE_APP_DIR="${BUILD_STAGE}/${APP_NAME}.app"
STAGE_CONTENTS_DIR="${STAGE_APP_DIR}/Contents"
STAGE_MACOS_DIR="${STAGE_CONTENTS_DIR}/MacOS"
STAGE_HELPERS_DIR="${STAGE_CONTENTS_DIR}/Helpers"
STAGE_RESOURCES_DIR="${STAGE_CONTENTS_DIR}/Resources"

echo "==> Running tests"
swift test

echo "==> Preparing build staging"
mkdir -p "${STAGE_MACOS_DIR}" "${STAGE_HELPERS_DIR}" "${STAGE_RESOURCES_DIR}"

echo "==> Building universal release binaries (arm64 + x86_64)"
swift build -c release --product "${GUI_PRODUCT}" --arch arm64 --arch x86_64
swift build -c release --product "${CLI_PRODUCT}" --arch arm64 --arch x86_64

BIN_PATH=$(swift build -c release --product "${GUI_PRODUCT}" --arch arm64 --arch x86_64 --show-bin-path)

# The GUI binary ships as Contents/MacOS/WhatSD (the display name). The CLI ships
# as Contents/Helpers/whatsd, NOT MacOS/, because macOS filesystems are
# case-insensitive: putting "whatsd" next to "WhatSD" would collide. WhatCable
# shipped v0.5.0 broken for exactly this reason.
cp "${BIN_PATH}/${GUI_PRODUCT}" "${STAGE_MACOS_DIR}/${APP_NAME}"
cp "${BIN_PATH}/${CLI_PRODUCT}" "${STAGE_HELPERS_DIR}/${CLI_BIN_NAME}"

echo "==> Verifying universal binaries"
assert_universal() {
    local label="$1" path="$2"
    local archs
    archs=$(lipo -archs "$path")
    echo "    ${label}: ${archs}"
    for want in arm64 x86_64; do
        if [[ " ${archs} " != *" ${want} "* ]]; then
            echo "    ERROR: ${label} is missing the ${want} slice (got: ${archs})." >&2
            exit 1
        fi
    done
}
assert_universal "app" "${STAGE_MACOS_DIR}/${APP_NAME}"
assert_universal "cli" "${STAGE_HELPERS_DIR}/${CLI_BIN_NAME}"

echo "==> Writing Info.plist"
# LSUIElement=true: menu-bar accessory, no Dock icon. Matches the family.
cat > "${STAGE_CONTENTS_DIR}/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUILD_NUMBER}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>CFBundleIconName</key>
    <string>AppIcon</string>
    <key>LSApplicationCategoryType</key>
    <string>public.app-category.utilities</string>
    <key>LSMinimumSystemVersion</key>
    <string>${MIN_OS}</string>
    <key>LSUIElement</key>
    <true/>
    <key>NSHumanReadableCopyright</key>
    <string>© $(date +%Y) Darryl Morley</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
PLIST

if [[ -f "icon.icns" ]]; then
    echo "==> Installing AppIcon.icns"
    cp -X "icon.icns" "${STAGE_RESOURCES_DIR}/AppIcon.icns"
fi

printf "APPL????" > "${STAGE_CONTENTS_DIR}/PkgInfo"

# Strip macOS metadata sidecars before signing so they don't get sealed into
# (or invalidate) the signature. See WhatCable's smoke-test.sh for the full war story.
echo "==> Stripping macOS metadata sidecars (._* and .DS_Store)"
dot_clean -m "${STAGE_APP_DIR}" 2>/dev/null || true
xattr -cr "${STAGE_APP_DIR}" 2>/dev/null || true
find "${STAGE_APP_DIR}" -name "._*" -delete 2>/dev/null || true
find "${STAGE_APP_DIR}" -name ".DS_Store" -delete 2>/dev/null || true

if [[ -n "${DEVELOPER_ID}" ]]; then
    echo "==> Signing with Developer ID + hardened runtime"
    codesign --force --options runtime --timestamp --sign "${DEVELOPER_ID}" "${STAGE_HELPERS_DIR}/${CLI_BIN_NAME}"
    codesign --force --options runtime --timestamp --sign "${DEVELOPER_ID}" "${STAGE_APP_DIR}"
else
    echo "==> Ad-hoc signing (no DEVELOPER_ID set)"
    codesign --force --sign - "${STAGE_HELPERS_DIR}/${CLI_BIN_NAME}"
    codesign --force --sign - "${STAGE_APP_DIR}"
fi

echo "==> Verifying signature"
codesign --verify --deep --strict --verbose=2 "${STAGE_APP_DIR}" 2>&1 | sed 's/^/    /'

echo "==> Smoke-testing GUI binary (must stay alive, not exit immediately)"
"${STAGE_MACOS_DIR}/${APP_NAME}" >/dev/null 2>&1 &
SMOKE_PID=$!
sleep 2
if kill -0 "${SMOKE_PID}" 2>/dev/null; then
    echo "    GUI binary alive after 2s — looks like a running menu-bar app"
    kill "${SMOKE_PID}" 2>/dev/null || true
    # Bounded wait so a wedged process can't hang the script: poll for exit,
    # then SIGKILL if it's still up.
    for _ in 1 2 3 4 5 6 7 8 9 10; do
        kill -0 "${SMOKE_PID}" 2>/dev/null || break
        sleep 0.2
    done
    if kill -0 "${SMOKE_PID}" 2>/dev/null; then
        kill -9 "${SMOKE_PID}" 2>/dev/null || true
    fi
    wait "${SMOKE_PID}" 2>/dev/null || true
else
    echo "    ERROR: ${STAGE_MACOS_DIR}/${APP_NAME} exited within 2s. The menu-bar binary" >&2
    echo "    should stay running. Check for a case-insensitive FS collision or a" >&2
    echo "    crash on launch." >&2
    exit 1
fi

echo "==> Smoke-testing CLI binary (must exit 0)"
if ! "${STAGE_HELPERS_DIR}/${CLI_BIN_NAME}" >/dev/null 2>&1; then
    echo "    ERROR: CLI exited non-zero on a plain run." >&2
    exit 1
fi
echo "    CLI runs cleanly"

echo "==> Creating DMG"
DMG_STAGE="${BUILD_STAGE}/dmg-stage"
mkdir -p "${DMG_STAGE}"
cp -RX "${STAGE_APP_DIR}" "${DMG_STAGE}/"
ln -s /Applications "${DMG_STAGE}/Applications"

if [[ -f "icon.icns" ]]; then
    cp -X "icon.icns" "${DMG_STAGE}/.VolumeIcon.icns"
    if command -v SetFile >/dev/null 2>&1; then
        SetFile -a C "${DMG_STAGE}" 2>/dev/null || true
    fi
fi

dot_clean -m "${DMG_STAGE}" 2>/dev/null || true
xattr -cr "${DMG_STAGE}" 2>/dev/null || true

hdiutil create -volname "${APP_NAME}" -srcfolder "${DMG_STAGE}" -ov -format UDZO "${BUILD_STAGE}/${APP_NAME}.dmg"

if [[ -n "${DEVELOPER_ID}" ]]; then
    echo "==> Signing DMG"
    codesign --force --sign "${DEVELOPER_ID}" "${BUILD_STAGE}/${APP_NAME}.dmg"
fi

echo "==> Creating zip"
( cd "${BUILD_STAGE}" && ditto --norsrc -c -k --keepParent "${APP_NAME}.app" "${APP_NAME}.zip" )

echo "==> Publishing to ${DIST_DIR}"
rm -rf "${DIST_DIR}"
mkdir -p "${DIST_DIR}"
cp -RX "${STAGE_APP_DIR}" "${APP_DIR}"
cp "${BUILD_STAGE}/${APP_NAME}.dmg" "${DIST_DIR}/${APP_NAME}.dmg"
cp "${BUILD_STAGE}/${APP_NAME}.zip" "${DIST_DIR}/${APP_NAME}.zip"

echo
echo "Done."
echo "  App:     ${APP_DIR}"
echo "  CLI:     ${APP_DIR}/Contents/Helpers/${CLI_BIN_NAME} (inside the bundle)"
echo "  DMG:     ${DIST_DIR}/${APP_NAME}.dmg"
echo "  App zip: ${DIST_DIR}/${APP_NAME}.zip"
