# NOI 风格浏览器桌面：Alpine i386 + Xorg + i3 + NOI 壁纸/工具链
# 图形栈与 WebVM 官方 alpine.html 同源（CheerpX 已验证可跑），因此不踩 Debian Xorg 的坑。
FROM --platform=linux/386 dockerproxy.net/i386/alpine:3.17

RUN echo "nameserver 8.8.8.8" > /etc/resolv.conf && \
    sed -i 's|dl-cdn.alpinelinux.org|mirrors.tuna.tsinghua.edu.cn|g' /etc/apk/repositories

RUN apk update && apk add --no-cache alpine-base openrc udev-init-scripts udev-init-scripts-openrc \
    eudev xorg-server xf86-input-libinput lightdm openbox i3wm i3status font-dejavu xrandr xev bash dbus \
    xterm rxvt-unicode xwallpaper xsetroot ncurses-terminfo ncurses-terminfo-base gcc g++ make musl-dev gdb python3 vim nano

# OpenRC 服务（与 webvm 官方 alpine 镜像一致）
RUN rc-update add bootmisc boot && rc-update add udev sysinit && rc-update add udev-trigger sysinit \
    && rc-update add udev-settle sysinit && rc-update add udev-postmount default \
    && rc-update add dbus default && rc-update add lightdm default

# 用户与自动登录
RUN adduser -D -s /bin/bash user && echo 'user:password' | chpasswd \
    && echo 'root:password' | chpasswd
RUN sed -i 's/#autologin-user=/autologin-user=user/; s/#autologin-user-timeout=0/autologin-user-timeout=0/; s/#autologin-session=/autologin-session=noi/' /etc/lightdm/lightdm.conf

# NOI 壁纸 + i3 配置 + 自检脚本
COPY noi-wallpaper.png /usr/share/backgrounds/noi-wallpaper.png
COPY noi-wallpaper-small.png /usr/share/backgrounds/noi-wallpaper-small.png
COPY test-wallpaper.png /usr/share/backgrounds/test-wallpaper.png
COPY scripts/i3-config-alpine /home/user/.config/i3/config
COPY scripts/noi-selftest.sh /usr/local/bin/noi-selftest.sh
COPY scripts/xorg.conf.alpine /etc/X11/xorg.conf
COPY scripts/noi-session /usr/local/bin/noi-session
COPY scripts/noi.desktop /usr/share/xsessions/noi.desktop
RUN chmod 755 /usr/local/bin/noi-selftest.sh /usr/local/bin/noi-session && chown -R user:user /home/user/.config

# 精简
RUN rm -rf /usr/share/man/* /usr/share/doc/* /var/cache/apk/* /tmp/* 2>/dev/null; true

WORKDIR /home/user
CMD [ "/sbin/init" ]
