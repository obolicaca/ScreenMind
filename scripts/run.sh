#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-debug}"

"$ROOT_DIR/scripts/bundle-app.sh" "$CONFIG"

echo "==> Launching ScreenMind.app..."
open "$ROOT_DIR/build/ScreenMind.app"
