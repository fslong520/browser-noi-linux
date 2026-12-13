#!/bin/bash
# 保守裁剪 NOI Linux 2.0 rootfs + 注入自检/9p 单元 + 串口 cmdline。
# 用法: sudo bash trim-rootfs.sh <rootfs-dir> [iso-extract-dir]
#   rootfs-dir      unsquashfs 解出的 rootfs（脚本就地裁剪）
#   iso-extract-dir 官方 ISO 解包目录（用于给 isolinux/grub 的 cmdline 加
#                   console=ttyS0）；缺省不改引导文件
set -uo pipefail
R="${1:?usage: trim-rootfs.sh <rootfs-dir> [iso-extract-dir]}"
EXTRACT="${2:-}"
[ -d "$R" ] || { echo "rootfs not found: $R" >&2; exit 1; }
cd "$R" || exit 1

log(){ echo "[$(date +%H:%M:%S)] $*"; }

log "BEFORE $(du -sx --block-size=1 "$R" | cut -f1)"

# ---------- A. 裁剪 ----------
# A1 非 zh_CN/en 语言包（locale-langpack / help / help-langpack / man）
for d in usr/share/locale-langpack/*; do
  b=$(basename "$d")
  case "$b" in zh_CN|en|en_*) ;; *) rm -rf "$d";; esac
done
for d in usr/share/help/*; do
  b=$(basename "$d")
  case "$b" in zh_CN|C) ;; *) rm -rf "$d";; esac
done
for d in usr/share/help-langpack/*; do
  b=$(basename "$d")
  case "$b" in zh_CN|en|en_*) ;; *) rm -rf "$d";; esac
done
for d in usr/share/man/*; do
  b=$(basename "$d")
  case "$b" in man1|man2|man3|man4|man5|man6|man7|man8) ;; *) rm -rf "$d";; esac
done
for d in usr/share/locale/*; do
  b=$(basename "$d")
  case "$b" in zh_CN|zh_CN.UTF-8|en|en_US|en_US.UTF-8|C|C.UTF-8) ;; *) rm -rf "$d";; esac
done

# A2 文档/手册（整目录，dpkg list 不影响运行）
rm -rf usr/share/doc/lazarus usr/share/doc/fp-docs usr/share/fpcsrc

# A3 内核头文件（不编内核）
rm -rf usr/src/linux-headers-*

# A4 snapd seed（GNOME 3.36 不依赖 snap；snapd.seeded 仅 WantedBy multi-user 不阻塞桌面）
rm -rf var/lib/snapd/seed

# A5 apt lists（离线评测环境）
rm -rf var/lib/apt/lists/*

# A6 非中文字体（保留 arphic/noto/truetype-noto/ubuntu/liberation*/dejavu/droid/freefont/tlwg/X11/type1）
cd usr/share/fonts || exit 1
find . -mindepth 2 -maxdepth 2 -type d | while read -r d; do
  case "$d" in
    ./opentype/noto|./opentype/urw-base35|./truetype/arphic|./truetype/noto|./truetype/ubuntu|./truetype/liberation|./truetype/liberation2|./truetype/dejavu|./truetype/droid|./truetype/freefont|./truetype/tlwg|./X11/*|./type1/*) ;;
    *) rm -rf "$d";;
  esac
done
cd "$R" || exit 1

# A7 firmware：无 virtio/bochs/qxl 依赖（KVM 用 bochs-drm 不需 fw），删硬件专用大块
cd usr/lib/firmware || exit 1
for d in netronome amdgpu intel liquidio qcom qed brcm mellanox dpaa2 ath10k mrvl i915 radeon ti-connectivity mediatek cxgb4 nvidia asihpi bnx2x bnx2 atl1c atl1e atlantic be2net bfa can- driver_sdio qat mstar scpi mvebu steamio pl330 keyspan_ia etc; do
  rm -rf "$d"
done
rm -f intel-ucode/* amd-ucode/* 2>/dev/null
cd "$R" || exit 1

# A8 静态库（评测只用动态链接；.a 不参与运行）
find usr/lib/x86_64-linux-gnu -maxdepth 1 -name '*.a' -delete

# A9 我的文档/缓存（skel 里的 vscode 预置）
rm -rf etc/skel/.vscode etc/skel/.cache

# A10 同义词库非英中、词典非英
cd usr/share/mythes || exit 1
for f in *; do
  case "$f" in th_en_US*|th_en_AU*|thes_*|README*|changelog*|copyright*) ;; *) rm -f "$f";; esac
done
cd "$R" || exit 1
cd usr/share/dict || exit 1
for f in *; do
  case "$f" in american-english|british-english|README*|words|words.pre-dictionaries-common|cracklib-small) ;; *) rm -f "$f";; esac
done
cd "$R" || exit 1

# A11 ibus emoji 字典（42M，非中文输入必需；保留 unicode-names）
cd usr/share/ibus/dicts 2>/dev/null && { for f in emoji-*.dict; do [ "$f" = "emoji-en.dict" ] || rm -f "$f"; done; cd "$R"; }

# A12 valgrind 文档、tegaki 模型（手写输入法模型）
rm -rf usr/share/doc/valgrind usr/share/tegaki

log "AFTER-TRIM $(du -sx --block-size=1 "$R" | cut -f1)"

# ---------- B. 注入 systemd 单元 ----------
mkdir -p "$R/etc/systemd/system/multi-user.target.wants" "$R/usr/local/sbin" "$R/mnt/share"

cat > "$R/etc/systemd/system/noi-serial-selftest.service" <<'EOF'
[Unit]
Description=NOI serial self-test to ttyS0
After=network.target
[Service]
Type=oneshot
RemainAfterExit=yes
StandardOutput=tty
StandardError=tty
TTYPath=/dev/ttyS0
ExecStart=/usr/local/sbin/noi-selftest.sh
[Install]
WantedBy=multi-user.target
EOF

cat > "$R/usr/local/sbin/noi-selftest.sh" <<'EOF'
#!/bin/sh
exec > /dev/ttyS0 2>&1
echo "=== NOI-X64-SELFTEST START ==="
date -u
uname -a
echo "arch=$(uname -m)"
gcc --version | head -1
g++ --version | head -1
python3 --version
echo "=== hello ==="
T=$(mktemp -d)
cat > "$T/hello.cpp" <<'CPP'
#include <iostream>
int main(){ std::cout << "HELLO-NOI-X64-OK" << std::endl; return 0; }
CPP
g++ -O2 -o "$T/hello" "$T/hello.cpp" && "$T/hello" && echo "COMPILE-RUN-OK"
rm -rf "$T"
echo "=== 9p share ==="
mkdir -p /mnt/share
mount -t 9p -o trans=virtio,version=9p2000.L hostshare /mnt/share && echo "9P-MOUNT-OK" && ls -la /mnt/share | head
echo "=== NOI-X64-SELFTEST END ==="
EOF
chmod 755 "$R/usr/local/sbin/noi-selftest.sh"

cat > "$R/etc/systemd/system/noi-9p-share.mount" <<'EOF'
[Unit]
Description=Mount host 9p share
Before=noi-serial-selftest.service
[Mount]
What=hostshare
Where=/mnt/share
Type=9p
Options=trans=virtio,version=9p2000.L
[Install]
WantedBy=multi-user.target
EOF

ln -sfn /etc/systemd/system/noi-serial-selftest.service "$R/etc/systemd/system/multi-user.target.wants/noi-serial-selftest.service"
ln -sfn /etc/systemd/system/noi-9p-share.mount "$R/etc/systemd/system/multi-user.target.wants/noi-9p-share.mount"

# ---------- C. 串口 cmdline ----------
# console=ttyS0 必须追加在内核参数 "quiet splash ... ---" 的 "---" 之前，
# 直接追加到行尾会落到 "---" 之后而被当作 init 参数（踩坑：console 不生效）。
if [ -n "$EXTRACT" ] && [ -d "$EXTRACT" ]; then
  for f in "$EXTRACT/isolinux/txt.cfg" "$EXTRACT/isolinux/rqtxt.cfg" "$EXTRACT/boot/grub/grub.cfg" "$EXTRACT/boot/grub/loopback.cfg"; do
    [ -f "$f" ] || continue
    if grep -q 'console=ttyS0' "$f"; then log "console already in $f"; else
      sed -i \
        -e 's|\(quiet splash\)|\1 console=ttyS0,115200n8|g' \
        -e 's|\(quiet ---\)|\1 console=ttyS0,115200n8|g' \
        -e 's|\( rescue/enable=true\) ---|\1 console=ttyS0,115200n8 ---|' \
        "$f"
      log "console added: $f"
    fi
  done
else
  log "no iso-extract dir given, skip boot cmdline patch"
fi

log "FINAL $(du -sx --block-size=1 "$R" | cut -f1)"
log "done"
