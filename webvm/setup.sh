#!/usr/bin/env bash
# Prepare the WebVM (i386, pure-browser) mode: clone upstream leaningtech/webvm
# into ./webvm/, overlay this repo's files, install deps and build.
# Requires: git, node >=18 with npm, docker (for the ext2 image build).
# Usage: bash setup.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # <repo>/webvm
REPO="$(cd "$HERE/.." && pwd)"                        # <repo>
UPSTREAM="${WEBVM_REPO:-https://github.com/leaningtech/webvm.git}"
TARGET="$HERE/webvm"

echo "== 1/4 clone upstream webvm =="
if [ -d "$TARGET/.git" ]; then
	echo "already cloned: $TARGET"
else
	rm -rf "$TARGET"
	git clone --depth 1 "$UPSTREAM" "$TARGET"
fi

echo "== 2/4 overlay this repo's files =="
cp -f "$HERE/files/config_public_terminal.js" "$TARGET/config_public_terminal.js"
cp -f "$HERE/files/serve.mjs" "$TARGET/serve.mjs"
cp -f "$HERE/files/fixup-modes.sh" "$TARGET/fixup-modes.sh"
cp -f "$HERE/files/build-ext2.sh" "$TARGET/build-ext2.sh"
mkdir -p "$TARGET/dockerfiles"
cp -f "$HERE/files/Dockerfile" "$TARGET/dockerfiles/noi_linux"
rm -rf "$TARGET/examples/noi"
mkdir -p "$TARGET/examples"
cp -a "$HERE/files/examples/noi" "$TARGET/examples/noi"
chmod +x "$TARGET/serve.mjs" "$TARGET/build-ext2.sh" "$TARGET/fixup-modes.sh"

echo "== 3/4 npm install + build =="
cd "$TARGET"
npm install
npm run build

echo "== 4/4 build the i386 NOI ext2 image (docker) =="
bash "$TARGET/build-ext2.sh"

echo
echo "DONE. Next:"
echo "  bash $HERE/start.sh        # serve http://127.0.0.1:8081"
echo "  open http://127.0.0.1:8081/ in a browser (needs internet for CheerpX CDN)"
