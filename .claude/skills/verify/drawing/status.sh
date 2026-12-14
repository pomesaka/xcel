#!/bin/sh
# covers: none
# 操作してよいか。「OK pid=… port=… snap_version=…」か「NG: 理由」。
W="${XCEL_VERIFY_DIR:-$HOME/.claude/tmp/xcel-drawing-verify}"
PORT=$(cat "$W/port"); PID=$(cat "$W/work/srv.pid" 2>/dev/null)
[ -n "$PID" ] && ps -p "$PID" >/dev/null || { echo "NG: server pid ${PID:-none} is not running"; exit 1; }
[ "$(lsof -t -nP -iTCP:"$PORT" -sTCP:LISTEN)" = "$PID" ] || { echo "NG: port $PORT is not owned by $PID"; exit 1; }
code=$(curl -s -o /dev/null -w '%{http_code}' -H "x-xcel-token: $(cat "$W/home/.cache/xcel/token")" "http://127.0.0.1:$PORT/api/book")
[ "$code" = 200 ] || { echo "NG: GET /api/book is $code"; exit 1; }
echo "OK pid=$PID port=$PORT snap_version=$(cat "$W/version")"
