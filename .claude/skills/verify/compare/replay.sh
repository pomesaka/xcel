#!/bin/bash
# covers: src/xlsx/lines.mbt, src/xlsx/moves.mbt, src/xlsx/write.mbt, src/xlsx/sort.mbt, cmd/xcel-serve/*.mbt
# 使い方: XCEL_COMPARE_DIR=<置き場> replay.sh <版> <ポート>  → SKILL.md の「行の編集の保存で、開いたときの結合とオートフィルターを確かめる」の道を流し、結果を 1 行ずつ出す
D=${XCEL_COMPARE_DIR:?XCEL_COMPARE_DIR に置き場を渡す}
here=$(cd "$(dirname "$0")" && pwd)
v=$1; port=$2
W="$D/replay-$v"; rm -rf "$W"; mkdir -p "$W"
python3 -I "$here/../make_replay_book.py" "$W" > /dev/null
python3 -I "$here/../make_sort_books.py" "$W" > /dev/null
xcel="$D/$v/_build/native/release/build/cmd/xcel/xcel.exe"
X="env HOME=$D/home-$v XCEL_PORT=$port $xcel"
run() { # name book cmds...
  local name=$1 src=$2; shift 2
  cp "$W/$src" "$W/$name.xlsx"
  pid=$("$here/serve.sh" "$v" "$port" "$W" "$name.xlsx")
  # 起こせなかった（port busy、died、timeout）ときは、ほかのプロセスを止めないよう、PID の形でないものを kill に渡さない
  [[ "$pid" =~ ^[1-9][0-9]*$ ]] || { echo "$name: サーバーを起こせない: $pid"; exit 1; }
  while [ $# -gt 0 ]; do eval "$X $1 $W/$name.xlsx $2" > /dev/null 2>"$W/err" || echo "$name: cmd failed: $1 $2 $(head -c 200 "$W/err")"; shift 2; done
  $X save "$W/$name.xlsx" > /dev/null 2>"$W/err" || echo "$name: save failed $(head -c 200 "$W/err")"
  kill "$pid"
  for _ in $(seq 1 50); do lsof -t -nP -iTCP:"$port" -sTCP:LISTEN > /dev/null || break; sleep 0.1; done
  "$here/mask_log.sh" "$W/serve-$port.log"
  ok=$(unzip -p "$W/$name.xlsx" xl/worksheets/sheet1.xml | python3 -I -c 'import sys,xml.dom.minidom as m; m.parseString(sys.stdin.buffer.read()); print("ok")' 2>&1 | tail -1)
  parts=$(unzip -p "$W/$name.xlsx" xl/worksheets/sheet1.xml | rg -o '<mergeCells.*?</mergeCells>|<autoFilter[^>]*/>|<autoFilter.*?</autoFilter>|<sortState.*?</sortState>' | tr '\n' ' ')
  rd=$(env HOME="$D/home-$v" "$xcel" read "$W/$name.xlsx" --sheet S | jq -c '{merged, filter, n: (.cells|length)}')
  echo "$name xml=$ok $parts read=$rd"
}
run moved merge.xlsx move "--sheet S B3:C4 E10" insert-cells "--sheet S B4 --shift down"
run unmerged merge.xlsx unmerge "--sheet S B3:C4" insert-cells "--sheet S B4 --shift down"
run cleared filter.xlsx filter "--sheet S --clear" insert-cells "--sheet S B4 --shift down"
run sorted_clear sorted.xlsx filter "--sheet S --clear" insert-rows "--sheet S 1"
run sorted_ins sorted.xlsx insert-rows "--sheet S 1"
run cond filter.xlsx filter "--sheet S '{\"range\":\"A1:D9\",\"columns\":[{\"col\":\"C\",\"custom\":{\"all\":false,\"conds\":[{\"op\":\"greaterThanOrEqual\",\"value\":\"50\"}]}}]}'" insert-rows "--sheet S 1"
run sorted2_delcol sorted2.xlsx delete-cols "--sheet S A"
run both_k5 both.xlsx insert-cells "--sheet S K5 --shift down"
run table_ins table.xlsx insert-rows "--sheet S 1"
run table2_ins table2.xlsx insert-rows "--sheet S 1"
run wide_ins wide.xlsx insert-rows "--sheet S 1"
