# 踩坑与修复清单（PITFALLS）

以下每条都是本次「浏览器运行 NOI Linux」实际踩到并已修复的坑，对应修复代码都在本仓库里。

## 模式 A（x64 KVM + noVNC）

### A1. 静态库被裁剪误删 → 链接失败

- **现象**：`trim` 阶段 `find -name '*.a' -delete` 把链接器需要的静态库一起删了，编译报 `cannot find -lgcc` / `cannot find -lstdc++`。
- **修复**：`x64/restore-libs.sh` 用 `unsquashfs -match -no-wildcards -d <tmp>` **从原 squashfs 精确取回**：
  - `usr/lib/gcc/x86_64-linux-gnu/9/libgcc.a`
  - `usr/lib/gcc/x86_64-linux-gnu/9/libstdc++.a`
  - `usr/lib/gcc/x86_64-linux-gnu/9/libsupc++.a`
  - `usr/lib/sudo/*`
- **调用**：`x64/build-iso.sh` 第 5 步自动执行。

### A2. 无显示器的 KVM 起不来图形 / 停在登录框

- **现象**：`-display none` 的 KVM 里 GDM 走 Wayland 起不来；即使起来了也停在 gdm 登录界面，没法自动进桌面。
- **修复**：`x64/build-iso.sh` 第 6 步改 `rootfs/etc/gdm3/custom.conf`（幂等，uncomment 或插入 `[daemon]` 段）：

  ```ini
  [daemon]
  WaylandEnable=false
  AutomaticLoginEnable=true
  AutomaticLogin=ubuntu
  ```

### A3. `xorriso -boot_image any keep` 位置

- **现象**：`-boot_image any keep` 放在 `-map` 之后时 El Torito 引导镜像被丢弃，产出的 ISO 引导不起来。
- **修复**：`x64/build-iso.sh` 第 10 步把 `-boot_image any keep` 放在 `-indev/-outdev` 之后、所有 `-map` **之前**，并用 `-rm /casper/filesystem_squashfs.gpg` 删除失效的签名校验。

### A4. `filesystem.size` 与 `md5sum.txt` 不同步

- **现象**：裁剪后 squashfs 变小，`casper/filesystem.size` 与 `md5sum.txt` 仍是旧值，casper 校验失败/安装器误判。
- **修复**：`build-iso.sh` 第 7、9 步：`filesystem.size` 用 `du -sx --block-size=1 <rootfs>` 重算；`md5sum.txt` 重算 `filesystem.squashfs`、`filesystem.size`、`isolinux/txt.cfg`、`boot/grub/grub.cfg`、`boot/grub/loopback.cfg` 五条，并 `grep -v filesystem_squashfs.gpg` 删掉 `.gpg` 行。

### A5. 串口 `console=ttyS0` 插错位置不生效

- **现象**：内核参数是 `quiet splash ... ---`，`---` 之后的参数会被当作 init 参数；把 `console=ttyS0` 追加到行尾（`---` 之后）串口毫无输出。
- **修复**：`x64/trim/trim-rootfs.sh` C 段把 `console=ttyS0,115200n8` 插在 `quiet splash` / `quiet ---` / `rescue/enable=true ---` 的 `---` **之前**，覆盖 `isolinux/txt.cfg`、`isolinux/rqtxt.cfg`、`boot/grub/grub.cfg`、`boot/grub/loopback.cfg`。

### A6. `pkill -f` 误杀同机其他 qemu

- **现象**：`pkill -f noi-linux-x64-trim.iso` 会杀掉任何 cmdline 含该串的进程；同机跑着别的虚拟机时造成事故。
- **修复**：`x64/run.sh` / `x64/stop.sh` 只认**自己 pidfile 里记录的 pid**，并校验 `/proc/<pid>/cmdline` 命中 `qemu-system-x86_64` / `websockify` / `serve-novnc.mjs` 才 kill；对不上就打印「不是我们的进程，不动它」。全程不使用 `pkill -f`。

### A7. 不复制大文件

- **现象**：直接 `cp` 整个工作区会把 3.6G ISO、8G rootfs、2.1G 裁剪 ISO、600M ext2、`node_modules`、`build` 全塞进 git。
- **修复**：仓库只收脚本与文档；ISO/rootfs/ext2/noVNC/`node_modules`/`build` 一律由脚本在用户机器上生成或下载（见 `.gitignore`）。

