#!/usr/bin/env bash
# Build, bundle, ad-hoc sign, and smoke-test WhatSD.app.
#
# Day-to-day verification: proves the app builds as a real .app bundle, stays
# alive as a menu-bar app (doesn't exit on launch), and the CLI runs. Modeled on
# WhatBattery's smoke-test.sh, minus the widget (WhatSD has none).
#
# Usage:
#   scripts/smoke-test.sh              build, sign, smoke-test and zip. Never
#                                      uploads anything to Apple.
#   scripts/smoke-test.sh --notarise   also notarise, staple and Gatekeeper-
#                                      verify (the shippable build; release.sh
#                                      passes this). Needs DEVELOPER_ID and
#                                      NOTARY_PROFILE.
#
# Signing (configure via .env):
#   - No DEVELOPER_ID set:  ad-hoc signed (works locally, Gatekeeper warns
#                           elsewhere).
#   - DEVELOPER_ID set:     Developer ID signed + hardened runtime.
# NOTARY_PROFILE in .env is not enough on its own: notarisation only runs with
# --notarise. Create the profile once with:
#       xcrun notarytool store-credentials "WhatSD-notary" \
#           --apple-id ... --team-id ... --password ...
set -euo pipefail

NOTARISE=0
for arg in "$@"; do
    case "${arg}" in
        --notarise) NOTARISE=1 ;;
        -h|--help) echo "usage: $0 [--notarise]"; exit 0 ;;
        *) echo "usage: $0 [--notarise]" >&2; exit 1 ;;
    esac
done

cd "$(dirname "$0")/.."

# Load .env if present (DEVELOPER_ID, and NOTARY_PROFILE for --notarise).
if [[ -f ".env" ]]; then
    # shellcheck disable=SC1091
    set -a; source .env; set +a
fi

APP_NAME="WhatSD"
BUNDLE_ID="uk.whatsd.whatsd"
VERSION="0.1.0"
BUILD_NUMBER="2"
MIN_OS="14.0"
GUI_PRODUCT="WhatSDApp"     # SPM product name for the menu-bar app
CLI_PRODUCT="whatsd"        # SPM product + binary name for the CLI
CLI_BIN_NAME="whatsd"

DEVELOPER_ID="${DEVELOPER_ID:-}"
NOTARY_PROFILE="${NOTARY_PROFILE:-}"

# Misconfiguration guard: notarisation needs a Developer ID signature and a
# notary profile, and --notarise must never fall through to a non-notarised
# artefact just because a variable went missing.
if [[ "${NOTARISE}" == "1" && ( -z "${DEVELOPER_ID}" || -z "${NOTARY_PROFILE}" ) ]]; then
    echo "ERROR: --notarise needs both DEVELOPER_ID and NOTARY_PROFILE; check .env." >&2
    exit 1
fi

DIST_DIR="dist"
APP_DIR="${DIST_DIR}/${APP_NAME}.app"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
HELPERS_DIR="${CONTENTS_DIR}/Helpers"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

echo "==> Running tests"
swift test

echo "==> Cleaning previous build"
rm -rf "${DIST_DIR}"
mkdir -p "${MACOS_DIR}" "${HELPERS_DIR}" "${RESOURCES_DIR}"

echo "==> Building universal release binaries (arm64 + x86_64)"
swift build -c release --product "${GUI_PRODUCT}" --arch arm64 --arch x86_64
swift build -c release --product "${CLI_PRODUCT}" --arch arm64 --arch x86_64

BIN_PATH=$(swift build -c release --product "${GUI_PRODUCT}" --arch arm64 --arch x86_64 --show-bin-path)

# The GUI binary ships as Contents/MacOS/WhatSD (the display name). The CLI ships
# as Contents/Helpers/whatsd, NOT MacOS/, because macOS filesystems are
# case-insensitive: putting "whatsd" next to "WhatSD" would collide. WhatCable
# shipped v0.5.0 broken for exactly this reason.
cp "${BIN_PATH}/${GUI_PRODUCT}" "${MACOS_DIR}/${APP_NAME}"
cp "${BIN_PATH}/${CLI_PRODUCT}" "${HELPERS_DIR}/${CLI_BIN_NAME}"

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
assert_universal "app" "${MACOS_DIR}/${APP_NAME}"
assert_universal "cli" "${HELPERS_DIR}/${CLI_BIN_NAME}"

echo "==> Copying app icon"
if [[ -f "scripts/AppIcon.icns" ]]; then
    # Sanity-check the checked-in binary: a truncated or corrupt .icns would
    # otherwise sail through codesign/notarisation and ship a broken icon.
    if ! sips -g pixelWidth "scripts/AppIcon.icns" >/dev/null 2>&1; then
        echo "    ERROR: scripts/AppIcon.icns is not a readable icon file." >&2
        echo "    Regenerate it with scripts/make-icon.sh." >&2
        exit 1
    fi
    cp "scripts/AppIcon.icns" "${RESOURCES_DIR}/AppIcon.icns"
    ICON_KEY='    <key>CFBundleIconFile</key>
    <string>AppIcon</string>'
