#!/usr/bin/env bash
# xcel-serve を実際のブックで起動し、画面が待つ道の時間と、プロセスのメモリと CPU を測る。
# 値やシート名は出さず、数字だけを 1 行の JSON で出す。
#   scripts/serve-bench.sh <book.xlsx> [書くセル(A1 形式)]
# 前提: moon build --target native --release と --target js --release を済ませてある。
# 環境変数: BENCH_PORT（既定 4999）、BENCH_SCROLL_ROWS（スクロールで取る塊の行の数、既定 16）
set -euo pipefail

book="$1"
at="${2:-}"
port="${BENCH_PORT:-4999}"
scroll_rows="${BENCH_SCROLL_ROWS:-16}"
root="$(cd "$(dirname "$0")/.." && pwd)"
bin="$root/_build/native/release/build/cmd/xcel-serve/xcel-serve.exe"
log="$(mktemp)"

now_ms() { perl -MTime::HiRes=time -e 'printf "%d", time*1000'; }
start_ms=$(now_ms)
XCEL_PORT="$port" XCEL_TODAY=2026-12-01 XCEL_WEB_JS="$root/_build/js/release/build/web/web.js" \
  "$bin" "$book" >"$log" 2>&1 &
pid=$!
trap 'kill "$pid" 2>/dev/null || true; rm -f "$log"' EXIT

base="http://127.0.0.1:$port"

# 起動を待つ。サーバーが返事をした時点を、開き終えた時刻とする（トークンを書くのは起動の後なので、返事は 401 でもよい）
until curl -s -o /dev/null "$base/api/book"; do
  if ! kill -0 "$pid" 2>/dev/null; then
    echo "xcel-serve が起動しなかった:" >&2
    cat "$log" >&2
    exit 1
  fi
  sleep 0.05
done
ready_ms=$(now_ms)
token="$(cat "$HOME/.cache/xcel/token")"
hdr=(-H "x-xcel-token: $token" -H "host: 127.0.0.1:$port")
# 起動の行が見つからなければ null（標準出力がまだ書き出されていないとき）
open_ms="$(rg -o 'open_ms=(\d+)' -r '$1' "$log" || echo null)"
recalc_ms="$(rg -o 'recalc_ms=(\d+)' -r '$1' "$log" || echo null)"

rss_kb() { ps -o rss= -p "$pid" | tr -d ' '; }
cpu_s() { ps -o time= -p "$pid" | awk -F'[:.]' '{ printf "%.2f", $1*60 + $2 + $3/100 }'; }
# 失敗（200 でない返事）は数えて、時間と一緒に出す
fails=0
get_ms() {
  local out code t
  out="$(curl -s -o /dev/null -w '%{http_code} %{time_total}' "${hdr[@]}" "$1")"
  code="${out%% *}"
  t="${out##* }"
  if [ "$code" != 200 ]; then fails=$((fails + 1)); fi
  awk -v t="$t" 'BEGIN { printf "%.1f", t*1000 }'
}

rss_open=$(rss_kb)
cpu_open=$(cpu_s)

# 画面を開いたときの道: book、1 枚目のシートの形、左上の塊
t_book=$(get_ms "$base/api/book")
t_sheet=$(get_ms "$base/api/sheet")
t_chunk_cold=$(get_ms "$base/api/cells?r=0&c=0")
t_chunk_warm=()
for _ in 1 2 3 4 5; do t_chunk_warm+=("$(get_ms "$base/api/cells?r=0&c=0")"); done

# 下へスクロールしたときの道: 塊の行を 0 から順に、左の 2 列ぶん
# 塊ごとに、サーバーが返すまでの時間（time_total）と返したバイト数を足す
read -r t_scroll scroll_bytes scroll_fails < <(
  for ((r = 0; r < scroll_rows; r++)); do
    for c in 0 1; do
      curl -s -o /dev/null -w '%{http_code} %{time_total} %{size_download}\n' "${hdr[@]}" "$base/api/cells?r=$r&c=$c"
    done
  done | awk '{ if ($1 != 200) f++; t += $2; b += $3 } END { printf "%.1f %d %d\n", t*1000, b, f }'
)
fails=$((fails + scroll_fails))
rss_after_chunks=$(rss_kb)

# 書き込み 1 回（渡したセルに 1 を書く）
t_set=null
if [ -n "$at" ]; then
  out="$(curl -s -o /dev/null -w '%{http_code} %{time_total}' -X POST "${hdr[@]}" "$base/api/set?at=$at&v=1")"
  if [ "${out%% *}" != 200 ]; then fails=$((fails + 1)); fi
  t_set=$(awk -v t="${out##* }" 'BEGIN { printf "%.1f", t*1000 }')
fi
rss_after_set=$(rss_kb)

# 待っているときの CPU: 10 秒の間に使った CPU 時間
c0=$(cpu_s)
sleep 10
c1=$(cpu_s)
idle_cpu=$(awk -v a="$c0" -v b="$c1" 'BEGIN { printf "%.2f", b-a }')

printf '{"open_ms": %s, "recalc_ms": %s, "ready_ms": %d, "rss_open_kb": %s, "cpu_open_s": %s, "book_ms": %s, "sheet_ms": %s, "chunk_cold_ms": %s, "chunk_warm_ms": [%s], "scroll_%dx2_ms": %s, "scroll_bytes": %s, "rss_after_chunks_kb": %s, "set_ms": %s, "rss_after_set_kb": %s, "idle_cpu_10s": %s, "fails": %d}\n' \
  "$open_ms" "$recalc_ms" \
  $((ready_ms - start_ms)) "$rss_open" "$cpu_open" "$t_book" "$t_sheet" "$t_chunk_cold" \
  "$(IFS=,; echo "${t_chunk_warm[*]}")" "$scroll_rows" "$t_scroll" "$scroll_bytes" "$rss_after_chunks" "$t_set" "$rss_after_set" "$idle_cpu" "$fails"
