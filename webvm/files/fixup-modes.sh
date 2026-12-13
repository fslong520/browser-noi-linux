#!/usr/bin/env bash
# Runs INSIDE a root container with the exported rootfs mounted at /rootfs.
# `docker export` runs as the host user, so every file comes out mode 600 and
# nothing is executable -> in the browser bash cannot load libtinfo.so.6 and
# /usr/bin/id reports "Permission denied".
set -euo pipefail
cd /rootfs

# 1) classify: ELF (binaries + .so) and shebang scripts stay executable
find . -xdev -type f -print0 | xargs -0 file -b --mime-type > /dev/null 2>&1 || true
find . -xdev -type f -print0 | xargs -0 file > /tmp/filelist.txt
awk -F': ' '
  $2 ~ /ELF/ { print $1 "\t755"; next }
  { print $1 "\t644" }
' /tmp/filelist.txt > /tmp/modes.txt
# shebang scripts: file(1) reports "a /... script" (grep exits 1 when none)
grep -E ': (a |an ).*script' /tmp/filelist.txt | awk -F': ' '{print $1 "\t755"}' >> /tmp/modes.txt || true

while IFS=$'\t' read -r f mode; do
  [ -n "$f" ] && [ -e "$f" ] && chmod "$mode" "$f"
done < /tmp/modes.txt
echo "classified: $(wc -l < /tmp/modes.txt) files"

# 2) directories world-traversable
find . -xdev -type d -exec chmod 755 {} +

# 3) setuid helpers dpkg expects (sudo-less image, keep the convention)
for b in usr/bin/newgrp usr/bin/chfn usr/bin/chsh usr/bin/gpasswd usr/bin/passwd; do
  [ -f "$b" ] && chmod 4755 "$b" || true
done

# 4) secret-ish files stay private, profile scripts readable
chmod 640 etc/shadow etc/gshadow
chmod 644 etc/login.defs etc/hostname etc/hosts etc/resolv.conf \
  home/user/.bashrc home/user/.profile home/user/.bash_logout

echo "== modes check =="
stat -c "%a %n" bin/bash usr/bin/id usr/bin/gcc usr/bin/python3 usr/bin/vim \
  lib/i386-linux-gnu/libtinfo.so.6.4 etc/passwd etc/shadow
echo "non-executable under usr/bin: $(find usr/bin -maxdepth 1 -type f ! -perm -u+x | wc -l)"
echo "files still mode 600: $(find . -xdev -type f -perm 600 | wc -l)"
