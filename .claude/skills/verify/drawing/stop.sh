#!/bin/sh
# covers: none
# start.sh が控えた PID だけを止める（動いていなければ何もしない）。
W="${XCEL_VERIFY_DIR:-$HOME/.claude/tmp/xcel-drawing-verify}"
PID=$(cat "$W/work/srv.pid" 2>/dev/null)
if [ -n "$PID" ] && ps -p "$PID" -o command= | grep -q xcel-serve; then kill "$PID" && echo "stopped $PID"; else echo "not running"; fi
rm -f "$W/work/srv.pid"