## 模式 B（WebVM / CheerpX，i386）

### B1. `docker export` 出来的文件全是 600 权限 → 浏览器里 bash 起不来

- **现象**：`docker export | tar -x` 以宿主用户身份导出，所有文件 mode 600、不可执行；浏览器里报 `libtinfo.so.6: cannot open shared object file`、`/usr/bin/id: Permission denied`。
- **修复**：`webvm/files/fixup-modes.sh` 在 root 容器里按 `file(1)` 分类：ELF 与 shebang 脚本 755、其余 644、目录 755，setuid 工具恢复 4755，`etc/shadow` 保持 640，所有权归位（`build-ext2.sh` 第 3 步自动调用）。

### B2. strip + 删 `*.o` 误伤 CRT / 链接器静态库

- **现象**：早期镜像里 `find / -name '*.o' -delete`、`find /usr/lib -name '*.a' -delete` 把 `crt1.o`、`crti.o`、`crtbeginS.o`、`libgcc.a`、`libstdc++.a` 删了，`g++` 直接无法链接。
- **修复**：`webvm/files/Dockerfile` 里**只在 `/usr/share` 与 python 目录**删文档/`*.pyc`/`*.a`，并写明 `NEVER delete *.o / *.a`；`find / -xdev -type f -size +20M -exec strip` 保留链接器所需文件。

### B3. CheerpX `HttpBytesDevice` 缺 `Last-Modified` / `ETag` 拒绝启动

- **现象**：自写静态服务器只回 `Content-Type`/`Content-Length`，镜像 URL 加载直接失败、终端永远不出现。
- **修复**：`webvm/files/serve.mjs` 对所有响应带 `Last-Modified`、强 `ETag`、`Accept-Ranges: bytes`，支持条件请求（304）与单段 Range（206），并始终下发 CheerpX 要求的三个跨域隔离头：

  ```
  Cross-Origin-Opener-Policy: same-origin
  Cross-Origin-Embedder-Policy: require-corp
  Cross-Origin-Resource-Policy: cross-origin
  ```

### B4. 静态服务路径穿越 / 坏百分号编码打挂进程

- **现象**：`GET /%zz` 触发 `decodeURIComponent` 抛异常 → Node 24 unhandled rejection 整个进程退出；`../` 可逃出根目录。
- **修复**：`webvm/files/serve.mjs` 的 `safeJoin()` 捕获解码异常返回 403，`path.normalize` + 前缀校验夹住根目录，`server` 层再兜一层 `catch` 回 500。

### B5. i386 无 `__int128`、gcc12 默认 gnu++17

- **现象**：NOI 题面代码用 `__int128` 在模式 B 编译失败；不加 `-std=gnu++14` 时 gcc12 按 gnu++17 编译，个别行为与官方环境不一致。
- **修复**：镜像 `motd` 与 `examples/noi/README` 明示用 `long long` 替代，并要求显式 `-std=gnu++14`（见 [webvm/files/examples/noi/README](webvm/files/examples/noi/README)）。

### B6. `docker export` 后设备节点 / 所有权缺失

- **现象**：`/dev/null` 等设备节点是 tar 导出时按宿主用户建的，容器内不可用；`/etc/shadow` 权限不对。
- **修复**：`webvm/files/build-ext2.sh` 第 3 步在 root 容器里 `mknod` 七个标准设备节点、`chown -R 0:0` 系统目录、`chmod 640 etc/shadow`，再 `mke2fs -d` 打包，最后 `e2fsck -fn` 校验。

## WebVM 桌面（Alpine + Xorg）三坑

- **feh 崩 X**：CheerpX 下 `feh --bg-fill` 会让 X 崩溃、lightdm 会话反复重启（画面停在纯色）。
  用 `xwallpaper --zoom` 替代。
- **i3 清壁纸**：i3 启动后 root pixmap 被重置为黑；用 openbox 做 WM。
- **冷启动慢**：首次打开 `alpine.html` 要 2–3 分钟才出桌面，黑屏/控制台阶段不要急着重开；
  浏览器 IndexedDB 缓存后二次启动会快。
