#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-debug}"
APP_NAME="ScreenMind"
BUNDLE_DIR="$ROOT_DIR/build/${APP_NAME}.app"
CONTENTS_DIR="$BUNDLE_DIR/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

cd "$ROOT_DIR"

echo "==> Building ${APP_NAME} (${CONFIG})..."
swift build -c "$CONFIG"

BIN_DIR="$(swift build -c "$CONFIG" --show-bin-path)"
BIN_PATH="$BIN_DIR/$APP_NAME"

if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: executable not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> Assembling ${BUNDLE_DIR}..."
rm -rf "$BUNDLE_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/$APP_NAME"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

if [[ -d "$ROOT_DIR/Resources/Assets" ]]; then
  cp -R "$ROOT_DIR/Resources/Assets" "$RESOURCES_DIR/Assets"
  if [[ -f "$ROOT_DIR/Resources/Assets/AppIcon.icns" ]]; then
    cp "$ROOT_DIR/Resources/Assets/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
  fi
fi

echo "==> Signing ${BUNDLE_DIR} (ad-hoc)..."
codesign --force --deep --sign - \
  --entitlements "$ROOT_DIR/Resources/ScreenMind.entitlements" \
  "$BUNDLE_DIR"

echo "==> Done: ${BUNDLE_DIR}"
