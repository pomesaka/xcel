#!/usr/bin/env bash
# xcel-serve を実際のブックの複製で起動し、編集の口の応答の時間と、プロセスのメモリを測る。
# 値やシート名は出さず、数字だけを 1 行の JSON で出す。
#   scripts/edit-bench.sh <book.xlsx> <シートの位置(0から)> <書くセル> <挿す行(0から)> <動かす範囲> <動かす先の左上>
# 例: scripts/edit-bench.sh "$XCEL_CAPABILITY_XLSX" 0 O559 300 B10:C12 B2000
# 前提: moon build --target native --release と --target js --release を済ませてある。
# 保存（POST /api/save）は開いたファイルに書くので、ブックは一時のディレクトリに写してから開く。
# 環境変数: BENCH_PORT（既定 4997）、BENCH_REPEAT（1 つの口を測る回数、既定 10）、
#   BENCH_ROUNDS（set 100 回と行の挿入と削除 10 回ずつを 1 巡として、RSS を見る巡の数、既定 3）、
#   BENCH_COL_DELETES（最後に、同じ列（BENCH_DELETE_COL、0 から、既定 5）から BENCH_DELETE_COUNT 列（既定 1）を消すことを続ける回数。既定 0。
#   サーバーが持つ削除の控えの RSS を見る。10 回ごとの RSS と、undo を返した（控えを持った）回数を出す）
#
# 時間は curl の time_total（サーバーが返すまで）。RSS の山は、ps を約 10ms おきに読んだ値の最大で、
# 10ms より短い山は取りこぼす。
set -euo pipefail

src_book="$1"
sheet_index="$2"
at="$3"
insert_row="$4"
move_from="$5"
move_to="$6"
port="${BENCH_PORT:-4997}"
repeat="${BENCH_REPEAT:-10}"
rounds="${BENCH_ROUNDS:-3}"
root="$(cd "$(dirname "$0")/.." && pwd)"
bin="$root/_build/native/release/build/cmd/xcel-serve/xcel-serve.exe"
work="$(mktemp -d)"
book="$work/book.xlsx"
cp "$src_book" "$book"
log="$work/serve.log"
samples="$work/rss.txt"

now_ms() { perl -MTime::HiRes=time -e 'printf "%d", time*1000'; }
start_ms=$(now_ms)
XCEL_PORT="$port" XCEL_TODAY=2026-12-01 XCEL_WEB_JS="$root/_build/js/release/build/web/web.js" \
  "$bin" "$book" >"$log" 2>&1 &
