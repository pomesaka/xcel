#!/usr/bin/env bash
# covers: none
# $XCEL_VERIFY_DIR/book.xlsx を、prepare.sh が作った snap の release の xcel-serve で $XCEL_VERIFY_DIR/port のポートに起動し、PID を $XCEL_VERIFY_DIR/pid に書く。
set -euo pipefail
W="${XCEL_VERIFY_DIR:-$HOME/.claude/tmp/xcel-cells-verify}"
P=$(cat "$W/port")
(cd "$W/snap" && exec env XCEL_PORT="$P" XCEL_TODAY=2026-12-01 ./_build/native/release/build/cmd/xcel-serve/xcel-serve.exe "$W/book.xlsx" > "$W/serve.log" 2>&1) &
echo $! > "$W/pid"
for _ in $(seq 100); do
  if rg -q open_ms "$W/serve.log"; then break; fi
  sleep 0.1
done
[ "$(lsof -t -nP -iTCP:"$P" -sTCP:LISTEN)" = "$(cat "$W/pid")" ] || { echo "ポートの持ち主が違う"; exit 1; }
echo "started pid=$(cat "$W/pid") port=$P"
