#!/usr/bin/env bash
# Start (or restart) the local NOI Linux 2.0 x64 KVM + noVNC stack on 127.0.0.1.
# Ports: 5901 (VNC), 6080 (noVNC HTTP), 6081 (websockify WS).
# Idempotent: only ever kills processes recorded in our own pidfiles AND whose
# /proc/<pid>/cmdline still matches the expected program (never pkill -f).
# Usage: bash run.sh
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="${NOI_WORK:-$HERE/work}"
LOG="$WORK/run.log"
ISO="$HERE/noi-linux-x64-trim.iso"
SHARE="$HERE/hostshare"
EVID="$HERE/evidence"
QEMU_PIDFILE="$WORK/qemu-x64.pid"
WS_PIDFILE="$WORK/websockify.pid"
WEB_PIDFILE="$WORK/serve-novnc.pid"
NOVNC_URL_HINT='serve-novnc.mjs'

mkdir -p "$WORK" "$EVID" "$SHARE"
: > "$LOG"

log() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$LOG"; }
die() { log "ERROR: $*"; exit 1; }

is_ours() { # pid  cmdline-pattern
	local pid="$1" pat="$2"
	[ -n "$pid" ] || return 1
	kill -0 "$pid" 2>/dev/null || return 1
	[ -r "/proc/$pid/cmdline" ] || return 1
	grep -q "$pat" "/proc/$pid/cmdline" 2>/dev/null
}

# --- stop previous instances (ours only, verified via /proc/<pid>/cmdline) ---
for spec in "$QEMU_PIDFILE:qemu-system-x86_64" "$WS_PIDFILE:websockify" "$WEB_PIDFILE:serve-novnc.mjs"; do
	pidfile="${spec%%:*}"; pat="${spec##*:}"
	if [ -f "$pidfile" ]; then
		OLD="$(cat "$pidfile" 2>/dev/null || true)"
		if is_ours "$OLD" "$pat"; then
			log "stopping old $pat pid=$OLD"
			kill "$OLD" 2>/dev/null || true
			for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$OLD" 2>/dev/null || break; sleep 0.5; done
			kill -9 "$OLD" 2>/dev/null || true
		elif [ -n "$OLD" ]; then
			log "pidfile pid $OLD is not our $pat, leaving it alone"
		fi
		rm -f "$pidfile"
	fi
done

# --- 0. prerequisites ---
command -v qemu-system-x86_64 >/dev/null 2>&1 || die "qemu-system-x86_64 not found (apt install qemu-system-x86)"
command -v websockify >/dev/null 2>&1 || die "websockify not found (apt install websockify / pip3 install websockify)"
command -v node >/dev/null 2>&1 || die "node not found"
[ -r /dev/kvm ] || log "WARN: /dev/kvm not accessible, qemu will fall back to TCG (slow)"
[ -f "$ISO" ] || die "ISO not found: $ISO  (run: sudo bash $HERE/build-iso.sh)"
[ -d "$HERE/novnc/noVNC" ] || die "noVNC not found: $HERE/novnc/noVNC (run: bash $HERE/get-novnc.sh)"

# --- 1. qemu KVM + VNC + serial + 9p ---
log "starting qemu (KVM, VNC 127.0.0.1:5901, serial -> evidence/x64-serial.log)"
qemu-system-x86_64 \
	-enable-kvm \
	-cpu host \
	-m 4096 \
	-smp 4 \
	-drive file="$ISO",media=cdrom,readonly=on \
	-boot d \
	-vnc 127.0.0.1:1 \
	-display none \
	-serial file:"$EVID/x64-serial.log" \
	-netdev user,id=net0 -device virtio-net-pci,netdev=net0 \
	-fsdev local,id=share0,path="$SHARE",security_model=mapped \
	-device virtio-9p-pci,fsdev=share0,mount_tag=hostshare \
	-daemonize \
	-pidfile "$QEMU_PIDFILE" \
	>>"$LOG" 2>&1
QRC=$?
[ $QRC -eq 0 ] || die "qemu failed exit=$QRC (see $LOG)"
log "qemu started pid=$(cat "$QEMU_PIDFILE" 2>/dev/null || echo '?')"

# --- 2. websockify 6081 -> VNC 5901 ---
log "starting websockify 127.0.0.1:6081 -> 127.0.0.1:5901"
websockify 127.0.0.1:6081 127.0.0.1:5901 >>"$LOG" 2>&1 &
echo $! > "$WS_PIDFILE"
log "websockify pid=$(cat "$WS_PIDFILE")"

# --- 3. noVNC HTTP 6080 ---
log "starting serve-novnc.mjs on 127.0.0.1:6080"
node "$HERE/serve-novnc.mjs" >>"$LOG" 2>&1 &
echo $! > "$WEB_PIDFILE"
log "serve-novnc pid=$(cat "$WEB_PIDFILE")"

sleep 2
if is_ours "$(cat "$WEB_PIDFILE" 2>/dev/null || true)" "$NOVNC_URL_HINT"; then
	log "done. Open http://127.0.0.1:6080/ in a browser."
else
	die "serve-novnc.mjs failed to start, see $LOG"
fi
