#!/usr/bin/env bash
#
# tools/build_dmg.sh
#
# Builds a release macOS .app and packages it into a distributable,
# fancy .dmg disk image (using create-dmg) with a drag-to-Applications
# installer layout.
#
# What it does:
#   1. Runs scripts/build_macos.sh to produce a fresh release .app build
#      (flutter pub get + codegen + `flutter build macos --release` +
#      optional built-in rqbit bundling & ad-hoc signing).
#   2. Copies just the .app into a clean staging folder, ensuring rqbit is
#      bundled into Contents/Resources/rqbit (and re-signed) when available
#      on the host or via RQBIT_BIN, while excluding leftover .dSYM bundles.
#   3. Runs create-dmg against that staging folder to produce a
#      volume named "AniMeow" with the app icon on the left and an
#      Applications drop-link on the right.
#
# Requirements:
#   - create-dmg (install with: brew install create-dmg)
#   - rqbit (optional but recommended for out-of-the-box BT playback:
#     brew install rqbit, or pass RQBIT_BIN=/path/to/rqbit)
#
# Usage:
#   ./tools/build_dmg.sh
#   RQBIT_BIN=/path/to/rqbit ./tools/build_dmg.sh
#
# The resulting .dmg is left at:
#   build/dmg/AniMeow.dmg
#
# Run this script from anywhere; it always operates relative to the repo
# root (determined from this script's own location), not the caller's cwd.

set -euo pipefail

# Resolve the repo root as the parent of this script's directory, so the
# script works correctly no matter where it's invoked from.
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/.." && pwd)"
cd "${REPO_ROOT}"

if ! command -v create-dmg >/dev/null 2>&1; then
  echo "ERROR: create-dmg is not installed." >&2
  echo "Install it with: brew install create-dmg" >&2
  exit 1
fi

APP_NAME="AniMeow.app"
APP_PATH="build/macos/Build/Products/Release/${APP_NAME}"
ENTITLEMENTS_PATH="macos/Runner/Release.entitlements"
DMG_DIR="build/dmg"
DMG_NAME="AniMeow.dmg"
DMG_PATH="${DMG_DIR}/${DMG_NAME}"
STAGING_DIR="${DMG_DIR}/staging"
STAGED_APP="${STAGING_DIR}/${APP_NAME}"

echo "==> [1/3] Building release .app via scripts/build_macos.sh"
"${REPO_ROOT}/scripts/build_macos.sh"

if [ ! -d "${APP_PATH}" ]; then
  echo "ERROR: expected app bundle not found at ${APP_PATH} after build" >&2
  exit 1
fi

echo "==> [2/3] Staging a clean copy of ${APP_NAME}"
rm -rf "${STAGING_DIR}"
mkdir -p "${STAGING_DIR}"
cp -R "${APP_PATH}" "${STAGING_DIR}/"

# Ensure rqbit is bundled in the staged .app if available via RQBIT_BIN or PATH.
if [ ! -f "${STAGED_APP}/Contents/Resources/rqbit" ]; then
  RQBIT_SOURCE="${RQBIT_BIN:-$(command -v rqbit 2>/dev/null || true)}"
  if [ -n "${RQBIT_SOURCE}" ] && [ -f "${RQBIT_SOURCE}" ]; then
    mkdir -p "${STAGED_APP}/Contents/Resources"
    rm -f "${STAGED_APP}/Contents/Resources/rqbit"
    cp "${RQBIT_SOURCE}" "${STAGED_APP}/Contents/Resources/rqbit"
    chmod 755 "${STAGED_APP}/Contents/Resources/rqbit"
    codesign --force --sign - --timestamp=none "${STAGED_APP}/Contents/Resources/rqbit" || true
    if [ -f "${ENTITLEMENTS_PATH}" ]; then
      codesign --force --deep --sign - \
        --entitlements "${ENTITLEMENTS_PATH}" \
        --timestamp=none "${STAGED_APP}"
    else
      codesign --force --deep --sign - --timestamp=none "${STAGED_APP}"
    fi
    echo "    bundled rqbit into staged app: ${RQBIT_SOURCE}"
  else
    echo "    NOTE: packaging DMG without built-in rqbit (install via 'brew install rqbit' or set RQBIT_BIN)."
  fi
else
  echo "    verified built-in rqbit at ${STAGED_APP}/Contents/Resources/rqbit"
fi

echo "==> [3/3] Packaging into ${DMG_NAME} with create-dmg"
rm -f "${DMG_PATH}"

create-dmg \
  --volname "AniMeow" \
  --window-pos 200 120 \
  --window-size 600 400 \
  --icon-size 100 \
  --icon "${APP_NAME}" 150 190 \
  --hide-extension "${APP_NAME}" \
  --app-drop-link 450 190 \
  "${DMG_PATH}" \
  "${STAGING_DIR}/" \
  || true
# create-dmg returns a non-zero exit code even on success in some
# environments (its Finder-prettifying AppleScript step can fail on
# machines without Finder automation permissions granted), so we check
# for the actual output file below rather than trusting its exit code.

rm -rf "${STAGING_DIR}"

if [ -f "${DMG_PATH}" ]; then
  echo ""
  echo "DMG created:"
  echo "  ${REPO_ROOT}/${DMG_PATH}"
  echo ""
  echo "Open it with:"
  echo "  open \"${REPO_ROOT}/${DMG_PATH}\""
else
  echo "ERROR: expected dmg not found at ${DMG_PATH}" >&2
  exit 1
fi
