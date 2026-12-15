#!/usr/bin/env bash
# Release WhatSD end to end. Ported from What Permission's scripts/release.sh
# (itself from WhatBattery). The self-updater (Sources/WhatSDApp/UpdateChecker.swift)
# reads the release this creates: tag v<version>, asset WhatSD.zip, on the public repo.
#
# Usage:
#   scripts/release.sh <version> [build-number]
#   scripts/release.sh --dry-run <version> [build-number]
#
# Steps:
#   1. Sanity checks: on main, clean tree, tag absent, gh signed in, release notes
#      written, public repo exists, is public and mirrored, public tree builds and
#      holds no Pro code or internal IDs.
#   2. Patch VERSION / BUILD_NUMBER in scripts/smoke-test.sh; commit.
#   3. smoke-test.sh --notarise: test, build, sign, notarise, staple, verify, zip.
#   4. Tag v<version>, push main + tag to the private origin.
#   5. Wait for the mirror Action to carry the tag to the public repo.
#   6. gh release create on the PUBLIC repo with the zip and notes.
#
# Like WhatBattery, the mirror Action owns creating the public tag; this script must not.
# Not ported yet (nothing to point at): Homebrew cask bump, website version patch.
#
# Not ported: closing issues from commit keywords. Private and public issue numbers
# differ, so it would close unrelated public issues.
#
# --dry-run runs the sanity checks and prints each step, skipping commits, the build,
# the push and the release.
set -euo pipefail
cd "$(dirname "$0")/.."

# Must match AppIdentity.repo and AppIdentity.zipAssetName (Sources/WhatSDCore).
PUBLIC_REPO="darrylmorley/whatsd"
ZIP="dist/WhatSD.zip"

DRY_RUN=0
if [[ "${1:-}" == "--dry-run" ]]; then DRY_RUN=1; shift; fi
VERSION="${1:-}"
BUILD_NUMBER="${2:-}"
if [[ -z "${VERSION}" ]]; then
    echo "usage: $0 [--dry-run] <version> [build-number]" >&2; exit 1
fi
if [[ -z "${BUILD_NUMBER}" ]]; then
    CURRENT_BUILD=$(grep -E '^BUILD_NUMBER=' scripts/smoke-test.sh | head -1 | sed -E 's/.*"([0-9]+)".*/\1/')
    BUILD_NUMBER=$((CURRENT_BUILD + 1))
fi
if [[ ! "${VERSION}" =~ ^[0-9]+\.[0-9]+\.[0-9]+$ ]]; then
    echo "ERROR: version '${VERSION}' is not a dotted triple (e.g. 0.1.0)." >&2; exit 1
fi

echo "==> Releasing WhatSD v${VERSION} (build ${BUILD_NUMBER})"
[[ "${DRY_RUN}" == "1" ]] && echo "    DRY RUN: no commits, tags, builds, pushes or releases"

# ---- 1. Sanity checks ----------------------------------------------------
echo "==> Sanity checks"
FAILED=0
fail() { echo "    FAIL: $*" >&2; FAILED=1; }

BRANCH=$(git rev-parse --abbrev-ref HEAD)
[[ "${BRANCH}" == "main" ]] || fail "on branch '${BRANCH}', expected 'main'."
if ! git diff --quiet || ! git diff --cached --quiet; then fail "uncommitted changes."; fi
if git rev-parse "v${VERSION}" >/dev/null 2>&1; then fail "tag v${VERSION} already exists locally."; fi
if git remote get-url origin >/dev/null 2>&1; then
    # Exact ref, so v0.1.10 never blocks a 0.1.1 release. An unreachable origin
    # must fail, not read as "tag absent".
    if REMOTE_TAG=$(git ls-remote --tags origin "refs/tags/v${VERSION}"); then
        [[ -z "${REMOTE_TAG}" ]] || fail "tag v${VERSION} already on origin."
    else
        fail "couldn't reach origin to check for tag v${VERSION}."
    fi
else
    fail "no 'origin' remote (the private GitHub repo isn't set up yet)."
fi
command -v gh >/dev/null 2>&1 || fail "gh CLI not found."
gh auth status >/dev/null 2>&1 || fail "gh not signed in. Run: gh auth login"
NOTES_FILE="release-notes/v${VERSION}.md"
[[ -f "${NOTES_FILE}" ]] || fail "${NOTES_FILE} not found. Write the release notes first."
# smoke-test.sh zips "${APP_NAME}.app" as "${APP_NAME}.zip".
grep -q "^APP_NAME=\"$(basename "${ZIP}" .zip)\"" scripts/smoke-test.sh || fail "zip name differs between release.sh and smoke-test.sh."

# The updater reads releases/latest anonymously, so the public repo must exist,
# be public, and have been mirrored. Checked here, before anything is committed
# or pushed, so a missing repo can't leave a pushed tag with no release.
if command -v gh >/dev/null 2>&1; then
    IS_PRIVATE=$(gh repo view "${PUBLIC_REPO}" --json isPrivate --jq .isPrivate 2>/dev/null || echo "missing")
    if [[ "${IS_PRIVATE}" == "missing" ]]; then
        fail "${PUBLIC_REPO} not found. Create it and set up the mirror first."
    elif [[ "${IS_PRIVATE}" != "false" ]]; then
        fail "${PUBLIC_REPO} is private; the updater can't read its releases."
    elif ! gh api "repos/${PUBLIC_REPO}/commits/main" --jq .sha >/dev/null 2>&1; then
        fail "${PUBLIC_REPO} has no main branch yet; the mirror Action hasn't run."
    fi
