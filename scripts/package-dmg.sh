#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
APP_NAME="ScreenMind"
VERSION="${SCREENMIND_VERSION:-0.1.0}"
ARCH="${SCREENMIND_ARCH:-arm64}"

APP_SOURCE="${1:-$ROOT_DIR/.output/${APP_NAME}.app}"
DIST_DIR="$ROOT_DIR/dist"
DMG_NAME="${APP_NAME}-${VERSION}-${ARCH}.dmg"
DMG_PATH="$DIST_DIR/$DMG_NAME"
SHA_PATH="${DMG_PATH}.sha256"

cd "$ROOT_DIR"

if [[ ! -d "$APP_SOURCE" ]]; then
  echo "==> ${APP_SOURCE} not found; building Release bundle first..."
  ./scripts/bundle-app.sh release
  mkdir -p "$ROOT_DIR/.output"
  rm -rf "$ROOT_DIR/.output/${APP_NAME}.app"
  cp -R "$ROOT_DIR/build/${APP_NAME}.app" "$ROOT_DIR/.output/${APP_NAME}.app"
  APP_SOURCE="$ROOT_DIR/.output/${APP_NAME}.app"
fi

echo "==> Verifying code signature of ${APP_SOURCE}..."
codesign --verify --deep --strict "$APP_SOURCE"

STAGING_DIR="$(mktemp -d /tmp/screenmind-dmg-staging.XXXXXX)"
cleanup() {
  rm -rf "$STAGING_DIR"
}
trap cleanup EXIT

echo "==> Preparing DMG staging directory..."
cp -R "$APP_SOURCE" "$STAGING_DIR/${APP_NAME}.app"
ln -s /Applications "$STAGING_DIR/Applications"

mkdir -p "$DIST_DIR"
rm -f "$DMG_PATH" "$SHA_PATH"

echo "==> Creating compressed UDZO image ${DMG_PATH}..."
hdiutil create \
  -volname "${APP_NAME} ${VERSION}" \
  -srcfolder "$STAGING_DIR" \
  -ov \
  -format UDZO \
  -imagekey zlib-level=9 \
  "$DMG_PATH"

echo "==> Computing SHA-256 checksum..."
(cd "$DIST_DIR" && shasum -a 256 "$DMG_NAME" > "${DMG_NAME}.sha256")

echo "==> Verifying DMG integrity..."
hdiutil verify "$DMG_PATH"

echo "==> Done:"
ls -lh "$DMG_PATH" "$SHA_PATH"
cat "$SHA_PATH"