else
    echo "    no scripts/AppIcon.icns - bundling without an icon (run scripts/make-icon.sh)"
    ICON_KEY=''
fi

# macOS 26 reads the compiled Icon Composer document via CFBundleIconName, and
# that is what gives the icon its light and dark appearances. Without it the
# system falls back to the .icns, which looks identical in both.
ACTOOL="$(xcrun --find actool 2>/dev/null || true)"
if [[ -z "${ACTOOL}" ]]; then
    echo "ERROR: actool not found. Install Xcode (not just the command line tools)." >&2
    exit 1
fi
# Compile into a scratch directory rather than straight into Resources: actool
# emits its own cut-down WhatSD.icns alongside Assets.car, and a failure
# part-way through would otherwise leave a half-populated bundle behind.
ICON_STAGE="$(mktemp -d)"
if ! "${ACTOOL}" "scripts/WhatSD.icon" \
    --compile "${ICON_STAGE}" \
    --output-format human-readable-text --notices --warnings --errors \
    --output-partial-info-plist "${ICON_STAGE}/icon-partial.plist" \
    --app-icon WhatSD --include-all-app-icons \
    --enable-on-demand-resources NO \
    --development-region en --target-device mac \
    --minimum-deployment-target 26.0 --platform macosx > "${ICON_STAGE}/actool.log" 2>&1; then
    echo "ERROR: actool failed to compile scripts/WhatSD.icon:" >&2
    cat "${ICON_STAGE}/actool.log" >&2
    rm -rf "${ICON_STAGE}"
    exit 1
fi
if [[ ! -f "${ICON_STAGE}/Assets.car" ]]; then
    echo "ERROR: actool produced no Assets.car; the .icon did not compile." >&2
    cat "${ICON_STAGE}/actool.log" >&2
    rm -rf "${ICON_STAGE}"
    exit 1
fi
# actool exits 0 and still writes an Assets.car when --app-icon names an icon
# the document does not contain, which would ship a bundle with no usable icon.
# The partial plist is the tell: it only carries CFBundleIconName on a real hit.
if ! grep -q CFBundleIconName "${ICON_STAGE}/icon-partial.plist"; then
    echo "ERROR: actool compiled scripts/WhatSD.icon but registered no icon named WhatSD." >&2
    cat "${ICON_STAGE}/actool.log" >&2
    rm -rf "${ICON_STAGE}"
    exit 1
fi
# Only Assets.car goes into the bundle. The cut-down .icns actool also emits is
# left behind so it cannot shadow the full-size one copied above.
cp "${ICON_STAGE}/Assets.car" "${RESOURCES_DIR}/Assets.car"
rm -rf "${ICON_STAGE}"
ICON_KEY="${ICON_KEY}
    <key>CFBundleIconName</key>
    <string>WhatSD</string>"

echo "==> Writing Info.plist"
# LSUIElement=true: menu-bar accessory, no Dock icon. Matches the family.
cat > "${CONTENTS_DIR}/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
${ICON_KEY}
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

printf "APPL????" > "${CONTENTS_DIR}/PkgInfo"

# Strip macOS metadata sidecars before signing so they don't get sealed into
# (or invalidate) the signature. See WhatCable's smoke-test.sh for the full war story.
echo "==> Stripping macOS metadata sidecars (._* and .DS_Store)"
find "${APP_DIR}" -name "._*" -delete 2>/dev/null || true
find "${APP_DIR}" -name ".DS_Store" -delete 2>/dev/null || true

if [[ -n "${DEVELOPER_ID}" ]]; then
    echo "==> Signing with Developer ID + hardened runtime"
    codesign --force --options runtime --timestamp --sign "${DEVELOPER_ID}" "${HELPERS_DIR}/${CLI_BIN_NAME}"
    codesign --force --options runtime --timestamp --sign "${DEVELOPER_ID}" "${APP_DIR}"
else
    echo "==> Ad-hoc signing (no DEVELOPER_ID set)"
    codesign --force --sign - "${HELPERS_DIR}/${CLI_BIN_NAME}"
    codesign --force --sign - "${APP_DIR}"
fi

echo "==> Verifying signature"
codesign --verify --deep --strict --verbose=2 "${APP_DIR}" 2>&1 | sed 's/^/    /'

echo "==> Smoke-testing GUI binary (must stay alive, not exit immediately)"
"${MACOS_DIR}/${APP_NAME}" >/dev/null 2>&1 &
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
    echo "    ERROR: ${MACOS_DIR}/${APP_NAME} exited within 2s. The menu-bar binary" >&2
    echo "    should stay running. Check for a case-insensitive FS collision or a" >&2
    echo "    crash on launch." >&2
    exit 1
