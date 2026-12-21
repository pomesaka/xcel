#!/usr/bin/env bash
# 編集の種類ごとに、作り物のブックを xcel-serve で開いて CLI で編集し、保存したファイルを scripts/xlsx-validate.py に通す。
# 元のブックが既に持つ誤りは --baseline で除く。ケースごとに 1 行の JSON（{"case", "errors", ...}）を出す。
#   scripts/save-validate.sh                    # 作り物のブックで全部のケース
#   scripts/save-validate.sh --book <book.xlsx> # 実際のブックの複製を、値、式、行、移動、書式で編集して確かめる
# release のバイナリは始めにビルドし直す（古いバイナリだと、新しいコマンドが無いと言って落ちる）。XSD は scripts/fetch-ecma-xsd.sh が取る（初回だけネットが要る）。
# 環境変数: XCEL_CHECK_PORT（既定は空いているポート）、XCEL_CHECK_KEEP（保存したブックを写して残すフォルダ。誤りを調べるときに使う）
# 誤りが 1 件でもあるか、編集のコマンドが失敗すれば終了コード 1。
set -euo pipefail

root="$(cd "$(dirname "$0")/.." && pwd)"
bin="$root/_build/native/release/build"
serve="$bin/cmd/xcel-serve/xcel-serve.exe"
cli="$bin/cmd/xcel/xcel.exe"
(cd "$root" && moon build --target native --release >/dev/null)
verify="$root/.claude/skills/verify"
# 既定は空いているポート。決めた番号だと、ほかのセッションの検査や開いたままのサーバーと重なり、そちらの返事を読む
port="${XCEL_CHECK_PORT:-$(python3 -I -c 'import socket; s=socket.socket(); s.bind(("127.0.0.1",0)); print(s.getsockname()[1])')}"
work="$(mktemp -d)"
pid=""
cleanup() {
  if [ -n "$pid" ]; then kill "$pid" 2>/dev/null || true; wait "$pid" 2>/dev/null || true; fi
  rm -rf "$work"
}
trap cleanup EXIT

failed=0
book=""

# 編集のコマンドを打つ。失敗は数え、標準エラーに出す（返事の本文には値が入るので、出さない）
x() {
  if ! XCEL_PORT="$port" "$cli" "$1" "$book" "${@:2}" >"$work/err" 2>&1; then
    # 返事の本文は値とシートの名前を含むので、理由の欄だけを出す
    echo "失敗: xcel $1: $(jq -c '{error, skipped: [.skipped[]? | {at, why}]}' "$work/err" 2>/dev/null || echo 'JSON でない返事')" >&2
    failed=1
  fi
}

start() {
  XCEL_PORT="$port" XCEL_TODAY=2026-12-01 "$serve" "$book" >"$work/serve.log" 2>&1 &
  pid=$!
  until curl -s -o /dev/null "http://127.0.0.1:$port/api/book"; do
    if ! kill -0 "$pid" 2>/dev/null; then
      echo "xcel-serve が起動しなかった:" >&2
      cat "$work/serve.log" >&2
      exit 1
    fi
    sleep 0.05
  done
}

stop() {
  kill "$pid" 2>/dev/null || true
  wait "$pid" 2>/dev/null || true
  pid=""
}

# run <ケースの名前> <元のブック> : 元を写して開き、case_<名前> の編集の後に保存して確かめる
run() {
  local name="$1" orig="$2"
  book="$work/$name.xlsx"
  cp "$orig" "$book"
  start
  "case_$1"
  local before="$failed"
  failed=0
  x save
  local saved="$failed"
  failed=$((before | saved))
  stop
  if [ "$saved" != 0 ]; then
    jq -nc --arg c "$name" '{case: $c, errors: [{part: "(save)", message: "保存できなかった"}]}'
    return
  fi
  local out
  if ! out="$(python3 -I "$root/scripts/xlsx-validate.py" --baseline "$orig" "$book")"; then
    failed=1
  fi
  if [ -n "${XCEL_CHECK_KEEP:-}" ]; then
    mkdir -p "$XCEL_CHECK_KEEP"
    cp "$book" "$XCEL_CHECK_KEEP/"
  fi
  echo "$out" | jq -c --arg c "$name" '{case: $c, errors, known_errors, warnings: (.warnings | length)}'
}

