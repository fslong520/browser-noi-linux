#!/usr/bin/env bash
# Trim / rebuild the official NOI Linux 2.0 (amd64) ISO into a browser-friendly
# live ISO (~2.1G): download -> unpack -> trim -> restore libs -> gdm3 autologin
# -> mksquashfs -> sync filesystem.size / md5sum.txt -> xorriso rebuild.
#
# Run with sudo (unsquashfs/mksquashfs/xorriso need root for device nodes and
# xattrs). All paths are derived from this script's own directory.
# Usage: sudo bash x64/build-iso.sh
set -uo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="${NOI_WORK:-$HERE/work}"
ISO_ORIG="$WORK/ubuntu-noi-v2.0.iso"
ISO_URL="${NOI_ISO_URL:-https://noiresources.ccf.org.cn/download/ubuntu-noi-v2.0.iso}"
ISO_NEW="$HERE/noi-linux-x64-trim.iso"
ROOTFS="$WORK/rootfs"
SQ="$WORK/filesystem.squashfs"
EXTRACT="$WORK/iso-extract"
LOGDIR="$WORK/logs"

log() { echo "[$(date +%H:%M:%S)] $*"; }
die() { log "ERROR: $*"; exit 1; }

for c in curl xorriso unsquashfs mksquashfs md5sum du grep sed; do
	command -v "$c" >/dev/null 2>&1 || die "missing dependency: $c"
done
mkdir -p "$WORK" "$LOGDIR"

# ---- 1. official ISO (resumable download) ----
if [ -f "$ISO_ORIG" ]; then
	log "ISO already present: $ISO_ORIG ($(stat -c%s "$ISO_ORIG") bytes)"
else
	log "downloading official ISO (resume with curl -C -): $ISO_URL"
	curl -L -C - --retry 5 --retry-delay 3 -o "$ISO_ORIG.part" "$ISO_URL" || die "download failed"
	mv -f "$ISO_ORIG.part" "$ISO_ORIG"
fi

# ---- 2. unpack ISO ----
if [ -d "$EXTRACT/isolinux" ]; then
	log "ISO already extracted: $EXTRACT"
else
	log "extracting ISO with xorriso"
	xorriso -indev "$ISO_ORIG" -osirrox on -extract / "$EXTRACT" >"$LOGDIR/xorriso-extract.log" 2>&1 \
		|| die "xorriso extract failed, see $LOGDIR/xorriso-extract.log"
fi

# ---- 3. unsquashfs casper/filesystem.squashfs -> rootfs ----
if [ -d "$ROOTFS/etc" ]; then
	log "rootfs already unsquashed: $ROOTFS"
else
	log "unsquashfs (needs root for device nodes)"
	unsquashfs -d "$ROOTFS" "$EXTRACT/casper/filesystem.squashfs" >"$LOGDIR/unsquashfs.log" 2>&1 \
		|| die "unsquashfs failed, see $LOGDIR/unsquashfs.log"
fi

# ---- 4. trim (locale/doc/fonts/firmware cuts + serial self-test + 9p units) ----
bash "$HERE/trim/trim-rootfs.sh" "$ROOTFS" "$EXTRACT" || die "trim-rootfs.sh failed"

# ---- 5. restore linker archives & sudo that step 4's *.a sweep removed ----
bash "$HERE/restore-libs.sh" "$EXTRACT/casper/filesystem.squashfs" "$ROOTFS" \
	|| die "restore-libs.sh failed"

# ---- 6. gdm3: disable Wayland, auto-login the live user (idempotent) ----
GDM3="$ROOTFS/etc/gdm3/custom.conf"
if [ -f "$GDM3" ]; then
	if ! grep -q '^\[daemon\]' "$GDM3"; then printf '[daemon]\n' >>"$GDM3"; fi
	set_daemon() { # key value  ->  uncomment or insert under [daemon]
		local key="$1" val="$2"
		local line="${key}=${val}"   # 注意：不要写成 local a=1 b=$a（bash 展开时机陷阱）
		if grep -qE "^#? *${key}=" "$GDM3"; then
			sed -i -E "s|^#? *${key}=.*|${line}|" "$GDM3"
		else
			sed -i "/^\[daemon\]/a ${line}" "$GDM3"
		fi
	}
	set_daemon WaylandEnable false
	set_daemon AutomaticLoginEnable true
	set_daemon AutomaticLogin ubuntu
	log "gdm3 custom.conf [daemon]:"
	sed -n '/^\[daemon\]/,/^\[/p' "$GDM3" | grep -E '^(WaylandEnable|AutomaticLogin)' || true
