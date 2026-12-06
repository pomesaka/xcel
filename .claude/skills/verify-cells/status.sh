#!/usr/bin/env bash
# covers: none
# 読むだけの検査。start.sh の xcel-serve が動き、ポートを持ち、作業のフォルダの book.xlsx を開いているか。写した版も出す。
set -euo pipefail
W="${XCEL_VERIFY_DIR:-$HOME/.claude/tmp/xcel-cells-verify}"
pid="$(cat "$W/pid")"; port="$(cat "$W/port")"
kill -0 "$pid" 2>/dev/null || { echo "NG: pid=$pid が動いていない"; exit 1; }
[ "$(lsof -t -nP -iTCP:"$port" -sTCP:LISTEN)" = "$pid" ] || { echo "NG: port=$port の持ち主が pid=$pid でない"; exit 1; }
tok="$(cat "$HOME/.cache/xcel/token")"
path="$(curl -s -H "x-xcel-token: $tok" -H "host: 127.0.0.1:$port" "http://127.0.0.1:$port/api/book" | jq -r .path)"
[ "$path" = "$W/book.xlsx" ] || { echo "NG: 開いているブックが $W/book.xlsx でない"; exit 1; }
echo "OK pid=$pid port=$port snap_version=$(cat "$W/version")"