fi

echo "==> Smoke-testing CLI binary (must exit 0)"
if ! "${HELPERS_DIR}/${CLI_BIN_NAME}" >/dev/null 2>&1; then
    echo "    ERROR: CLI exited non-zero on a plain run." >&2
    exit 1
fi
echo "    CLI runs cleanly"

echo "==> Creating zip"
( cd "${DIST_DIR}" && ditto --norsrc -c -k --keepParent "${APP_NAME}.app" "${APP_NAME}.zip" )

if [[ "${NOTARISE}" == "1" ]]; then
    echo "==> Submitting to Apple notarisation (this can take a few minutes)"
    # --wait's exit code alone is not a reliable Accepted/Invalid signal, so
    # capture the JSON result and assert status == Accepted explicitly.
    SUBMIT_JSON=$(xcrun notarytool submit "${DIST_DIR}/${APP_NAME}.zip" \
        --keychain-profile "${NOTARY_PROFILE}" \
        --output-format json \
        --wait)
    SUBMIT_STATUS=$(printf '%s' "${SUBMIT_JSON}" | /usr/bin/python3 -c \
        'import json,sys; d=json.load(sys.stdin); print(d.get("status",""))')
    SUBMIT_ID=$(printf '%s' "${SUBMIT_JSON}" | /usr/bin/python3 -c \
        'import json,sys; d=json.load(sys.stdin); print(d.get("id",""))')
    echo "    submission ${SUBMIT_ID}: ${SUBMIT_STATUS}"
    if [[ "${SUBMIT_STATUS}" != "Accepted" ]]; then
        echo "ERROR: notarisation status is '${SUBMIT_STATUS}', not 'Accepted'." >&2
        if [[ -n "${SUBMIT_ID}" ]]; then
            echo "---- notarytool log ----" >&2
            xcrun notarytool log "${SUBMIT_ID}" --keychain-profile "${NOTARY_PROFILE}" >&2 || true
        fi
        exit 1
    fi

    echo "==> Stapling notarisation ticket"
    xcrun stapler staple "${APP_DIR}"

    # macOS may drop AppleDouble / .DS_Store sidecars while the bundle sits on
    # disk during notarisation; any file added between sign and zip would fail
    # a later `codesign --verify --deep --strict`.
    echo "==> Stripping macOS metadata sidecars (post-staple)"
    find "${APP_DIR}" -name "._*" -delete 2>/dev/null || true
    find "${APP_DIR}" -name ".DS_Store" -delete 2>/dev/null || true

    echo "==> Re-creating zip with stapled ticket"
    rm -f "${DIST_DIR}/${APP_NAME}.zip"
    ( cd "${DIST_DIR}" && ditto --norsrc -c -k --keepParent "${APP_NAME}.app" "${APP_NAME}.zip" )

    # Extract the final zip and verify THAT copy: signature, stapled ticket,
    # and Gatekeeper assessment. This is exactly what a downstream install
    # sees; verifying only the in-place bundle could pass while the shipped
    # zip is unsigned, unstapled, or carrying post-sign cruft.
    echo "==> Verifying signed + stapled bundle in final zip (unzip, to match an install)"
    _VERIFY_DIR=$(mktemp -d)
    trap 'rm -rf "${_VERIFY_DIR}"' EXIT
    unzip -q "${DIST_DIR}/${APP_NAME}.zip" -d "${_VERIFY_DIR}"
    if codesign --verify --deep --strict --verbose=2 "${_VERIFY_DIR}/${APP_NAME}.app" 2>&1 | sed 's/^/    /'; then
        echo "    Signed bundle in zip verifies clean."
    else
        echo "ERROR: codesign --verify --deep --strict failed on the final zip." >&2
        exit 1
    fi
    echo "    Validating stapled ticket in zip copy"
    xcrun stapler validate "${_VERIFY_DIR}/${APP_NAME}.app" 2>&1 | sed 's/^/    /'
    echo "    Gatekeeper assessment of zip copy"
    spctl --assess --type execute --verbose "${_VERIFY_DIR}/${APP_NAME}.app" 2>&1 | sed 's/^/    /'
    rm -rf "${_VERIFY_DIR}"
    trap - EXIT
else
    echo "==> Notarisation skipped (development build). Run with --notarise to notarise for shipping."
fi

echo
echo "Done."
echo "  App:     ${APP_DIR}"
echo "  CLI:     ${HELPERS_DIR}/${CLI_BIN_NAME} (inside the bundle)"
if [[ "${NOTARISE}" == "1" ]]; then
    echo "  App zip: ${DIST_DIR}/${APP_NAME}.zip (notarised and stapled)"
else
    echo "  App zip: ${DIST_DIR}/${APP_NAME}.zip (not notarised; development only, not for distribution)"
fi
