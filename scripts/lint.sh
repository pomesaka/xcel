#!/bin/sh
# 1 か所に寄せたものが、また散らばらないための検査。check.sh が呼ぶ。規則はここにだけ置く。
# 規則ごとに、見つけた行と、どこへ寄せるか（使う関数か型）を出す。全部の規則を見てから落ちる。テストのファイルは見ない。
#
#   scripts/lint.sh              リポジトリを検査する
#   scripts/lint.sh --self-test  各規則の見本（sample）で、落ちる綴りで落ち、通る綴りで通ることを確かめる
#
# 規則を足すときは、rule_<名前> と、落ちる綴り（bad）を 1 つ以上と除く綴り（good）の sample を書き、RULES に足す。
# 落ちる見本の無い規則は、自己検査が落とす（落ちることを確かめていない規則は、何も止めないかもしれない）。
# FIXME: Edits::bump が入ったら、cmd/xcel-serve で `version += 1` を Edits::bump の外に書くのを止める規則を足す
# FIXME: src/core の top_left（main では rewrite.mbt）と moves.mbt の並べ替えが CellRef の Compare に寄ったら、行と列を
#   手で比べて並べる（a.row.compare(b.row) の後に col を比べる）のを止める規則を足す。main で残るのはこの 2 か所だけ
#   （2026-12-07）。範囲の向きを確かめる start.row > end.row は並べ替えでないので、規則に掛けない
set -eu
cd "$(dirname "$0")/.."

RULES="fn_names writer argc calc_direct hidden event row_writer"
failed=0

