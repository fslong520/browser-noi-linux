#!/usr/bin/env bash
# Restore files that the conservative trim accidentally removed, extracting
# them straight out of the ORIGINAL (untrimmed) squashfs so we do not need the
# 3.6G ISO unpacked a second time.
#
#   usr/lib/gcc/x86_64-linux-gnu/9/{libgcc.a,libstdc++.a,libsupc++.a}
#   usr/lib/sudo/*
#
# Usage: restore-libs.sh <original-squashfs> <rootfs-dir>
# Run as root (device nodes / ownership).
set -euo pipefail

SQ="${1:?usage: restore-libs.sh <original-squashfs> <rootfs-dir>}"
ROOTFS="${2:?usage: restore-libs.sh <original-squashfs> <rootfs-dir>}"
[ -f "$SQ" ] || { echo "squashfs not found: $SQ" >&2; exit 1; }
[ -d "$ROOTFS" ] || { echo "rootfs not found: $ROOTFS" >&2; exit 1; }

GCC9_DIR="usr/lib/gcc/x86_64-linux-gnu/9"
ARCHIVES="usr/lib/gcc/x86_64-linux-gnu/9/libgcc.a \
usr/lib/gcc/x86_64-linux-gnu/9/libstdc++.a \
usr/lib/gcc/x86_64-linux-gnu/9/libsupc++.a"

echo "== restoring static archives + sudo from original squashfs =="
# extract only the listed paths (relative to the squashfs root) into a temp dir
STAGE="$(mktemp -d)"
trap 'rm -rf "$STAGE"' EXIT
unsquashfs -match -no-wildcards -d "$STAGE" "$SQ" $ARCHIVES usr/lib/sudo \
	|| { echo "unsquashfs selective extract failed" >&2; exit 1; }

for f in libgcc.a libstdc++.a libsupc++.a; do
	src="$STAGE/$GCC9_DIR/$f"
	if [ -f "$src" ]; then
		mkdir -p "$ROOTFS/$GCC9_DIR"
		cp -a "$src" "$ROOTFS/$GCC9_DIR/$f"
		echo "restored $GCC9_DIR/$f ($(stat -c%s "$ROOTFS/$GCC9_DIR/$f") bytes)"
	else
		echo "MISSING in original squashfs: $GCC9_DIR/$f" >&2
		exit 1
	fi
done
if [ -d "$STAGE/usr/lib/sudo" ]; then
	mkdir -p "$ROOTFS/usr/lib"
	rm -rf "$ROOTFS/usr/lib/sudo"
	cp -a "$STAGE/usr/lib/sudo" "$ROOTFS/usr/lib/sudo"
	echo "restored usr/lib/sudo ($(find "$ROOTFS/usr/lib/sudo" -type f | wc -l) files)"
else
	echo "MISSING in original squashfs: usr/lib/sudo" >&2
	exit 1
fi
echo "restore-libs: OK"
