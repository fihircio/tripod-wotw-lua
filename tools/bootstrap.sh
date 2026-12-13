#!/usr/bin/env bash
# Fetch the toolchain a fresh clone needs. The Luau CLI is gitignored (binaries do
# not belong in a source tree), so a clone has no tools/bin until this runs.
set -euo pipefail
cd "$(dirname "$0")/.." || exit 1

# git does not track empty directories, so a fresh clone has no build/ or tools/bin/
# and `rojo build -o build/...` fails with "No such file or directory". Make them.
mkdir -p build tools/bin

if [ -x tools/bin/luau ] && [ -x tools/bin/luau-compile ]; then
  echo "luau cli already present: $(tools/bin/luau-compile --null /dev/null 2>&1 | head -1 || true)"
  exit 0
fi

case "$(uname -s)-$(uname -m)" in
  Darwin-arm64)  asset="luau-macos.zip" ;;
  Darwin-x86_64) asset="luau-macos.zip" ;;
  Linux-x86_64)  asset="luau-ubuntu.zip" ;;
  *)
    echo "unsupported platform $(uname -s)-$(uname -m): install luau yourself into tools/bin/"
    exit 1
    ;;
esac

echo "fetching $asset ..."
mkdir -p tools/bin
tmp=$(mktemp -d)
curl -sSL -o "$tmp/luau.zip" "https://github.com/luau-lang/luau/releases/latest/download/$asset"
unzip -oq "$tmp/luau.zip" -d tools/bin
chmod +x tools/bin/luau tools/bin/luau-compile 2>/dev/null || true
rm -rf "$tmp"

echo "--- verifying ---"
./tools/check.sh
echo "--- toolchain ready: rojo + luau cli ---"