else
	log "WARN: $GDM3 missing, skip autologin patch"
fi

# ---- 7. filesystem.size (du -sx --block-size=1, matches casper convention) ----
SIZE=$(du -sx --block-size=1 "$ROOTFS" | cut -f1)
printf '%s' "$SIZE" >"$WORK/filesystem.size"
log "filesystem.size = $SIZE"

# ---- 8. mksquashfs (zstd, 1M blocks) ----
log "mksquashfs -> $SQ (zstd, block 1M, this takes a while)"
rm -f "$SQ"
mksquashfs "$ROOTFS" "$SQ" -comp zstd -b 1M -noappend -no-progress >"$LOGDIR/mksquashfs.log" 2>&1 \
	|| die "mksquashfs failed, see $LOGDIR/mksquashfs.log"
log "squashfs size = $(stat -c%s "$SQ") bytes"

# ---- 9. md5sum.txt: recompute touched entries, drop the .gpg line ----
MD5="$WORK/md5sum.txt"
grep -v 'filesystem_squashfs.gpg' "$EXTRACT/md5sum.txt" >"$MD5" || die "md5sum.txt missing in ISO"
set_hash() { # path-in-iso  local-file
	local md5
	md5=$(md5sum "$2" | awk '{print $1}')
	sed -i -E "s|^[0-9a-f]{32}  \./$1\$|$md5  ./$1|" "$MD5"
	grep -qE "\./$1\$" "$MD5" || echo "$md5  ./$1" >>"$MD5"
}
set_hash 'casper/filesystem.squashfs' "$SQ"
set_hash 'casper/filesystem.size' "$WORK/filesystem.size"
set_hash 'isolinux/txt.cfg' "$EXTRACT/isolinux/txt.cfg"
set_hash 'boot/grub/grub.cfg' "$EXTRACT/boot/grub/grub.cfg"
set_hash 'boot/grub/loopback.cfg' "$EXTRACT/boot/grub/loopback.cfg"
grep -E 'casper/filesystem\.(squashfs|size)|isolinux/txt\.cfg|boot/grub/(grub|loopback)\.cfg' "$MD5"

# ---- 10. xorriso rebuild: boot_image any keep FIRST, then map replacements ----
log "xorriso rebuild -> $ISO_NEW"
rm -f "$ISO_NEW"
xorriso -indev "$ISO_ORIG" \
	-outdev "$ISO_NEW" \
	-boot_image any keep \
	-map "$SQ" /casper/filesystem.squashfs \
	-map "$WORK/filesystem.size" /casper/filesystem.size \
	-map "$MD5" /md5sum.txt \
	-map "$EXTRACT/isolinux/txt.cfg" /isolinux/txt.cfg \
	-map "$EXTRACT/boot/grub/grub.cfg" /boot/grub/grub.cfg \
	-map "$EXTRACT/boot/grub/loopback.cfg" /boot/grub/loopback.cfg \
	-rm /casper/filesystem_squashfs.gpg \
	-commit >"$LOGDIR/xorriso-rebuild.log" 2>&1
RC=$?
grep -iE 'El Torito|boot_image|SORRY|FAILURE|discarded|completed' "$LOGDIR/xorriso-rebuild.log" | head -20
[ $RC -eq 0 ] || die "xorriso failed exit=$RC, see $LOGDIR/xorriso-rebuild.log"
log "DONE: $ISO_NEW ($(stat -c%s "$ISO_NEW") bytes). Next: bash $HERE/run.sh"
exit 0
