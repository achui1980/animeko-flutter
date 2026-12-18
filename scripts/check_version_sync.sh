#!/usr/bin/env bash
set -euo pipefail

cd "$(dirname "$0")/.."
PUBSPEC_VER=$(sed -nE 's/^version:[[:space:]]*([0-9]+\.[0-9]+\.[0-9]+)(\+[0-9]+)?[[:space:]]*$/\1/p' pubspec.yaml)
DART_VER=$(sed -nE "s/^[[:space:]]*const[[:space:]]+String[[:space:]]+kCurrentAppVersion[[:space:]]*=[[:space:]]*'([^']+)'.*/\1/p" lib/domain/settings/app_update_controller.dart)

if [[ -z "$PUBSPEC_VER" || -z "$DART_VER" ]]; then
  echo "Error: could not extract pubspec or kCurrentAppVersion version" >&2
  exit 1
fi
if [[ "$PUBSPEC_VER" != "$DART_VER" ]]; then
  echo "Error: pubspec version $PUBSPEC_VER differs from kCurrentAppVersion $DART_VER" >&2
  exit 1
fi
if [[ "${1:-}" == v* ]]; then
  TAG_VER=${1#v}
  TAG_VER=${TAG_VER%%-build.*}
  if [[ "$TAG_VER" != "$PUBSPEC_VER" ]]; then
    echo "Error: tag version $TAG_VER differs from pubspec version $PUBSPEC_VER" >&2
    exit 1
  fi
fi
echo "Version sync OK: $PUBSPEC_VER"