# 作り物のブック（共有文字列、表示の形式、metadata、規則、結合を持つ）
case_value() {
  x set --sheet A G10 42
  x set --sheet A H10 'new text'
  x set --sheet A A2 alpha        # 共有文字列にある文字
  x set --sheet A I10 2026/12/5   # 日付は表示の形式の xf を足す
  x set --sheet A J10 TRUE
  x set --sheet A B2 ''           # 消す
  x set --sheet B C1 '#N/A'
}
case_formula() {
  x set --sheet A G11 '=B1+B2'
  x set --sheet A C1 '=B1*3'       # 既にある式を書き換える
  x set --sheet A H11 '="a"&A2'    # 文字の結果
  x set --sheet B C2 '=A!C3/0'    # エラーの結果
  x set --sheet A C3 5             # 式を値にする
}
case_spill() {
  x set --sheet A K1 '=SEQUENCE(3,2)'   # metadata の既にあるブックで、新しくこぼれる式
  x set --sheet A D1 '=SEQUENCE(4)'     # こぼれる範囲を広げる
  x set --sheet B E1 '=SORT(A!B1:B3)'
}
case_spill_nometa() {
  x set --sheet S A30 '=SEQUENCE(3)'    # metadata の無いブックで、こぼれる式
}
case_format() {
  x format --sheet A A1:B3 --bold --fill '#FFFF00' --align right
  x format --sheet A C1 --num-fmt '0.000'
  x format --sheet A G20:H21 --fill '#123456'   # 空のセル
  x format --sheet A B1 --num-fmt '0.0%'        # 既にある numFmt
  x format --sheet A A1 --fill none --no-bold
  x format --sheet A B2:C4 --border all
  x format --sheet A A6:C8 --border outside --line medium
  x format --sheet A B3 --border none
  x format --sheet A A1:C2 --valign center     # 縦の揃え
  x format --sheet A A2 --valign bottom         # 既定に戻す（vertical を消す）
  x format --sheet A D1:D2 --color '#0563C1' --underline   # 元の <font> を写して <color> と <u> を足す
  x format --sheet A D2 --color none --no-underline         # 外す
}
# 書式の部品（numFmts、fonts、fills、borders）の無い styles.xml に、それぞれを足す
case_format_bare() {
  x format --sheet S A1:B2 --bold --fill '#FFFF00' --num-fmt '0.000' --border all
  x format --sheet S A1 --valign top
  x format --sheet S B2 --color '#0563C1' --underline   # fonts の無い styles.xml に font_xml で足す
}
case_format_styled() {
  x format F3:G3 --num-fmt 0.00
  x format E3 --bold --fill '#FFFF00' --align right
  x format H1:H2 --fill '#123456'
  x format E3:G4 --border outside --line medium
  x set B11 2026/12/5
}
# xcel fix で値と書式（表示の形式、太線を細く）を 1 つの版で直す
case_fix() {
  x set --sheet A G30 "'1,234"
  x set --sheet A G31 "' x "
  x set --sheet A G32 12345
  x format --sheet A A6:C8 --border outside --line medium
  x fix --sheet A --rule number-as-text,padding-spaces,missing-thousands-separator,heavy-borders,italic-or-underline
}
case_rows_cols() {
  x insert-rows --sheet S1 1
  x delete-rows --sheet S1 3
  x insert-cols --sheet S1 C 2
  x delete-cols --sheet S1 B
  x insert-rows --sheet S2 2 3
}
case_cells() {
  x insert-cells --sheet S1 B2:C3 --shift down
  x delete-cells --sheet S1 B5 --shift left
  x insert-cells --sheet S2 A1:A2 --shift right
  x delete-cells --sheet S2 B1:B3 --shift up
}
case_rows_full() {
  x insert-rows --sheet A 2         # 結合、規則、こぼれる式の上
  x delete-rows --sheet A 5
  x insert-cols --sheet A B
  x delete-cols --sheet A C
}
case_shared() {
  x set --sheet A B6 'over'          # 共有の式の組のセルを値で上書きしてから
  x insert-cols --sheet A A           # 組を動かす
  x insert-rows --sheet A 1
}
case_move() {
  x move --sheet S A1:A4 J1
  x move --sheet S --to-sheet T B1:C1 D1
  x move --sheet S K10 G1
}
case_sort() {
  x sort --sheet S A1:E9 --key E,B:desc --header   # 範囲の中の式（同じ行、1 つ上の行）が行と一緒にずれる
  x hide-rows --sheet S 5
  x sort --sheet S A2:E9 --key B
}
case_sheets() {
  x add-sheet New
  x rename-sheet '空白 入り' 'Sp 2'
  x delete-sheet Data
  x set --sheet New A1 '=Calc!A1'
  x move-sheet New 1                # 足したシートを先頭へ（workbook.xml の <sheet> の並びと activeTab）
}
case_sheets_full() {
  x add-sheet C
  x move-sheet B 1                  # localSheetId の名前の定義を持つシートを先頭へ（localSheetId を付け替える）
  x move-sheet C 2                  # 足したシートを間へ
  x rename-sheet A Z
  x delete-sheet B                  # localSheetId の名前の定義を持つシート
}
case_rules() {
  x set-validation --sheet A '{"ranges":["H1:H3"],"type":"list","source":"\"x,y\""}'
  x set-validation --sheet A --index 0 '{"ranges":["E1:E4"],"type":"whole","operator":"greaterThan","formulas":["0"]}'
  x set-cf --sheet A '{"ranges":["C1:C3"],"type":"expression","formula":"C1>1","format":{"fill":"#FF0000","bold":true}}'
  x set-cf --sheet A --priority 1 '{"ranges":["B1:B3"],"type":"cell_is","operator":"lessThan","formulas":["1"],"dxf":0}'
  x set-validation --sheet B '{"ranges":["A5"],"type":"custom","formula":"A5>0"}'
  x set-cf --sheet B '{"ranges":["A1:B1"],"type":"duplicate_values","format":{"font_color":"#0000FF"}}'
}
case_rules_delete() {
  x delete-validation --sheet Calc --index 0
  x delete-cf --sheet Calc --priority 1
}
case_merge() {
  x merge --sheet S G2:H4
  x unmerge --sheet S B8:F9
  x merge --sheet N D10:E11         # mergeCells の無いシート（後ろに autoFilter などがある）
}
case_merge_full() {
  x unmerge --sheet A F1:G2
  x merge --sheet A H5:I6
}
case_size() {
  x col-width --sheet S1 B:C 15
  x col-width --sheet S1 F 8.5
  x col-width --sheet S1 A default
  x row-height --sheet S1 1 25
  x row-height --sheet S1 10 40
  x row-height --sheet S1 3:5 18
}
case_size_full() {
  x col-width --sheet A A:C 20
  x row-height --sheet A 2 30
  x col-width --sheet B D 5
}
case_hidden() {
  x hide-cols --sheet S1 B:C
  x hide-cols --sheet S1 H
  x hide-rows --sheet S1 3:5
  x hide-rows --sheet S1 40
  x show-rows --sheet S1 4
}
case_hidden_full() {
  x hide-rows --sheet A 2
  x hide-cols --sheet B D
}
case_filter() {
  x filter --sheet N '{"range":"A1:C4","columns":[{"col":"A","values":["1","<&>"]},{"col":"B","custom":{"all":true,"conds":[{"op":"greaterThan","value":"0"},{"op":"lessThan","value":"9"}]}}]}'
}
case_filter_clear() {
  x filter --sheet N --clear
}
# 固定は見出しの行と列。A は空の sheetView を持ち、B は sheetViews を持たない（差し込む）
case_freeze_rows() {
  x freeze --sheet A 1
}
case_freeze_cols() {
  x freeze --sheet B 0 1
}
case_freeze_both() {
  x freeze --sheet A 1 1
}
# 元は A の上 2 行と左 1 列を固定したブック（with_pane）
case_freeze_clear() {
  x freeze --sheet A --clear
}
# 元は A を分割したブック（with_pane）。分割を固定で置き換える
case_freeze_split() {
  x freeze --sheet A 2
}
# 元は 2 行 1 列を固定したブック（with_pane）。固定した行を全部消すと、行の固定が外れて列だけが残る
case_freeze_delete() {
  x delete-rows --sheet A 1 2
}
case_placed() {
  x insert-rows --sheet P 4 2        # 表の中（伸びる）、メモ D4 と図の上
  x delete-rows --sheet P 7          # 表のデータの行
  x insert-cols --sheet P A          # 表、メモ、図が右へ
  x delete-rows --sheet P 6          # メモ（E6）の行。メモと VML の箱を消す
  x insert-cols --sheet P C          # 表 B:C の中。表の列 Column1 が入り、見出しに名前を書く
  x set --sheet P B2 'Qty & q'       # 表の見出し。tableColumn の name を書き直す
  x delete-cols --sheet P D          # 表の列 d を消す
}
# autoFilter も mergeCells も規則も無いシートに、1 回の保存で全部を足す（同じ位置に足すので、積む順が CT_Worksheet の順に合うか）
case_add_children() {
  x merge --sheet S1 F1:G2
  x filter --sheet S1 '{"range":"A1:D20","columns":[{"col":"B","values":[],"blank":true}]}'
  x set-cf --sheet S1 '{"ranges":["B1:B3"],"type":"expression","formula":"B1>1","format":{"bold":true}}'
  x set-validation --sheet S1 '{"ranges":["C1:C3"],"type":"whole","operator":"greaterThan","formulas":["0"]}'
}

