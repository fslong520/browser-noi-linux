# webvm/（模式 B）文件说明

本目录只放**覆盖上游 [leaningtech/webvm](https://github.com/leaningtech/webvm) 的文件**与起停脚本；上游整包由 `setup.sh` 克隆，不入本仓。

## 文件清单

| 本仓路径 | 覆盖到上游 | 作用 |
| --- | --- | --- |
| `files/config_public_terminal.js` | `config_public_terminal.js` | 指向本地镜像 `/images/noi-linux.ext2`，`diskImageType="bytes"` |
| `files/Dockerfile` | `dockerfiles/noi_linux` | i386 Debian 12 + NOI 风格工具链（gcc/g++/gdb/python3/vim/make） |
| `files/build-ext2.sh` | `build-ext2.sh` | docker build → export → 修权限/设备节点 → mke2fs → e2fsck，产出 `images/noi-linux.ext2` |
| `files/serve.mjs` | `serve.mjs` | 静态服务：Last-Modified/ETag/Range + 三重跨域隔离头（CheerpX 必需） |
| `files/fixup-modes.sh` | `fixup-modes.sh` | 修 `docker export` 的 600 权限问题 |
| `files/examples/noi/*` | `examples/noi/` | motd、用法 README、`hello.cpp` / `hello.py` |

## 与上游的差异

1. 镜像源固定为 `dockerproxy.net/i386/debian:bookworm-slim`，并按 digest 锁定（可复现）。
2. Dockerfile 内置 `user` / `root` 口令与上游 banner 一致（`password`），保证浏览器里 `su` 可用。
3. 裁剪规则收紧为「只删文档/语言包/pyc」，**绝不删 `*.o` / `*.a`**（CRT 与链接器静态库）。
4. `serve.mjs` 补齐 CheerpX 需要的 `Last-Modified`/`ETag`/Range/COOP/COEP/CORP 头与坏编码防护。
5. `config_public_terminal.js` 指向本地 `bytes` 镜像，不依赖上游 GitHub 托管。

## 起停

```sh
bash setup.sh    # 克隆上游 + 覆盖 + npm build + 构建 ext2（需 docker）
bash start.sh    # 127.0.0.1:8081
bash stop.sh
```
