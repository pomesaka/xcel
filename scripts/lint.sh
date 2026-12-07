#!/bin/sh
# 1 か所に寄せたものが、また散らばらないための検査。check.sh が呼ぶ。規則はここにだけ置く。
# 規則ごとに、見つけた行と、どこへ寄せるか（使う関数か型）を出す。全部の規則を見てから落ちる。テストのファイルは見ない。
# 規則を足したら、わざと 1 件入れて落ちることを確かめる（落ちない規則は何も止めない）。
# FIXME: Edits::bump が入ったら、cmd/xcel-serve で `version += 1` を Edits::bump の外に書くのを止める規則を足す
set -eu
cd "$(dirname "$0")/.."

failed=0

# rule <説明と寄せる先> <除く行の rg の型（無ければ ''）> <rg の引数…>
# rg が 1 件でも見つければ、説明と見つけた行を出し、最後に落とす。除く型は「ファイル:行:中身」の形の行に当てる。
# rg の引数に -o を渡すと、一致ごとに 1 行になり、除く型が同じ行のほかの一致まで外さない。
# rg が失敗したら（型の誤りなど）その場で落とす。失敗を「見つからない」と同じに扱うと、規則が何も止めなくなる
rule() {
  message=$1
  except=$2
  shift 2
  set +e
  found=$(rg -n --glob '*.mbt' --glob '!*_test.mbt' --glob '!*_wbtest.mbt' "$@")
  status=$?
  if [ "$status" -lt 2 ] && [ -n "$found" ] && [ -n "$except" ]; then
    found=$(printf '%s\n' "$found" | rg -v -e "$except")
    status=$?
  fi
  set -e
  if [ "$status" -ge 2 ]; then
    echo "lint.sh: rg が失敗した（${message}）" >&2
    exit 2
  fi
  if [ -n "$found" ]; then
    echo "$message:" >&2
    echo "$found" >&2
    failed=1
  fi
}

# 関数の振り分けは、仕様（src/formula/spec.mbt の FnSpec）の本体が、振り分けの値（ラベル付きの Bool か、家族ごとの enum）を
# 直に渡す。本体が関数の名前の文字列と比べると、仕様の名前と本体の文字列の 2 か所に同じ名前を書くことになり、書き損じると
# 別の関数として計算され、型検査もテストも通る。match name { "SUM" => … } の形は行の検査では拾えない。
# 除くもの:
# - LET と LAMBDA は関数でなく名前の有効範囲を作る構文で、式の木（Expr の Call）が名前を文字列で持つ間は、構文解析と
#   書き換えが名前で見分ける
# - lines.mbt の depends_on_position の ROW と COLUMN（FIXME は lines.mbt にある）
rule '関数の名前の文字列で振り分けない。仕様（spec("X", …)）の本体が Bool か enum の値を渡す（src/formula/spec.mbt の FnSpec）' \
  '^src/formula/[a-z_]+\.mbt:[0-9]+:name [!=]= "(LET|LAMBDA)"$|^src/formula/lines\.mbt:[0-9]+:name\.to_upper\(\) == "(ROW|COLUMN)"$' \
  -o -e 'name(\.to_(upper|lower)\(\))? [!=]= "[A-Za-z][A-Za-z0-9.]*"' -e '"[A-Z][A-Z0-9.]*" [!=]= name\b' -e '\bby_name\(' \
  src/formula

# 書き手は enum Writer で持ち、x-xcel-client のヘッダーから 1 回だけ決める。文字列の client を引数で回すと、
# 渡し忘れが空の文字列として通り、画面がほかの書き手の変更を光らせない。ヘッダーから決める Writer::of_header と、
# Writer の構成子 Human が持つ client だけを除く
rule '書き手を文字列の引数で回さない。cmd/xcel-serve の enum Writer を渡す' \
  '^cmd/xcel-serve/changelog\.mbt:[0-9]+:(\s*Human\(client~ : String\)|fn Writer::of_header\(client : String\?\))' \
  -e '\bclient[~?]? : String' cmd/xcel-serve

# 行と列の隠れは Calc::set_hidden だけを通す。Sheet の口を直に呼ぶと、SUBTOTAL と AGGREGATE が古い値のまま残る。
# オートフィルターも Calc::set_auto_filter だけを通す（フィルターの範囲で、隠れた行の数え方が変わる）
rule '行と列の隠れとオートフィルターは Calc::set_hidden と Calc::set_auto_filter を通す（Sheet の口を直に呼んでいる）' \
  'calc\.set_auto_filter\(' \
  -e '\.set_row_hidden\(' -e '\.set_column_hidden\(' -e '\.set_auto_filter\(' cmd web

# 版を上げる SSE の event は change_event（cmd/xcel-serve/edit.mbt）だけで組む。画面は data の client でほかの書き手の
# 変更を光らせるので、event: を直に組むと、その種類だけ光らない。直に組んでよいのは版を上げない event だけ
rule '版を上げる event は change_event で組む（data に書いた画面の client を付ける）' \
  '"event: (hello|saved|comment|feedback)\\n' \
  -e '"event: [a-z]+\\n' cmd/xcel-serve

# RowWriter はファイルを読む間だけ使う（作った後に行を消すと、シートから外れた行に書く）
rule 'Sheet::row_writer はファイルを読む所（src/xlsx/sheet.mbt）だけで使う。書式だけのセルは Sheet::set(at, sheet.blank(style)) で置く' \
  '^src/xlsx/sheet\.mbt:' \
  -e '\.row_writer\(' src cmd web

if [ "$failed" -ne 0 ]; then
  exit 1
fi
