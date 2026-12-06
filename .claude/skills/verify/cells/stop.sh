#!/usr/bin/env bash
# covers: none
# start.sh が起動した xcel-serve だけを、控えた PID で止める。作業のフォルダは消さない。
set -euo pipefail
W="${XCEL_VERIFY_DIR:-$HOME/.claude/tmp/xcel-cells-verify}"
pid="$(cat "$W/pid")"
if kill -0 "$pid" 2>/dev/null; then kill "$pid"; echo "stopped pid=$pid"; else echo "pid=$pid は動いていない"; fi