# rule <説明と寄せる先> <除く行の rg の型（無ければ ''）> <rg の引数…>
# rg が 1 件でも見つければ、説明と見つけた行を出し、failed を立てる。除く型は「ファイル:行:中身」の形の行に当てる。
# rg の引数に -o を渡すと、一致ごとに 1 行になり、除く型が同じ行のほかの一致まで外さない。
# rg が失敗したら（型の誤りなど）その場で落とす。失敗を「見つからない」と同じに扱うと、規則が何も止めなくなる
rule() {
  message=$1
  except=$2
  shift 2
  set +e
  found=$(rg --no-config --no-ignore -n --glob '*.mbt' --glob '!*_test.mbt' --glob '!*_wbtest.mbt' "$@")
  status=$?
  if [ "$status" -lt 2 ] && [ -n "$found" ] && [ -n "$except" ]; then
    found=$(printf '%s\n' "$found" | rg --no-config -v -e "$except")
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
rule_fn_names() {
  rule '関数の名前の文字列で振り分けない。仕様（spec("X", …)）の本体が Bool か enum の値を渡す（src/formula/spec.mbt の FnSpec）' \
    '^src/formula/[a-z_]+\.mbt:[0-9]+:name [!=]= "(LET|LAMBDA)"$|^src/formula/lines\.mbt:[0-9]+:name\.to_upper\(\) == "(ROW|COLUMN)"$' \
    -o -e '\bname(\.to_(upper|lower)\(\))? [!=]= "[A-Za-z_][A-Za-z0-9._]*"' -e '"[A-Za-z_][A-Za-z0-9._]*" [!=]= name\b' -e '\bby_name\(' \
    src/formula
}
sample_fn_names() {
  sample fn_names bad src/formula/x.mbt '  if name == "SUM" {'
  sample fn_names bad src/formula/sub/x.mbt '  if name == "SUM" {'
  sample fn_names bad src/formula/x.mbt '  name != "SUM"'
  sample fn_names bad src/formula/x.mbt '  "SUM" == name'
  sample fn_names bad src/formula/x.mbt '  name.to_upper() == "SUM"'
  sample fn_names bad src/formula/x.mbt '  by_name("SUM", fn_sum)'
  sample fn_names bad src/formula/x.mbt '  name == "LET" || name == "SUM"'
  sample fn_names bad src/formula/x.mbt '  name.to_upper() == "ROW"'
  sample fn_names bad src/formula/x.mbt '  name == "_xlfn.SUM"'
  sample fn_names bad src/formula/x.mbt '  "sum" == name'
  sample fn_names good src/formula/x.mbt '  if sheet_name == "Sheet1" {'
  sample fn_names good src/formula/parse.mbt '  lambda_params=name == "LAMBDA"'
  sample fn_names good src/formula/scope.mbt '  if name == "LET" || name == "LAMBDA" {'
  sample fn_names good src/formula/lines.mbt '  (name.to_upper() == "ROW" || name.to_upper() == "COLUMN")'
}

# 書き手は enum Writer で持ち、x-xcel-client のヘッダーから 1 回だけ決める。文字列の client を引数で回すと、
# 渡し忘れが空の文字列として通り、画面がほかの書き手の変更を光らせない。ヘッダーから決める Writer::of_header と、
# Writer の構成子 Human が持つ client だけを除く
rule_writer() {
  rule '書き手を文字列の引数で回さない。cmd/xcel-serve の enum Writer を渡す' \
    '^cmd/xcel-serve/changelog\.mbt:[0-9]+:(\s*Human\(client~ : String\)|fn Writer::of_header\(client : String\?\))' \
    -e '\bclient[~?]? : String' cmd/xcel-serve
}
sample_writer() {
  sample writer bad cmd/xcel-serve/x.mbt '  client~ : String = "",'
  sample writer bad cmd/xcel-serve/x.mbt 'fn f(client : String) -> Unit {'
  sample writer bad cmd/xcel-serve/x.mbt 'fn f(client? : String) -> Unit {'
  sample writer bad cmd/xcel-serve/x.mbt '  Human(client~ : String)'
  sample writer good cmd/xcel-serve/changelog.mbt '  Human(client~ : String)'
  sample writer good cmd/xcel-serve/changelog.mbt 'fn Writer::of_header(client : String?) -> Writer {'
}

# 引数の数は仕様の Params が持ち、invoke（src/formula/funcs.mbt）が本体の前に 1 か所で確かめる。本体で数を見ると、
# 仕様の数と本体の数の 2 か所になり、食い違っても型検査は通る。PROB の本体だけは、文書より狭く受ける FIXME で残している
rule_argc() {
  rule 'check_argc は invoke（src/formula/funcs.mbt）だけが呼ぶ。引数の数は仕様の Params（Documented か Undocumented）に書く' \
    '^src/formula/args\.mbt:[0-9]+:fn check_argc\(|^src/formula/funcs\.mbt:[0-9]+:\s*check_argc\(args, min, max\)$|^src/formula/hypothesis\.mbt:[0-9]+:\s*check_argc\(args, 3, 4\)$' \
    -e '\bcheck_argc\(' src/formula
}
sample_argc() {
  sample argc bad src/formula/x.mbt '  check_argc(args, 1, 2)'
  sample argc bad src/formula/funcs.mbt '  check_argc(args, 1, 2)'
  sample argc good src/formula/funcs.mbt '          check_argc(args, min, max)'
  sample argc good src/formula/hypothesis.mbt '            check_argc(args, 3, 4)'
  sample argc good src/formula/args.mbt 'fn check_argc(args : Array[Expr], min : Int32, max : Int32) -> Unit raise Fail {'
}

# ブックの中身を変える口は Calc（src/calc）を通す。Workbook と Sheet の口を cmd と web から直に呼ぶと、依存の逆引きが
# 古くなり、下流のセルが再計算されない。Calc の同じ名前の口（calc.undo_move など）と、コメントの自前の口（comments.…）は
# 除く。demo.mbt と calc-bench は、Calc を作る前にブックを組み立てるので除く。
# Sheet::set は、行の検査では受け手の型が分からないので、字面で組む呼び方（CellRef の字面、Cell::…、….blank(…)）だけを
# 止める。sheet.set(at, cell) のように変数を渡す呼び方は止まらない
rule_calc_direct() {
  rule 'ブックの中身は Calc の口（set_cell、edit_lines、undo_delete、move_range、undo_move、sort_rows）で変える。Workbook と Sheet の口を直に呼ばない' \
    '(^|[^A-Za-z_])calc\.(undo_move|undo_delete)\($|(^|[^A-Za-z_])comments\.(undo_delete|delete_lines)\($|^cmd/xcel-serve/demo\.mbt:|^cmd/calc-bench/main\.mbt:' \
    -o -e '[A-Za-z_.]*\.(apply_line_edit|delete_lines|move_with_undo|undo_move|undo_delete|apply_row_order|fill_calculated_rows|filter_hidden_rows|rename_table_column)\(' \
    -e '\.set\(\{ ?row:' -e '\.set\([a-z_.]+, (@core\.)?Cell::' -e '\.set\([a-z_.]+, [a-z_.]+\.blank\(' \
    cmd web
}
sample_calc_direct() {
  sample calc_direct bad cmd/xcel-serve/x.mbt '  state.book.apply_line_edit(name, edit, rw)'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  book.move_with_undo(mv, rw)'
  sample calc_direct bad web/x.mbt '  book.undo_move(m)'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  sheet.set({ row: 0, col: 0 }, cell)'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  sheet.set(at, @core.Cell::new(v))'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  sheet.set(at, sheet.blank(style))'
  sample calc_direct good cmd/xcel-serve/x.mbt '  state.calc.undo_delete(d.lines)'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  recalc.undo_move(m)'
  sample calc_direct good cmd/xcel-serve/x.mbt '  comments.delete_lines(name, req.edit)'
  sample calc_direct good cmd/xcel-serve/x.mbt '  seen.set(at, true)'
  sample calc_direct good cmd/xcel-serve/demo.mbt '  s.set({ row: r, col: c, }, @core.Cell::new(v, style~))'
}

# 行と列の隠れは Calc::set_hidden だけを通す。Sheet の口を直に呼ぶと、SUBTOTAL と AGGREGATE が古い値のまま残る。
# オートフィルターも Calc::set_auto_filter だけを通す（フィルターの範囲で、隠れた行の数え方が変わる）
rule_hidden() {
  rule '行と列の隠れとオートフィルターは Calc::set_hidden と Calc::set_auto_filter を通す（Sheet の口を直に呼んでいる）' \
    'calc\.set_auto_filter\(' \
    -e '\.set_row_hidden\(' -e '\.set_column_hidden\(' -e '\.set_auto_filter\(' cmd web
}
sample_hidden() {
  sample hidden bad cmd/xcel-serve/x.mbt '  sheet.set_row_hidden(1, 2, true)'
  sample hidden bad web/x.mbt '  sheet.set_auto_filter(f)'
  sample hidden good cmd/xcel-serve/x.mbt '  state.calc.set_auto_filter(name, f)'
}

# 版を上げる SSE の event は change_event（cmd/xcel-serve/edit.mbt）だけで組む。画面は data の client でほかの書き手の
# 変更を光らせるので、event: を直に組むと、その種類だけ光らない。直に組んでよいのは版を上げない event だけ
rule_event() {
  rule '版を上げる event は change_event で組む（data に書いた画面の client を付ける）' \
    '"event: (hello|saved|comment|feedback)\\n' \
    -e '"event: [a-z]+\\n' cmd/xcel-serve
}
sample_event() {
  sample event bad cmd/xcel-serve/x.mbt '  "event: moved\n"'
  sample event good cmd/xcel-serve/x.mbt '  "event: saved\n"'
}

# RowWriter はファイルを読む間だけ使う（作った後に行を消すと、シートから外れた行に書く）
rule_row_writer() {
  rule 'Sheet::row_writer はファイルを読む所（src/xlsx/sheet.mbt）だけで使う。書式だけのセルは Sheet::set(at, sheet.blank(style)) で置く' \
    '^src/xlsx/sheet\.mbt:' \
    -e '\.row_writer\(' src cmd web
}
sample_row_writer() {
  sample row_writer bad src/view/x.mbt '  let w = sheet.row_writer()'
  sample row_writer good src/xlsx/sheet.mbt '  let w = sheet.row_writer()'
}

# sample <規則> <bad|good> <パス> <綴り>
# 空のディレクトリに、パスのファイルを綴り 1 行で置き、規則を当てる。bad は落ち、good は通るはず。
# rule の rg は --no-config と --no-ignore で、RIPGREP_CONFIG_PATH と .gitignore に左右されない
sample() {
  if [ "$2" = bad ]; then
    bad_count=$((bad_count + 1))
  fi
  dir=$(mktemp -d)
  mkdir -p "$dir/src/formula" "$dir/cmd/xcel-serve" "$dir/web" "$dir/$(dirname "$3")"
  printf '%s\n' "$4" > "$dir/$3"
  # 無視のファイルが下のディレクトリを外し、rg の設定のファイルが何も出さない形でも、規則が見ることを確かめる。
  # 規則の --glob '*.mbt' は無視のファイルの「ファイルの名前」の行より強いので、ディレクトリの行で確かめる
  for d in src cmd web src/formula cmd/xcel-serve; do
    printf '*/\n' > "$dir/$d/.ignore"
  done
  printf -- '--max-count=0\n' > "$dir/rgrc"
  got=$(cd "$dir" && failed=0 && RIPGREP_CONFIG_PATH="$dir/rgrc" rule_$1 2>/dev/null && echo "$failed" || echo error)
  rm -rf "$dir"
  case "$2:$got" in
    bad:1 | good:0) ;;
    bad:0) echo "lint.sh --self-test: $1 が落ちない: $3: $4" >&2; self_failed=1 ;;
    good:1) echo "lint.sh --self-test: $1 が通らない: $3: $4" >&2; self_failed=1 ;;
    *) echo "lint.sh --self-test: $1 を当てられない（rg が失敗した）: $3: $4" >&2; self_failed=1 ;;
  esac
}

if [ "${1:-}" = "--self-test" ]; then
  self_failed=0
  for r in $RULES; do
    bad_count=0
    if command -v "sample_$r" >/dev/null 2>&1; then
      "sample_$r"
    fi
    if [ "$bad_count" -eq 0 ]; then
      echo "lint.sh --self-test: $r に落ちる見本（sample … bad）が無い" >&2
      self_failed=1
    fi
  done
  exit "$self_failed"
fi

for r in $RULES; do
  "rule_$r"
done
if [ "$failed" -ne 0 ]; then
  exit 1
fi
