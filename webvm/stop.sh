#!/usr/bin/env bash
# Stop the WebVM server started by start.sh (only our serve.mjs).
# Usage: bash stop.sh
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # <repo>/webvm
PIDFILE="$HERE/run/serve.pid"

is_ours() {
	local pid="$1"
	[ -n "$pid" ] || return 1
	kill -0 "$pid" 2>/dev/null || return 1
	[ -r "/proc/$pid/cmdline" ] || return 1
	grep -q "serve\.mjs" "/proc/$pid/cmdline" 2>/dev/null
}

if [ -f "$PIDFILE" ]; then
	OLD="$(cat "$PIDFILE" 2>/dev/null || true)"
	if is_ours "$OLD"; then
		echo "stopping serve.mjs pid=$OLD"
		kill "$OLD" 2>/dev/null || true
		for _ in 1 2 3 4 5 6 7 8 9 10; do kill -0 "$OLD" 2>/dev/null || break; sleep 0.5; done
		kill -9 "$OLD" 2>/dev/null || true
	else
		echo "pidfile pid ${OLD:-<empty>} is not our serve.mjs, leaving it alone"
	fi
	rm -f "$PIDFILE"
else
	echo "no pidfile at $PIDFILE -- nothing to stop"
fi
