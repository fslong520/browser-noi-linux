# BASE_IMG is overridable with a pinned digest (see build-ext2.sh) so a rebuilt
# ext2 does not silently pick up a new base image.
ARG BASE_IMG=dockerproxy.net/i386/debian:bookworm-slim
FROM --platform=linux/386 ${BASE_IMG}
ARG DEBIAN_FRONTEND=noninteractive
# re-declared after FROM: ARGs do not survive the FROM boundary
ARG BASE_IMG

# NOI style toolchain only: no LibreOffice / browser / desktop / recommends
RUN apt-get update && apt-get install -y --no-install-recommends \
	gcc g++ gdb python3 vim make binutils libc6-dev diffutils time locales \
	&& rm -rf /var/lib/apt/lists/* /var/cache/apt/archives/* /var/cache/apt/*.bin

# LANG must exist, otherwise bash/python warn on every start
RUN sed -i 's/^# *en_US.UTF-8/en_US.UTF-8/' /etc/locale.gen \
	&& locale-gen en_US.UTF-8

# Passwords match the WebVM upstream banner ("Use 'su' to become root. The
# password is 'password'."), otherwise su always fails in the browser shell.
RUN useradd -m user -s /bin/bash && echo "user:password" | chpasswd \
	&& echo "root:password" | chpasswd

COPY --chown=user:user ./examples /home/user/examples
# motd + usage notes (NOI flags, i386 __int128 limitation)
COPY ./examples/noi/motd /etc/motd
COPY ./examples/noi/README /home/user/README
RUN chmod 644 /etc/motd /home/user/README

# Keep /etc/passwd + resolv.conf sane for WebVM
WORKDIR /home/user/
ENV HOME="/home/user" \
	TERM="xterm" \
	USER="user" \
	SHELL="/bin/bash" \
	EDITOR="vim" \
	LANG="en_US.UTF-8" \
	LC_ALL=""

# Trim: docs / man / locale catalogues (keep /usr/share/zoneinfo and compiler headers).
# NEVER delete *.o / *.a here: crt1.o, crti.o, crtbeginS.o, libgcc.a, libstdc++.a
# are required by the linker and live in /usr/lib and /usr/lib/gcc/*.
RUN rm -rf /usr/share/doc /usr/share/man /usr/share/locale/* /usr/share/lintian \
	/usr/share/linda /var/lib/apt/lists/* /var/cache/apt /var/log/*.log /tmp/* /var/tmp/* \
	&& find / -xdev -type f -size +20M -exec strip --strip-unneeded {} + 2>/dev/null; \
	rm -rf /usr/share/vim/vim*/doc /usr/share/gdb/* 2>/dev/null; \
	find /usr/share /usr/lib/python3* -name '*.pyc' -delete 2>/dev/null; \
	find /usr/share -name '*.a' -delete 2>/dev/null; true

CMD [ "/bin/bash" ]
