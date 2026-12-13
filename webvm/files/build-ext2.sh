#!/usr/bin/env bash
# Rebuild <repo>/images/noi-linux.ext2 from dockerfiles/noi_linux.
#   1. docker build the i386 NOI toolchain image
#   2. run it, docker export -> rootfs/
#   3. fix ownership + device nodes with a root container (host user cannot mknod)
#   4. mke2fs -t ext2 -r 0 -d rootfs inside a container (host has no e2fsprogs)
#   5. e2fsck -fn the result
# Usage: bash build-ext2.sh   (run from anywhere; paths are derived from this file)
set -euo pipefail

WS="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # <repo>/webvm
REPO="$(cd "$WS/.." && pwd)"                        # <repo>
ROOTFS="$WS/.ext2-rootfs"
IMAGES="$REPO/images"
EXT2="$IMAGES/noi-linux.ext2"
DOCKERFILE="$WS/dockerfiles/noi_linux"
FIXUP="$WS/fixup-modes.sh"
SIZE="${IMAGE_SIZE:-600M}"
# pin the base image so a rebuilt ext2 is reproducible
BASE_IMG="dockerproxy.net/i386/debian:bookworm-slim"
BASE_DIGEST="$(docker inspect --format '{{index .RepoDigests 0}}' "$BASE_IMG" 2>/dev/null || true)"
[ -n "$BASE_DIGEST" ] && BASE_IMG="$BASE_DIGEST"

mkdir -p "$IMAGES"

echo "== 1/5 docker build =="
docker build --platform=linux/386 --build-arg BASE_IMG="$BASE_IMG" \
  -t noi-linux:latest -f "$DOCKERFILE" "$WS"
echo "base image: $BASE_IMG"

echo "== 2/5 docker export =="
docker rm -f noi-export >/dev/null 2>&1 || true
# a previous run may have left root-owned device nodes in rootfs: root removes it first
docker run --rm -v "$ROOTFS":/w debian:bookworm-slim rm -rf /w/* >/dev/null 2>&1 || true
rm -rf "$ROOTFS"
mkdir -p "$ROOTFS"
docker run -d --name noi-export noi-linux:latest sleep 3600 >/dev/null
docker export noi-export | tar -x -C "$ROOTFS"
docker rm -f noi-export >/dev/null
# /tmp must be empty in the image (no manual leftovers)
docker run --rm -v "$ROOTFS":/rootfs debian:bookworm-slim bash -c \
  'rm -rf /rootfs/tmp/* /rootfs/var/tmp/* 2>/dev/null; true'
echo "rootfs size: $(du -sh "$ROOTFS" | cut -f1)"

echo "== 3/5 fix modes + ownership + device nodes (root container) =="
# docker export runs as the host user: every file comes out mode 600 and nothing
# is executable -> bash cannot load libtinfo.so.6 in the browser.
docker run --rm -v "$ROOTFS":/rootfs -v "$FIXUP":/fixup-modes.sh:ro \
  debian:bookworm-slim bash -c 'apt-get update -qq >/dev/null 2>&1; apt-get install -y -qq --no-install-recommends file >/dev/null 2>&1; bash /fixup-modes.sh'

# device nodes + /etc statics (the host user cannot mknod)
docker run --rm -v "$ROOTFS":/rootfs debian:bookworm-slim bash -c '
set -e
cd /rootfs
mknod -m 666 dev/null c 1 3
mknod -m 666 dev/zero c 1 5
mknod -m 666 dev/full c 1 7
mknod -m 666 dev/random c 1 8
mknod -m 666 dev/urandom c 1 9
mknod -m 666 dev/tty c 5 0
mknod -m 600 dev/ptmx c 5 2
mkdir -p dev/pts dev/shm dev/mqueue
chmod 1777 dev/shm dev/pts dev/mqueue
chown -R 0:0 $(for d in etc usr var opt srv bin sbin lib lib32 lib64 run boot mnt media; do [ -e "$d" ] && printf "%s " "$d"; done)
chown -R 1000:1000 home/user
chmod 640 etc/shadow etc/gshadow
chmod 644 etc/login.defs etc/hostname etc/hosts etc/resolv.conf
printf "noi-linux\n" > etc/hostname
printf "127.0.0.1\tlocalhost\n127.0.1.1\tnoi-linux\n::1\tlocalhost ip6-localhost ip6-loopback\n" > etc/hosts
printf "nameserver 8.8.8.8\nnameserver 8.8.4.4\n" > etc/resolv.conf
ls -la dev/null dev/urandom lib/i386-linux-gnu/libtinfo.so.6.4
grep "^user:" etc/passwd
'

echo "== 4/5 mke2fs (atomic: write .tmp, verify, then mv) =="
TMP_EXT2="$IMAGES/noi-linux.ext2.tmp"
rm -f "$TMP_EXT2"
docker run --rm -v "$ROOTFS":/src:ro -v "$IMAGES":/out debian:bookworm-slim bash -c '
set -e
apt-get update -qq >/dev/null 2>&1
apt-get install -y -qq --no-install-recommends e2fsprogs >/dev/null 2>&1
mke2fs -t ext2 -r 0 -d /src /out/noi-linux.ext2.tmp '"$SIZE"' </dev/null
'

echo "== 5/5 e2fsck on the temp image =="
docker run --rm -v "$IMAGES":/out debian:bookworm-slim bash -c '
set -e
apt-get update -qq >/dev/null 2>&1
apt-get install -y -qq --no-install-recommends e2fsprogs >/dev/null 2>&1
e2fsck -fn /out/noi-linux.ext2.tmp
dumpe2fs -h /out/noi-linux.ext2.tmp | grep -E "Block count|Free blocks|Filesystem features|Inode count"
'

# only now replace the published artifact: a failed build keeps the old image
mv -f "$TMP_EXT2" "$EXT2"
ls -la "$EXT2"
echo "ext2 size: $(du -h "$EXT2" | cut -f1)"
echo "ALL DONE"
