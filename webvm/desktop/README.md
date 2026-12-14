# 浏览器桌面版（WebVM / CheerpX，Alpine i386）

在纯浏览器里跑一个带壁纸和终端窗口的 NOI 风格桌面：Xorg + lightdm + openbox + xterm，
工具链 gcc/g++/python3/gdb/vim/make，壁纸用官方 NOI Linux 的 `noi_wallpaper_01`。
不需要 KVM，不占本机 CPU（除了浏览器自身的 JS/WASM 开销）。

> 截图：`../../screenshots/webvm-desktop.png`

## 构建镜像

```bash
cd webvm/desktop
docker build --platform linux/386 -t noi-alpine-desktop:latest -f Dockerfile .

docker create --name noi-aexp noi-alpine-desktop:latest sleep 600
mkdir -p rootfs && docker export noi-aexp | tar -x --no-same-owner -C rootfs
docker rm -f noi-aexp
mkdir -p rootfs/home/user/documents && chmod 777 rootfs/home/user/documents

docker run --rm -v "$PWD/rootfs":/src:ro -v "$PWD/images":/out \
  debian:bookworm-slim bash -c '
    apt-get update -qq && apt-get install -y -qq --no-install-recommends e2fsprogs &&
    mke2fs -t ext2 -r 0 -d /src /out/noi-desktop.ext2 1500M'
```

> 镜像必须 ≤ 2GB（CheerpX 上限），当前约 1.5GB。

## 接到 WebVM 前端

`webvm/config_public_alpine.js`：

```js
export const diskImageUrl = "/images/noi-desktop.ext2";
export const diskImageType = "bytes";
export const needsDisplay = true;
export const printIntro = false;
export const cmd = "/sbin/init";
export const args = [];
export const opts = { env: [...], cwd: "/home/user", uid: 0, gid: 0 };
```

```bash
cd webvm && npm run build
cd desktop && ./start-desktop.sh   # 127.0.0.1:8082/alpine.html
```

浏览器打开 `http://127.0.0.1:8082/alpine.html`，**冷启动要等 2–3 分钟**（先黑屏/控制台，
之后出现 NOI 壁纸和自检终端）。第二次打开（浏览器缓存 IndexedDB 后）会快一些。

## 坑（都踩过）

- **feh 会崩 X**：CheerpX 下 `feh --bg-fill` 触发 X 崩溃/会话反复重启，画面回到纯色。
  改用 `xwallpaper --zoom`。
- **i3 会清掉 root 壁纸**：i3 启动后壁纸变黑；换成 openbox 后壁纸/窗口装饰都正常。
- **xterm 报 `No absolute path found for shell`**：`SHELL` 环境异常时会出现；在会话脚本里
  显式 `SHELL=/bin/sh` 并用绝对路径启动终端可避开（当前会话脚本已直接跑 xterm）。
- 需要 COOP/COEP 头（`serve-desktop.mjs` 已带），否则 CheerpX 起不来。
- WebVM 会往 `/home/user/documents` 挂载 documents 设备，镜像里必须先建好该目录。
