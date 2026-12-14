#!/bin/sh
# covers: none
# work/ の元のブック（既定 noalt.xlsx）を work/srv.xlsx に複製し、HOME を作業のフォルダの home/ にした xcel-serve で開く。
# PID を work/srv.pid に書く。「started pid=… port=…」が出れば使える。
#   .claude/skills/verify/drawing/start.sh [noalt.xlsx|drawing.xlsx|broken.xlsx]
set -eu
W="${XCEL_VERIFY_DIR:-$HOME/.claude/tmp/xcel-drawing-verify}"
PORT=$(cat "$W/port")
if lsof -nP -iTCP:"$PORT" -sTCP:LISTEN >/dev/null 2>&1; then echo "port $PORT is in use"; exit 1; fi
cp "$W/work/${1:-noalt.xlsx}" "$W/work/srv.xlsx"
(cd "$W/work" && exec env HOME="$W/home" XCEL_PORT="$PORT" XCEL_WEB_JS="$W/snap/_build/js/release/build/web/web.js" \
  "$W/snap/_build/native/release/build/cmd/xcel-serve/xcel-serve.exe" srv.xlsx > "$W/work/serve.log" 2>&1) &
echo $! > "$W/work/srv.pid"
i=0
until grep -q open_ms "$W/work/serve.log" 2>/dev/null; do i=$((i+1)); [ $i -gt 100 ] && { echo "not started"; exit 1; }; sleep 0.1; done
[ "$(lsof -t -nP -iTCP:"$PORT" -sTCP:LISTEN)" = "$(cat "$W/work/srv.pid")" ] || { echo "port owner differs"; exit 1; }
echo "started pid=$(cat "$W/work/srv.pid") port=$PORT"
