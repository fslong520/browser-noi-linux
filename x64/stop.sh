#!/usr/bin/env bash
# Stop the local NOI x64 stack started by run.sh. Kills ONLY processes recorded
# in our own pidfiles whose /proc/<pid>/cmdline still matches the program.
# Usage: bash stop.sh
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORK="${NOI_WORK:-$HERE/work}"
LOG="$WORK/run.log"

log() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$LOG"; }

is_ours() { # pid  cmdline-pattern
	local pid="$1" pat="$2"
	[ -n "$pid" ] || return 1
	kill -0 "$pid" 2>/dev/null || return 1
	[ -r "/proc/$pid/cmdline" ] || return 1
	grep -q "$pat" "/proc/$pid/cmdline" 2>/dev/null
}

STOPPED=0
for spec in "$WORK/serve-novnc.pid:serve-novnc.mjs" "$WORK/websockify.pid:websockify" "$WORK/qemu-x64.pid:qemu-system-x86_64"; do
	pidfile="${spec%%:*}"; pat="${spec##*:}"
	[ -f "$pidfile" ] || continue
	OLD="$(cat "$pidfile" 2>/dev/null || true)"
	if is_ours "$OLD" "$pat"; then
		log "stopping $pat pid=$OLD"
		kill "$OLD" 2>/dev/null || true
		for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$OLD" 2>/dev/null || break; sleep 0.5; done
		kill -9 "$OLD" 2>/dev/null || true
		STOPPED=$((STOPPED + 1))
	elif [ -n "$OLD" ]; then
		log "pidfile pid $OLD is not our $pat, leaving it alone"
	fi
	rm -f "$pidfile"
done
log "stopped $STOPPED process(es). Ports 5901/6080/6081 released (if we held them)."