pid=$!
sampler=""
cleanup() {
  if [ -n "$sampler" ]; then kill "$sampler" 2>/dev/null || true; wait "$sampler" 2>/dev/null || true; fi
  kill "$pid" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

# RSS を約 10ms おきに「時刻(ms) RSS(KB)」で書く
perl -MTime::HiRes=time,sleep -e '
  my ($pid, $out) = @ARGV;
  open(my $fh, ">", $out) or die; $fh->autoflush(1);
  while (kill 0, $pid) {
    my $rss = `ps -o rss= -p $pid`; $rss =~ s/\s//g;
    printf $fh "%d %s\n", time*1000, $rss if $rss ne "";
    sleep 0.01;
  }' "$pid" "$samples" &
sampler=$!

base="http://127.0.0.1:$port"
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
# 人の書き込みとして測る（書き手は x-xcel-client のヘッダーで決まる。人の書き込みだけが元に戻すの控えを作る）。
# 2026-12 にヘッダーで名乗る形に変えた。前は行と列の編集がヘッダー無しのエージェントの書き込みで、set と move だけが
# 本文の client で人だった。insert_row_ms、delete_row_ms、peak_rows_kb、col_deletes は、それより前の結果と比べられない
hdr=(-H "x-xcel-token: $token" -H "host: 127.0.0.1:$port" -H "content-type: application/json" -H "x-xcel-client: bench")
open_ms="$(rg -o 'open_ms=(\d+)' -r '$1' "$log" || echo null)"
recalc_ms="$(rg -o 'recalc_ms=(\d+)' -r '$1' "$log" || echo null)"
sheet="$(curl -s "${hdr[@]}" "$base/api/book" | jq -r --argjson i "$sheet_index" '.sheets[$i].name')"

rss_kb() { ps -o rss= -p "$pid" | tr -d ' '; }
# from から to（ms）の間の RSS の最大
peak_kb() { awk -v a="$1" -v b="$2" '$1 >= a && $1 <= b && $2 > m { m = $2 } END { print m + 0 }' "$samples"; }

# 失敗（200 でない返事）を数える。返事の本文は $work/reply.json に置く
fails=0
last_ms=0
post() {
  local out code t
  out="$(curl -s -o "$work/reply.json" -w '%{http_code} %{time_total}' -X POST "${hdr[@]}" --data-binary "$2" "$base$1")"
  code="${out%% *}"
  t="${out##* }"
  if [ "$code" != 200 ]; then
    fails=$((fails + 1))
    echo "失敗 $1 $code: $(jq -c '.error' "$work/reply.json" 2>/dev/null)" >&2
  fi
  last_ms=$(awk -v t="$t" 'BEGIN { printf "%.1f", t*1000 }')
}
# 数の並びを {"median", "min", "max", "n"} に
stats() { printf '%s\n' "$@" | sort -n | awk '{ v[NR] = $1 } END { printf "{\"median\": %.1f, \"min\": %.1f, \"max\": %.1f, \"n\": %d}", (NR % 2 ? v[(NR+1)/2] : (v[NR/2] + v[NR/2+1]) / 2), v[1], v[NR], NR }'; }

sleep 0.3
rss_open=$(rss_kb)
peak_open=$(peak_kb "$start_ms" "$(now_ms)")

set_body() { jq -nc --arg s "$sheet" --arg a "$at" --argjson v "$1" '{sheet: $s, cells: [{at: $a, value: $v}]}'; }
# 画面の元に戻すと同じ本文（@view.revert_body）: 前の中身を、今の中身を expect にして書く
undo_body() { jq -c --arg s "$sheet" '{sheet: $s, cells: [.written[] | {at} + .before + {expect: .after}]}' "$work/reply.json"; }
rows_body() { jq -nc --arg s "$sheet" --argjson r "$insert_row" '{sheet: $s, at: $r, count: 1}'; }

# セルの書き込みと元に戻す
set_t=(); undo_t=(); t0=$(now_ms)
for ((i = 0; i < repeat; i++)); do
  post /api/set "$(set_body $((i + 1)))"; set_t+=("$last_ms")
  post /api/set "$(undo_body)"; undo_t+=("$last_ms")
done
peak_set=$(peak_kb "$t0" "$(now_ms)")

# 行の挿入と、元に戻す（同じ行の削除）
ins_t=(); del_t=(); t0=$(now_ms)
for ((i = 0; i < repeat; i++)); do
  post /api/rows/insert "$(rows_body)"; ins_t+=("$last_ms")
  post /api/rows/delete "$(rows_body)"; del_t+=("$last_ms")
done
peak_rows=$(peak_kb "$t0" "$(now_ms)")

# 範囲の移動と、元に戻す（返事の undo を送る）
move_t=(); unmove_t=(); t0=$(now_ms)
for ((i = 0; i < repeat; i++)); do
  post /api/move "$(jq -nc --arg s "$sheet" --arg f "$move_from" --arg t "$move_to" '{sheet: $s, from: $f, to: $t}')"; move_t+=("$last_ms")
  post /api/move "$(jq -c '.undo' "$work/reply.json")"; unmove_t+=("$last_ms")
done
peak_move=$(peak_kb "$t0" "$(now_ms)")

# 保存
save_t=(); t0=$(now_ms)
for ((i = 0; i < 3; i++)); do
  post /api/save '{}'; save_t+=("$last_ms")
done
peak_save=$(peak_kb "$t0" "$(now_ms)")

# 編集を重ねたときの RSS: 1 巡は set 100 回、行の挿入 10 回、同じ行の削除 10 回
rss_rounds=("$(rss_kb)")
for ((k = 0; k < rounds; k++)); do
  for ((i = 0; i < 100; i++)); do post /api/set "$(set_body "$i")"; done
  for ((i = 0; i < 10; i++)); do post /api/rows/insert "$(rows_body)"; done
  for ((i = 0; i < 10; i++)); do post /api/rows/delete "$(rows_body)"; done
  rss_rounds+=("$(rss_kb)")
done

# 同じ列を消し続ける（削除の控えが溜まる）
col_deletes="${BENCH_COL_DELETES:-0}"
delete_col="${BENCH_DELETE_COL:-5}"
delete_count="${BENCH_DELETE_COUNT:-1}"
rss_deletes=("$(rss_kb)"); del_col_t=(); undoable=0
for ((i = 0; i < col_deletes; i++)); do
  post /api/cols/delete "$(jq -nc --arg s "$sheet" --argjson c "$delete_col" --argjson n "$delete_count" '{sheet: $s, at: $c, count: $n}')"; del_col_t+=("$last_ms")
  if [ "$(jq -r '.undo != null' "$work/reply.json")" = true ]; then undoable=$((undoable + 1)); fi
  if (((i + 1) % 10 == 0)); then rss_deletes+=("$(rss_kb)"); fi
done
col_json=null
if ((col_deletes > 0)); then
  col_json="{\"n\": $col_deletes, \"undoable\": $undoable, \"delete_col_ms\": $(stats "${del_col_t[@]}"), \"rss_kb\": [$(IFS=,; echo "${rss_deletes[*]}")]}"
fi

printf '{"open_ms": %s, "recalc_ms": %s, "ready_ms": %d, "rss_open_kb": %s, "peak_open_kb": %s, "set_ms": %s, "undo_ms": %s, "peak_set_kb": %s, "insert_row_ms": %s, "delete_row_ms": %s, "peak_rows_kb": %s, "move_ms": %s, "unmove_ms": %s, "peak_move_kb": %s, "save_ms": %s, "peak_save_kb": %s, "rss_rounds_kb": [%s], "col_deletes": %s, "fails": %d}\n' \
  "$open_ms" "$recalc_ms" $((ready_ms - start_ms)) "$rss_open" "$peak_open" \
  "$(stats "${set_t[@]}")" "$(stats "${undo_t[@]}")" "$peak_set" \
  "$(stats "${ins_t[@]}")" "$(stats "${del_t[@]}")" "$peak_rows" \
  "$(stats "${move_t[@]}")" "$(stats "${unmove_t[@]}")" "$peak_move" \
  "$(stats "${save_t[@]}")" "$peak_save" \
  "$(IFS=,; echo "${rss_rounds[*]}")" "$col_json" "$fails"
