#!/usr/bin/env bash
# Start (or restart) the NOI desktop WebVM page on 127.0.0.1:8082.
# Idempotent: only kills the pid recorded in serve-desktop.pid if it is ours.
set -u
DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LOG="$DIR/serve-desktop.log"
PIDFILE="$DIR/serve-desktop.pid"

mkdir -p "$DIR/images"

if [ -f "$PIDFILE" ]; then
  OLD="$(cat "$PIDFILE" 2>/dev/null || true)"
  if [ -n "$OLD" ] && kill -0 "$OLD" 2>/dev/null && grep -q 'serve-desktop.mjs' "/proc/$OLD/cmdline" 2>/dev/null; then
    kill "$OLD" 2>/dev/null || true
    sleep 1
  fi
  rm -f "$PIDFILE"
fi

cd "$DIR" || exit 1
nohup node "$DIR/serve-desktop.mjs" >> "$LOG" 2>&1 &
echo $! > "$PIDFILE"
sleep 1
if kill -0 "$(cat "$PIDFILE")" 2>/dev/null; then
  echo "desktop page: http://127.0.0.1:8082/alpine.html (pid $(cat "$PIDFILE"), log $LOG)"
else
  echo "failed, see $LOG" >&2
  exit 1
fi
