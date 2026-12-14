# browser-noi-linux

在**浏览器里运行 NOI Linux** 的两种做法，面向 OI 老师 / 教练，可直接照抄部署：

- **模式 A · 真机桌面版（x64）**：官方 NOI Linux 2.0（Ubuntu 20.04 定制，GNOME 桌面、gcc 9.3.0）在**服务端 KVM** 里启动，浏览器通过 **noVNC** 操作完整桌面。保真度最高，需要一台 Linux x86_64 主机。
- **模式 B · 纯浏览器版（i386）**：基于上游 [WebVM](https://github.com/leaningtech/webvm)（CheerpX 引擎），**零服务器**、静态托管即可，浏览器里直接跑 NOI 风格的 gcc/g++/gdb/python3 终端；代价是 32 位限制。

![NOI Linux 2.0 桌面（x64 KVM + noVNC）](screenshots/desktop.png)

## 浏览器桌面版（WebVM GUI，Alpine i386）

纯浏览器里带壁纸 + 终端窗口的 NOI 风格桌面（Xorg + lightdm + openbox + xterm，
gcc/g++/python3/gdb/vim/make，NOI 官方壁纸），无需 KVM。

- 构建与接线：[`webvm/desktop/README.md`](webvm/desktop/README.md)
- 截图：`screenshots/webvm-desktop.png`
- 实测：`http://127.0.0.1:8082/alpine.html` 冷启动约 2–3 分钟，桌面出现后终端自动跑
  `gcc/g++/python3` 版本与一次 `hello.cpp` 编译运行（输出 `7`）。

## 两种模式对比

| | 模式 A：x64 桌面版 | 模式 B：纯浏览器版 |
| --- | --- | --- |
| 系统 | 官方 NOI Linux 2.0（amd64，GNOME 桌面） | Debian 12 i386（gcc 12 工具链） |
| 执行位置 | 服务端 KVM（qemu + KVM） | 浏览器内 CheerpX（WASM JIT） |
| 浏览器看到 | 完整桌面 + noVNC | 终端窗口 |
| 服务器要求 | Linux x86_64 + `/dev/kvm`，约 15G 磁盘 | 任意静态文件服务器（可 GitHub Pages） |
| 编译器 | gcc/g++ 9.3.0、Python 3.8（与 NOI 官方环境一致） | gcc/g++ 12（**须加 `-std=gnu++14`**） |
| 32 位限制 | 无 | **无 `__int128`**（用 `long long` 替代） |
| 网络 | 服务端 user-mode 网络 | 页面须能访问 CheerpX CDN（见「限制与许可」） |
| 账号 | 自动登录 `ubuntu`；`root` 口令 `password` | 默认用户 `user`，`root` 口令 `password` |

> `password` 是 NOI Linux / WebVM 上游的**公开演示口令**（见上游 README），仅用于本地演示环境，不是本仓库设置的密钥；上公网前请自行改掉。

## 仓库结构

```
x64/                     # 模式 A
  build-iso.sh           # 下载官方 ISO → 裁剪 → 恢复静态库 → 重建 ISO（需 sudo）
  trim/trim-rootfs.sh    # 保守裁剪 + 注入串口自检/9p systemd 单元
  restore-libs.sh        # 从原 squashfs 取回 libgcc.a/libstdc++.a/libsupc++.a 与 usr/lib/sudo/*
  run.sh / stop.sh       # 起停 qemu + websockify + noVNC（幂等，只杀自己的进程）
  get-novnc.sh           # 下载 noVNC（vendored，不入 git）
  serve-novnc.mjs        # 零依赖静态服务器（127.0.0.1:6080）
  systemd/browser-noi-x64.service
webvm/                   # 模式 B
  setup.sh               # clone 上游 webvm → 覆盖本仓文件 → npm build → 构建 ext2 镜像
  files/                 # 覆盖用文件（Dockerfile、config、serve.mjs、fixup-modes.sh、examples/noi）
  start.sh / stop.sh     # 起停 127.0.0.1:8081 静态服务
screenshots/             # 运行证据
docs/                    # 踩坑与修复清单
```

不入仓的大文件：官方 ISO（3.6G）、裁剪后 ISO（2.1G）、rootfs、`*.ext2`（600M）、`webvm/node_modules`、`webvm/build`、noVNC 源码（由脚本下载）。本仓**不重分发 NOI Linux ISO**。

## 模式 A：真机桌面版（x64 KVM + noVNC）

### 依赖

- Linux **x86_64** 且开启 KVM（`ls -l /dev/kvm` 可读；无 KVM 也能跑，但会退化为 TCG 慢速模拟）
- `qemu-system-x86`、`xorriso`、`squashfs-tools`（unsquashfs/mksquashfs）、`curl`、`node`（≥18）、`websockify`（`apt install websockify` 或 `pip3 install websockify`）
- 磁盘约 **15G**（官方 ISO 3.6G + 解包 rootfs 8G + 裁剪后 ISO 2.1G）
- `build-iso.sh` 需要 **root**（设备节点与 xattr）

Debian/Ubuntu 一键：

```sh
sudo apt install qemu-system-x86 xorriso squashfs-tools curl nodejs npm websockify
```

### 快速开始

```sh
git clone https://github.com/fslong520/browser-noi-linux.git
cd browser-noi-linux/x64

# 1) 构建裁剪版 ISO（下载官方 ISO、裁剪到 ~2.1G、恢复静态库、gdm3 自动登录、重建 ISO）
sudo bash build-iso.sh          # 断点续传；重跑会跳过已完成步骤

# 2) 下载 noVNC（一次性）
bash get-novnc.sh

# 3) 起服务（qemu KVM + websockify + noVNC，全部只绑 127.0.0.1）
bash run.sh
```

浏览器打开 **http://127.0.0.1:6080/**，约 1 分钟后进入 GNOME 桌面（自动登录 `ubuntu`，无需密码）。

| 端口 | 用途 |
| --- | --- |
| `127.0.0.1:6080` | noVNC 网页（唯一需要打开的入口） |
| `127.0.0.1:6081` | websockify（WebSocket ↔ VNC） |
| `127.0.0.1:5901` | qemu VNC |

停止：`bash stop.sh`。服务目录 `x64/work/`（日志、pidfile）与 `x64/evidence/`（串口日志）不入 git。

开机自启（可选）：把 `x64/systemd/browser-noi-x64.service` 里的 `/opt/browser-noi-linux` 改成你的克隆路径后 `sudo cp` 到 `/etc/systemd/system/` 并 `sudo systemctl enable --now browser-noi-x64`。

### 构建产物里包含的踩坑修复

详见 [docs/PITFALLS.md](docs/PITFALLS.md)，要点：

- `restore-libs.sh`：从**原 squashfs** 取回被裁剪误删的 `usr/lib/gcc/x86_64-linux-gnu/9/{libgcc.a,libstdc++.a,libsupc++.a}` 与 `usr/lib/sudo/*`；
- `gdm3/custom.conf`：`WaylandEnable=false` + `AutomaticLoginEnable=true` + `AutomaticLogin=ubuntu`（否则无显示器的 KVM 起不来图形、且停在登录框）；
- `filesystem.size` 用 `du -sx --block-size=1` 同步；`md5sum.txt` 重算改动条目并删除 `.gpg` 行；
- `xorriso -boot_image any keep` 必须在 `-map` **之前**，否则引导镜像被丢弃；
- 串口 `console=ttyS0,115200n8` 必须插在 `quiet splash ... ---` 的 `---` **之前**；
- `trim-rootfs.sh` 绝不删 `*.o` / CRT / 链接器静态库（曾把 `libtinfo`、`crt1.o` 一起删掉导致 bash 起不来）。

### 运行证据

- 桌面截图：[screenshots/desktop.png](screenshots/desktop.png)
- 串口自检关键行：[screenshots/serial-evidence.txt](screenshots/serial-evidence.txt)（`gcc 9.3.0`、`Python 3.8.10`、`HELLO-NOI-X64-OK`、`COMPILE-RUN-OK`、`9P-MOUNT-OK`）

### 验证状态

- **已实测通过**：x64 桌面（KVM + noVNC，见上方桌面截图与串口证据）与 i386 WebVM 终端（见 [screenshots/webvm-boot.png](screenshots/webvm-boot.png)，g++ 12 编译运行 + 持久化）均在本机跑通；`restore-libs.sh`、`trim-rootfs.sh`、`stop.sh`、`serve.mjs` 等脚本已分别做过功能验证。
- **未端到端验证**：`build-iso.sh` 一键脚本**尚未在干净机器上从头跑通**（本机产物是分步手动验证的成果），`webvm/setup.sh` 同理未全流程验证；两者如在你的机器上失败，请按 [docs/PITFALLS.md](docs/PITFALLS.md) 里的步骤手工执行，或开 issue 反馈。

## 模式 B：纯浏览器版（WebVM / CheerpX，i386）

### 依赖

- `git`、`node ≥ 18`（含 npm）、`docker`（构建 i386 ext2 镜像）
- 浏览器端需能访问 `https://cxrtnc.leaningtech.com/`（CheerpX 引擎 CDN）

### 快速开始

```sh
git clone https://github.com/fslong520/browser-noi-linux.git
cd browser-noi-linux/webvm

bash setup.sh     # clone 上游 webvm + 覆盖本仓文件 + npm build + 构建 ext2 镜像
bash start.sh     # 起 127.0.0.1:8081
```

浏览器打开 **http://127.0.0.1:8081/**，几秒内出现 shell 提示符。

```sh
# 容器里编译运行（NOI 官方参数）
cd ~/examples/noi
g++ -O2 -std=gnu++14 -o hello hello.cpp
echo "3 4" | ./hello        # -> 7
python3 hello.py
```

停止：`bash stop.sh`。上游 WebVM 覆盖前的差异见 [webvm/README.md](webvm/README.md)。

## 账号与口令

| 模式 | 登录 | root 口令 |
| --- | --- | --- |
| A（x64 桌面） | GDM 自动登录 `ubuntu`（无需密码） | `password`（NOI Linux 上游演示口令） |
| B（WebVM 终端） | 默认用户 `user` | `password`（WebVM 上游 banner 原文） |

## 限制与许可

- **i386 无 `__int128`**：模式 B 是 32 位目标，gcc 直接拒绝 `__int128`，请用 `long long`。
- **gcc 12 默认 `gnu++17`**：NOI 官方参数是 `-std=gnu++14`，模式 B 必须显式带上。
- **CheerpX 许可**：页面运行时从 Leaning Technologies 的 CDN 加载 CheerpX 引擎；**个人使用免费，机构（含非营利、高校、公共部门）部署需要商业许可**，且把 CheerpX 构建下载到别处自行托管也需商业许可。详见 [CheerpX licensing](https://cheerpx.io/licensing)。
- **离线不可用（模式 B）**：没有出网访问则终端不会启动。
- **ISO 不重分发**：`build-iso.sh` 从 NOI 官方地址 <https://noiresources.ccf.org.cn/download/ubuntu-noi-v2.0.iso> 下载（NOI 官方公告：<https://noi.ccf.org.cn/gynoi/jsgz/2021-07-16/732450.shtml>），本仓库不含任何 ISO 或其衍生镜像；请遵守 CCF/NOI 对系统镜像的使用规定。
- **组件归属**：WebVM/CheerpX © Leaning Technologies（Apache-2.0）；noVNC（BSD-3-Clause）；QEMU（GPL-2.0）；NOI Linux 2.0 © CCF/NOI。本仓库脚本以 [MIT](LICENSE) 发布，与上述组件许可独立。

## License

本仓库自编脚本与文档：MIT（见 [LICENSE](LICENSE)）。第三方组件按其各自许可，归属见上。
