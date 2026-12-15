#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

CLT_FRAMEWORKS="/Library/Developer/CommandLineTools/Library/Developer/Frameworks"
CLT_USRLIB="/Library/Developer/CommandLineTools/Library/Developer/usr/lib"

if [[ -d "${CLT_FRAMEWORKS}/Testing.framework" ]] && ! xcode-select -p 2>/dev/null | grep -q "Xcode.app"; then
  exec swift test --enable-swift-testing --disable-xctest \
    -Xswiftc "-F${CLT_FRAMEWORKS}" \
    -Xlinker "-F${CLT_FRAMEWORKS}" \
    -Xlinker -rpath -Xlinker "${CLT_FRAMEWORKS}" \
    -Xlinker -rpath -Xlinker "${CLT_USRLIB}" \
    "$@"
else
  exec swift test "$@"
fi
