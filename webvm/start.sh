#!/usr/bin/env bash
# Start (or restart) the local WebVM static server on 127.0.0.1:8081.
# Never kills a process that is not our serve.mjs: the pidfile may be stale
# (pid reuse) and port 8081 may be held by something unrelated.
# Usage: bash start.sh
set -u

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"   # <repo>/webvm
WORK="$HERE/run"
LOG="$WORK/serve.log"
PIDFILE="$WORK/serve.pid"

mkdir -p "$WORK"

log() { echo "[$(date +%H:%M:%S)] $*" | tee -a "$LOG"; }

# True only if $1 is a live process whose cmdline contains serve.mjs
is_ours() {
	local pid="$1"
	[ -n "$pid" ] || return 1
	kill -0 "$pid" 2>/dev/null || return 1
	[ -r "/proc/$pid/cmdline" ] || return 1
	grep -q "serve\.mjs" "/proc/$pid/cmdline" 2>/dev/null
}

# Stop a previous instance of ours, if any.
if [ -f "$PIDFILE" ]; then
	OLD="$(cat "$PIDFILE" 2>/dev/null || true)"
	if is_ours "$OLD"; then
		log "stopping old serve.mjs pid=$OLD"
		kill "$OLD" 2>/dev/null || true
		for _ in 1 2 3 4 5 6 7 8 9 10; do
			kill -0 "$OLD" 2>/dev/null || break
			sleep 0.5
		done
		kill -0 "$OLD" 2>/dev/null && kill -9 "$OLD" 2>/dev/null || true
	else
		log "pidfile pid ${OLD:-<empty>} is not our serve.mjs, leaving it alone"
	fi
	rm -f "$PIDFILE"
fi

# Clear a stray listener on 8081 only when it really is our server.
if command -v ss >/dev/null 2>&1; then
	STRAY="$(ss -ltnp 2>/dev/null | awk '/127\.0\.0\.1:8081/ {print $NF}' | grep -o 'pid=[0-9]*' | cut -d= -f2 | head -1 || true)"
	if [ -n "$STRAY" ] && [ "$STRAY" != "$$" ] && is_ours "$STRAY"; then
		kill "$STRAY" 2>/dev/null || true
		sleep 1
	elif [ -n "$STRAY" ]; then
		log "port 8081 held by pid $STRAY (not serve.mjs) -- refusing to kill it"
	fi
fi

[ -d "$HERE/webvm/build" ] || { echo "webvm/build missing -- run: bash $HERE/setup.sh" >&2; exit 1; }
[ -f "$HERE/../images/noi-linux.ext2" ] || echo "WARN: images/noi-linux.ext2 missing (run setup.sh) -- page will fail to boot" >&2

cd "$HERE" || exit 1
nohup node "$HERE/serve.mjs" >>"$LOG" 2>&1 &
NEWPID=$!
echo "$NEWPID" > "$PIDFILE"

sleep 1
if kill -0 "$NEWPID" 2>/dev/null && is_ours "$NEWPID"; then
	log "webvm serve started: http://127.0.0.1:8081 (pid $NEWPID, log $LOG)"
else
	log "webvm serve FAILED to start, see $LOG"
	exit 1
fi
