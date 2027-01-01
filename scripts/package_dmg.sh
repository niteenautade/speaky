#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
VERSION="${VERSION:-1.7.0}"
UNIVERSAL="${UNIVERSAL:-0}"
if [ "${1:-}" = "--universal" ]; then
  UNIVERSAL=1
fi

APP_SRC="$ROOT_DIR/build/Speaky.app"
STAGING_DIR="$ROOT_DIR/build/dmg-staging"
DMG_PATH="$ROOT_DIR/build/Speaky-$VERSION.dmg"

UNIVERSAL="$UNIVERSAL" VERSION="$VERSION" "$ROOT_DIR/scripts/build.sh"

echo "==> Creating drag-and-drop installer $DMG_PATH..."
rm -rf "$STAGING_DIR" "$DMG_PATH"
mkdir -p "$STAGING_DIR"
ditto "$APP_SRC" "$STAGING_DIR/Speaky.app"
ln -s /Applications "$STAGING_DIR/Applications"

hdiutil create \
  -volname "Speaky" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  "$DMG_PATH" >/dev/null

rm -rf "$STAGING_DIR"
hdiutil verify "$DMG_PATH" >/dev/null

if [ -n "${APPLE_ID:-}" ] && [ -n "${APPLE_TEAM_ID:-}" ] && [ -n "${APPLE_APP_SPECIFIC_PASSWORD:-}" ]; then
  echo "==> Submitting $DMG_PATH for notarization..."
  xcrun notarytool submit "$DMG_PATH" \
    --apple-id "$APPLE_ID" \
    --team-id "$APPLE_TEAM_ID" \
    --password "$APPLE_APP_SPECIFIC_PASSWORD" \
    --wait
  xcrun stapler staple "$DMG_PATH"
fi

echo "Created installer DMG: $DMG_PATH ($(ls -lh "$DMG_PATH" | awk '{print $5}'))"
