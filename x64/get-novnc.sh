#!/usr/bin/env bash
# Download noVNC (vendored by run.sh's static server; not committed to git).
# Usage: bash get-novnc.sh
set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NOVNC_VER="${NOVNC_VER:-1.7.0}"
NOVNC_DIR="$HERE/novnc/noVNC"
TARBALL="$HERE/novnc/noVNC-${NOVNC_VER}.tar.gz"
URL="https://github.com/novnc/noVNC/archive/refs/tags/v${NOVNC_VER}.tar.gz"

if [ -d "$NOVNC_DIR" ]; then
	echo "noVNC already present: $NOVNC_DIR"
	exit 0
fi
mkdir -p "$HERE/novnc"
if [ ! -f "$TARBALL" ]; then
	echo "downloading noVNC v${NOVNC_VER}"
	curl -L -C - --retry 5 --retry-delay 3 -o "$TARBALL.part" "$URL"
	mv -f "$TARBALL.part" "$TARBALL"
fi
tar -xzf "$TARBALL" -C "$HERE/novnc"
# tarball extracts as noVNC-<ver>; normalise to noVNC
if [ ! -d "$NOVNC_DIR" ] && [ -d "$HERE/novnc/noVNC-${NOVNC_VER}" ]; then
	mv "$HERE/novnc/noVNC-${NOVNC_VER}" "$NOVNC_DIR"
fi
[ -f "$NOVNC_DIR/vnc.html" ] || { echo "noVNC extract failed" >&2; exit 1; }
echo "noVNC ready: $NOVNC_DIR"