# xcel new で作ったブックに、値、文字、式、書式、シートの追加を書く
case_new() {
  x set --sheet 表 A1 'name'
  x set --sheet 表 B1 42
  x set --sheet 表 C1 '=B1*2'
  x set --sheet メモ A1 2026/12/5
  x format --sheet 表 A1:C1 --bold --fill '#FFFF00' --border all
  x add-sheet 追加
}

# bare_styles <元> <先> : styles.xml を cellXfs（既定の 1 つ）と cellStyles だけにし、セルの s を外した複製を作る
bare_styles() {
  python3 -I - "$1" "$2" <<'PY'
import re, sys, zipfile
src, dst = sys.argv[1], sys.argv[2]
ns = "http://schemas.openxmlformats.org/spreadsheetml/2006/main"
styles = (f'<?xml version="1.0" encoding="UTF-8" standalone="yes"?>\n<styleSheet xmlns="{ns}">'
          '<cellXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellXfs>'
          '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles></styleSheet>')
with zipfile.ZipFile(src) as zin, zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED) as zout:
    for info in zin.infolist():
        data = zin.read(info.filename)
        if info.filename == "xl/styles.xml":
            data = styles.encode()
        elif info.filename.startswith("xl/worksheets/"):
            data = re.sub(rb' s="[0-9]+"', b"", data)
        zout.writestr(info, data)