fi

echo "    checking the public tree (build, no Pro code, no internal IDs)"
PUBLIC_LOG=$(mktemp)
if ! FAST=1 PUBLIC_BUILD=1 scripts/ci.sh > "${PUBLIC_LOG}" 2>&1; then
    fail "scripts/ci.sh (with the public build) failed; see ${PUBLIC_LOG}"
fi
if [[ "${FAILED}" == "1" ]]; then
    if [[ "${DRY_RUN}" == "1" ]]; then
        echo "    (dry run: these would stop a real release)"
    else
        exit 1
    fi
else
    echo "    all checks passed"
fi

# ---- 2. Patch + commit version -------------------------------------------
echo "==> Setting VERSION=${VERSION} BUILD_NUMBER=${BUILD_NUMBER} in scripts/smoke-test.sh"
if [[ "${DRY_RUN}" == "0" ]]; then
    sed -i '' -E "s/^VERSION=\".*\"/VERSION=\"${VERSION}\"/; s/^BUILD_NUMBER=\".*\"/BUILD_NUMBER=\"${BUILD_NUMBER}\"/" scripts/smoke-test.sh
    grep -q "^VERSION=\"${VERSION}\"" scripts/smoke-test.sh || { echo "ERROR: version patch failed." >&2; exit 1; }
    if ! git diff --quiet scripts/smoke-test.sh; then
        git add scripts/smoke-test.sh
        git commit -m "Bump version to ${VERSION} (build ${BUILD_NUMBER})"
    fi
fi

# ---- 3. Build ------------------------------------------------------------
if [[ "${DRY_RUN}" == "0" ]]; then
    set -a; [[ -f .env ]] && source .env; set +a
    if [[ -z "${DEVELOPER_ID:-}" || -z "${NOTARY_PROFILE:-}" ]]; then
        echo "ERROR: DEVELOPER_ID and NOTARY_PROFILE must be set (in .env) for a release." >&2; exit 1
    fi
    ./scripts/smoke-test.sh --notarise
else
    echo "==> Would run scripts/smoke-test.sh --notarise (signed + notarised)"
fi

# ---- 4. Tag + push private -----------------------------------------------
if [[ "${DRY_RUN}" == "0" ]]; then
    echo "==> Tagging v${VERSION}, pushing main + tag to origin"
    git tag -a "v${VERSION}" -m "v${VERSION}"
    git push origin main
    git push origin "v${VERSION}"
else
    echo "==> Would tag v${VERSION} and push main + tag to origin"
fi

# ---- 5. Wait for the mirror Action ---------------------------------------
if [[ "${DRY_RUN}" == "0" ]]; then
    echo "==> Waiting for the mirror to push tag v${VERSION} to ${PUBLIC_REPO}..."
    for i in $(seq 1 30); do
        if gh api "repos/${PUBLIC_REPO}/git/refs/tags/v${VERSION}" --jq '.ref' >/dev/null 2>&1; then
            echo "    found"; break
        fi
        if [[ "$i" -eq 30 ]]; then
            echo "ERROR: tag not on ${PUBLIC_REPO} after 5 minutes. Check the mirror Action." >&2; exit 1
        fi
        sleep 10
    done
else
    echo "==> Would wait for the mirror to push the tag to ${PUBLIC_REPO}"
fi

# ---- 6. GitHub release on the public repo --------------------------------
FIRST_LINE=$(head -1 "${NOTES_FILE}" 2>/dev/null | sed -E 's/^#+[[:space:]]*//' || true)
TITLE="v${VERSION}${FIRST_LINE:+: ${FIRST_LINE}}"
if [[ "${DRY_RUN}" == "0" ]]; then
    echo "==> Creating release ${TITLE} on ${PUBLIC_REPO}"
    gh release create "v${VERSION}" "${ZIP}" --repo "${PUBLIC_REPO}" --verify-tag \
        --title "${TITLE}" --notes-file "${NOTES_FILE}"
    echo "==> Checking the uploaded zip matches the local one"
    REMOTE_DIR=$(mktemp -d)
    gh release download "v${VERSION}" --repo "${PUBLIC_REPO}" --pattern "$(basename "${ZIP}")" --dir "${REMOTE_DIR}"
    if [[ "$(shasum -a 256 < "${ZIP}")" != "$(shasum -a 256 < "${REMOTE_DIR}/$(basename "${ZIP}")")" ]]; then
        rm -rf "${REMOTE_DIR}"; echo "ERROR: uploaded zip differs from the local one." >&2; exit 1
    fi
    rm -rf "${REMOTE_DIR}"
    echo "    matches"
else
    echo "==> Would create release: ${TITLE} with ${ZIP}"
fi

echo
if [[ "${DRY_RUN}" == "1" ]]; then
    echo "Dry run complete."
else
    echo "v${VERSION} shipped: https://github.com/${PUBLIC_REPO}/releases/tag/v${VERSION}"
fi