PY
}

# with_pane <元> <先> <pane と selection の XML> : 1 つめのシートの空の sheetView に枠を入れた複製を作る
with_pane() {
  python3 -I - "$1" "$2" "$3" <<'PY'
import sys, zipfile
src, dst, pane = sys.argv[1], sys.argv[2], sys.argv[3]
empty = b'<sheetView workbookViewId="0"/>'
with zipfile.ZipFile(src) as zin, zipfile.ZipFile(dst, "w", zipfile.ZIP_DEFLATED) as zout:
    for info in zin.infolist():
        data = zin.read(info.filename)
        if info.filename == "xl/worksheets/sheet1.xml":
            assert data.count(empty) == 1, "sheet1 に空の sheetView が無い"
            data = data.replace(empty, b'<sheetView workbookViewId="0">' + pane.encode() + b'</sheetView>')
        zout.writestr(info, data)
PY
}

all_cases() {
  local b="$work/books"
  mkdir -p "$b"
  for m in cols merge move placed sheets size sort style; do
    python3 -I "$verify/make_${m}_book.py" "$b" >/dev/null
  done
  python3 -I "$root/scripts/make-check-book.py" "$b/full.xlsx"
  bare_styles "$b/sort.xlsx" "$b/bare.xlsx"
  with_pane "$b/full.xlsx" "$b/frozen.xlsx" \
    '<pane xSplit="1" ySplit="2" topLeftCell="B3" activePane="bottomRight" state="frozen"/><selection pane="topRight" activeCell="B1" sqref="B1"/><selection pane="bottomLeft" activeCell="A3" sqref="A3"/><selection pane="bottomRight" activeCell="B3" sqref="B3"/>'
  with_pane "$b/full.xlsx" "$b/split.xlsx" \
    '<pane xSplit="2400" ySplit="900" topLeftCell="C4" activePane="bottomRight"/><selection pane="topRight"/><selection pane="bottomLeft"/><selection pane="bottomRight" activeCell="C4" sqref="C4"/>'
  # xcel new が作ったままのブックは、元が無いので --baseline を付けずに確かめる
  "$cli" new "$b/new.xlsx" --sheet 表 --sheet メモ >/dev/null
  local blank
  if ! blank="$(python3 -I "$root/scripts/xlsx-validate.py" "$b/new.xlsx")"; then
    failed=1
  fi
  echo "$blank" | jq -c '{case: "new_blank", errors, warnings: (.warnings | length)}'

  # 元の形は run が写すので、make_*_book.py の .orig.xlsx は使わない
  run value "$b/full.xlsx"
  run formula "$b/full.xlsx"
  run spill "$b/full.xlsx"
  run spill_nometa "$b/styled.xlsx"
  run format "$b/full.xlsx"
  run format_styled "$b/styled.xlsx"
  run format_bare "$b/bare.xlsx"
  run fix "$b/full.xlsx"
  run rows_cols "$b/cols.xlsx"
  run cells "$b/cols.xlsx"
  run rows_full "$b/full.xlsx"
  run shared "$b/full.xlsx"
  run move "$b/move.xlsx"
  run sort "$b/sort.xlsx"
  run sheets "$b/sheets.xlsx"
  run sheets_full "$b/full.xlsx"
  run rules "$b/full.xlsx"
  run rules_delete "$b/sheets.xlsx"
  run merge "$b/merge.xlsx"
  run merge_full "$b/full.xlsx"
  run size "$b/size.xlsx"
  run size_full "$b/full.xlsx"
  run hidden "$b/size.xlsx"
  run hidden_full "$b/full.xlsx"
  run filter "$b/merge.xlsx"
  run filter_clear "$b/merge.xlsx"
  run freeze_rows "$b/full.xlsx"
  run freeze_cols "$b/full.xlsx"
  run freeze_both "$b/full.xlsx"
  run freeze_clear "$b/frozen.xlsx"
  run freeze_split "$b/split.xlsx"
  run freeze_delete "$b/frozen.xlsx"
  run placed "$b/placed.xlsx"
  run add_children "$b/size.xlsx"
  run new "$b/new.xlsx"
}

# 実際のブックで並べる範囲と鍵を選び、「シート<TAB>範囲<TAB>鍵」を出す。選べなければ何も出さない
sort_target() {
  local n
  for n in $(XCEL_PORT="$port" "$cli" sheets "$book" | jq -r '.[].name | @base64'); do
    local pick
    pick="$(XCEL_PORT="$port" "$cli" read "$book" --sheet "$(echo "$n" | base64 -d)" | jq -r '
      def col: capture("^(?<c>[A-Z]+)").c;
      def idx: explode | reduce .[] as $ch (0; . * 26 + $ch - 64);
      def letters: if . <= 26 then [. + 64] | implode else ((. - 1) / 26 | floor | letters) + ([(. - 1) % 26 + 65] | implode) end;
      def row: capture("(?<r>[0-9]+)$").r | tonumber;
      .cells as $cells |
      ([$cells[] | select(.date != null)] | group_by(.ref | col) | max_by(length) // []) as $dates |
      if ($dates | length) < 3 then empty else
        ($dates[0].ref | col) as $d |
        ([$dates[].ref | row] | min) as $r0 | ([$dates[].ref | row] | max) as $r1 |
        [$cells[] | select((.ref | row) >= $r0 and (.ref | row) <= $r1)] as $rows |
        ([$rows[].ref | col | idx] | min | letters) as $c0 |
        ([$rows[].ref | col | idx] | max | letters) as $c1 |
        ([$rows[] | select((.ref | col) != $d)] | group_by(.ref | col) | max_by(length) // [] |
          if length == 0 then "" else "," + (.[0].ref | col) end) as $second |
        "\($c0)\($r0):\($c1)\($r1)\t\($d)\($second)"
      end')"
    if [ -n "$pick" ]; then
      printf '%s\t%s\n' "$(echo "$n" | base64 -d)" "$pick"
      return
    fi
  done
}

if [ "${1:-}" = "--book" ]; then
  # 実際のブック: 最初のシートの使っている範囲の外と中を、名前を出さずに編集する
  src="$2"
  sheet() { XCEL_PORT="$port" "$cli" sheets "$book" | jq -r '.[0].name'; }
  case_real() {
    local s
    s="$(sheet)"
    # 結合の中のセルは書き込みを断られるので、使っている範囲の外の列（XA から）に書く
    x set --sheet "$s" XA1 '=1+1'
    x set --sheet "$s" XB2 'xcel check'
    x set --sheet "$s" XC3 2026/12/5
    x set --sheet "$s" XD1 '=SEQUENCE(2,2)'
    x insert-rows --sheet "$s" 3
    x delete-rows --sheet "$s" 3
    x insert-cols --sheet "$s" B
    x delete-cols --sheet "$s" B
    x format --sheet "$s" A1:B2 --bold
    x col-width --sheet "$s" A 20
    x hide-cols --sheet "$s" XZ
    x hide-rows --sheet "$s" 2
    x show-rows --sheet "$s" 2
    x hide-rows --sheet "$s" 3
    # 元のフィルターは解釈しない条件を持ちうる（当て直しは断られる）ので、外してから使っている範囲の外に置く
    x filter --sheet "$s" --clear
    x filter --sheet "$s" '{"range":"XA1:XB5","columns":[{"col":"XA","custom":{"all":false,"conds":[{"op":"equal","value":"2"}]}}]}'
    x add-sheet xcel-check
    x move-sheet xcel-check 1
    x set --sheet xcel-check A1 '=SEQUENCE(3)'
  }
  # 並べ替え: 日付のセルがいちばん多い列を第 1 の鍵（昇順）、同じ行の範囲で値のいちばん多いほかの列を第 2 の鍵にし、
  # その列の日付のある最初の行から最後の行までを、値のある列の幅で並べる。名前と値は出さない
  case_sort_real() {
    local t
    t="$(sort_target)"
    if [ -z "$t" ]; then
      echo "失敗: 日付の列が 3 つ以上のセルを持つシートが無い" >&2
      failed=1
      return
    fi
    local s range keys
    IFS=$'\t' read -r s range keys <<<"$t"
    x sort --sheet "$s" "$range" --key "$keys"
  }
  run real "$src"
  run sort_real "$src"
else
  all_cases
fi
exit "$failed"
