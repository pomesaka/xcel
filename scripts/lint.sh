#!/bin/sh
# 1 か所に寄せたものが、また散らばらないための検査。check.sh が呼ぶ。規則はここにだけ置く。
# 規則ごとに、見つけた行と、どこへ寄せるか（使う関数か型）を出す。全部の規則を見てから落ちる。テストのファイルは見ない。
#
#   scripts/lint.sh              リポジトリを検査する
#   scripts/lint.sh --self-test  各規則の見本（sample）で、落ちる綴りで落ち、通る綴りで通ることを確かめる
#
# 規則を足すときは、rule_<名前> の関数と、sample_<名前> の見本を書く。規則の一覧は rule_ で始まる関数の定義から導く。
# 定義は行頭に `rule_<名前>() {` と `sample_<名前>() {` の形で書き、{ の後ろには何も書かない。<名前> の型は DEF_NAME。ほかの書き方の定義は
# 一覧に入らないので、自己検査が落とす。
# 見本の種類は 3 つ。bad は落ちる綴り、good は型に当たらない綴り、excepted は型に当たり除く型で外れる綴り。
# 落ちる見本の無い規則と、規則の無い見本は、自己検査が落とす（落ちることを確かめていない規則は、何も止めないかもしれない）。
set -eu
self="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
cd "$(dirname "$0")/.."

# 定義の形はここにだけ書く。一覧を導くのも、自己検査が形の崩れた定義を探すのも、この型を使う
DEF_NAME='[a-z0-9_]+'

# defs <rule|sample>: 決めた形の定義の名前を 1 行ずつ出す。rg が失敗したら落とす
defs() {
  set +e
  out=$(rg --no-config -N -o -r '$1' -e "^$1_(${DEF_NAME})\(\) \{\$" "$self")
  status=$?
  set -e
  if [ "$status" -ge 2 ]; then
    echo "lint.sh: rg が失敗した（$1_ の定義を読む）" >&2
    exit 2
  fi
  printf '%s\n' "$out"
}
RULES=$(defs rule)
SAMPLES=$(defs sample)
if [ -z "$RULES" ]; then
  echo "lint.sh: 規則が 1 つも見つからない（rule_<名前>() { の定義）" >&2
  exit 2
fi
failed=0

# rule <説明と寄せる先> <除く行の rg の型（無ければ ''）> <rg の引数…>
# rg が 1 件でも見つければ、説明と見つけた行を出し、failed を立てる。除く型は「ファイル:行:中身」の形の行に当てる。
# rg の引数に -o を渡すと、一致ごとに 1 行になり、除く型が同じ行のほかの一致まで外さない。
# rg が失敗したら（型の誤りなど）その場で落とす。失敗を「見つからない」と同じに扱うと、規則が何も止めなくなる
# LINT_NO_EXCEPT が 1 なら除く型を当てない（自己検査の excepted の見本が、型に当たることを確かめるのに使う）
rule() {
  message=$1
  except=$2
  shift 2
  if [ "${LINT_NO_EXCEPT:-0}" = 1 ]; then
    except=''
  fi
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
# 型は name の前に境界を置くので、sheet_name == "Sheet1" と一緒に、fn_name == "SUM" のような別の名前の変数も拾わない。
# src/formula で関数の名前を持つ変数は、式の木の Call(name, …) から取る name なので、境界を置いて誤検出を減らす方を選んだ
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
  sample fn_names good src/formula/x.mbt '  if fn_name == "SUM" {'
  sample fn_names excepted src/formula/parse.mbt '  lambda_params=name == "LAMBDA"'
  sample fn_names excepted src/formula/scope.mbt '  if name == "LET" || name == "LAMBDA" {'
  sample fn_names excepted src/formula/lines.mbt '  (name.to_upper() == "ROW" || name.to_upper() == "COLUMN")'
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
  sample writer excepted cmd/xcel-serve/changelog.mbt '  Human(client~ : String)'
  sample writer excepted cmd/xcel-serve/changelog.mbt 'fn Writer::of_header(client : String?) -> Writer {'
}

# サーバーの版は Edits::bump だけが上げる。版を手で足すか書き戻すと、上げ忘れと二重に上げる所が型検査を通り、画面と
# CLI の base の比べが食い違う。版を先に上げた編集の中の書き込みは、apply_set に version を渡す
# 受け手の名前（edits、self、別名の e など）は問わず、`.version =` と `.version +=` を拾う。version という欄を持つほかの型は、
# ファイルと欄の名前で除く（今は state.mbt の memo）。拾えないのは、{ ..edits, version: … } で作り直す書き方と、行をまたいだ代入
rule_bump() {
  rule 'サーバーの版（Edits.version）は Edits::bump で上げる。手で足すか書き戻さない。版を先に上げた編集の中で書き込むなら、apply_set に version を渡して版を上げさせない' \
    '^cmd/xcel-serve/edit\.mbt:[0-9]+:\s*self\.version = self\.next_version\(\)$|^cmd/xcel-serve/state\.mbt:[0-9]+:\s*self\.memo\.version = ' \
    -e '\.version (\+|-)?= ' cmd/xcel-serve
}
sample_bump() {
  sample bump bad cmd/xcel-serve/x.mbt '    edits.version += 1'
  sample bump bad cmd/xcel-serve/x.mbt '  edits.version = version'
  sample bump bad cmd/xcel-serve/edit.mbt '  self.version += 1'
  sample bump bad cmd/xcel-serve/x.mbt '  e.version += 1'
  sample bump bad cmd/xcel-serve/x.mbt '  app.edits.version = v'
  sample bump excepted cmd/xcel-serve/edit.mbt '  self.version = self.next_version()'
  sample bump good cmd/xcel-serve/x.mbt '  let version = edits.bump()'
  sample bump excepted cmd/xcel-serve/state.mbt '    self.memo.version = version'
  sample bump bad cmd/xcel-serve/x.mbt '    self.memo.version = version'
}

# 画面の編集の状態（App.edit）は、web/edit_state.mbt の出来事の関数が返した値で置き換える。Idle や Checking を直に書くと、
# 確かめを待ちながら打っている編集（Typing.checking）を Checking へ戻し忘れ、返事の前に別のセルで編集を始められる
# 拾うのは `.edit = 構成子` の 1 行だけ。`app.edit = if … { Idle } else …` や match で構成子を返す書き方は拾えない
rule_edit() {
  rule 'App.edit は web/edit_state.mbt の出来事の関数（ended、answered など）の返した値で置き換える。構成子を直に書かない' \
    '^web/edit_state\.mbt:' \
    -e '\.edit = (Idle|Checking|Typing)\b' web
}
sample_edit() {
  sample edit bad web/control.mbt '  app.edit = Idle'
  sample edit bad web/x.mbt '  app.edit = Checking'
  sample edit bad web/x.mbt '    app.edit = Typing(t)'
  sample edit good web/control.mbt '  app.edit = app.edit.ended()'
  sample edit excepted web/edit_state.mbt '    self.edit = Typing(f(t))'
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
  sample argc excepted src/formula/funcs.mbt '          check_argc(args, min, max)'
  sample argc excepted src/formula/hypothesis.mbt '            check_argc(args, 3, 4)'
  sample argc excepted src/formula/args.mbt 'fn check_argc(args : Array[Expr], min : Int32, max : Int32) -> Unit raise Fail {'
}

# ブックの中身を変える口は Calc（src/calc）を通す。Workbook と Sheet の口を cmd と web から直に呼ぶと、依存の逆引きが
# 古くなり、下流のセルが再計算されない。Calc の同じ名前の口（calc.undo_move、Calc::undo_move）と、コメントの自前の口
# （comments.…）は除く。demo.mbt と calc-bench は、Calc を作る前にブックを組み立てるので、ファイルごと除く。
# 止めるのは、セルか式を変える口のうち、名前で見分けられるもの（下の一覧）。. で呼んでも、@core.Workbook::… と修飾しても止める。
# 名前が Map と同じ Sheet::set と Sheet::remove は、行の検査では受け手の型が分からないので、修飾した呼び方と、set を字面で組む
# 呼び方（CellRef の字面、Cell::…、….blank(…)）だけを止める。sheet.set(at, cell) と sheet.remove(at) は止まらない。
# 書式、結合、大きさ、入力規則と条件付き書式の口（set_style、add_merge など）と、シートを足す口は止めない。
# filter_hidden_rows は問い合わせで、隠れの計算は Calc::set_auto_filter が持つので、ここには入れない
rule_calc_direct() {
  rule 'ブックのセルと式は Calc の口（set_cell、edit_lines、undo_delete、move_range、undo_move、sort_rows）で変える。Workbook と Sheet の書き込みの口を直に呼ばない' \
    '(^|[^A-Za-z_])(calc\.|Calc::)(undo_move|undo_delete)\($|(^|[^A-Za-z_])comments\.(undo_delete|delete_lines|undo_move)\($|^cmd/xcel-serve/demo\.mbt:|^cmd/calc-bench/main\.mbt:' \
    -o -e '[A-Za-z_.@:]*(\.|::)(apply_line_edit|delete_lines|move_with_undo|undo_move|undo_delete|apply_row_order|fill_calculated_rows|rename_table_column|write_table_header|rewrite_formulas)\(' \
    -e 'Sheet::(set|remove)\(' -e '\.set\(\{ ?row:' -e '\.set\([a-z_.]+, (@core\.)?Cell::' -e '\.set\([a-z_.]+, [a-z_.]+\.blank\(' \
    cmd web
}
sample_calc_direct() {
  sample calc_direct bad cmd/xcel-serve/x.mbt '  state.book.apply_line_edit(name, edit, rw)'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  book.move_with_undo(mv, rw)'
  sample calc_direct bad web/x.mbt '  book.undo_move(m)'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  @core.Workbook::undo_move(book, m)'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  recalc.undo_move(m)'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  book.fill_calculated_rows(name)'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  book.rename_table_column(t, a, b)'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  sheet.write_table_header(t)'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  sheet.rewrite_formulas(f)'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  sheet.set({ row: 0, col: 0 }, cell)'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  sheet.set(at, @core.Cell::new(v))'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  sheet.set(at, sheet.blank(style))'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  @core.Sheet::set(sheet, at, cell)'
  sample calc_direct bad cmd/xcel-serve/x.mbt '  @core.Sheet::remove(sheet, at)'
  sample calc_direct excepted cmd/xcel-serve/x.mbt '  state.calc.undo_delete(d.lines)'
  sample calc_direct excepted cmd/xcel-serve/x.mbt '  @calc.Calc::undo_move(calc, m)'
  sample calc_direct excepted cmd/xcel-serve/x.mbt '  comments.delete_lines(name, req.edit)'
  sample calc_direct excepted cmd/xcel-serve/x.mbt '  Some(comments.undo_delete(d.comments, req.edit))'
  sample calc_direct excepted cmd/xcel-serve/x.mbt '  comments.undo_move(m.comments)'
  sample calc_direct excepted cmd/calc-bench/main.mbt '    sheet.set({ row: r, col: c, }, cell).unwrap()'
  sample calc_direct excepted cmd/xcel-serve/demo.mbt '  s.set({ row: r, col: c, }, @core.Cell::new(v, style~))'
  sample calc_direct good cmd/xcel-serve/x.mbt '  seen.set(at, true)'
  sample calc_direct good cmd/xcel-serve/x.mbt '  let hidden = book.filter_hidden_rows(name)'
}

# セルの位置の順（行が先、同じ行なら列）は、CellRef の Compare（#derive。欄の順が row、col）で決める。行と列を手で
# 比べて並べると、同じ決まりが散らばり、片方だけ列を先にしても型検査は通る。拾うのは並べ替えの形だけで、範囲の向きを
# 確かめる start.row > end.row や、(at.row, at.col) を Map のキーにする形は拾わない。
# 拾う形:
# - row どうしの compare（a.row.compare(b.row)、Compare::compare(a.row, b.row)）。行の後に col を比べるかは見ないので、
#   行だけで並べる正当な並べ替えも拾う。それは CellRef の Compare に寄せず、除く型に足す
# - (x.row, x.col) のタプルの compare と sort_by_key
# - < の連なり（a.row < b.row || (a.row == b.row && a.col < b.col)）。比べる相手がタプル（from.0、from.1）でも拾う。
#   || の後ろか行頭の ( に続く形だけを拾い、範囲に含むかの判定（a.row == r.start.row && a.col < r.end.col）は拾わない
# - 先頭に別のキーを置いた (k, x.row, x.col) を返す => の右辺。並べ替えのキーでない match の腕（Some(r) => (name, r.row, r.col)）
#   も拾うので、そのときは除く型に足す
# 拾わない形: && の左右を逆にした a.col < b.col && a.row == b.row、|| の後ろでも行頭の ( の後ろでもない連なり
# （if a.row == b.row && a.col < b.col { … } と別の行で行を比べる形）、複数の行に分けて書いたタプルのキー（行ごとの検査の限り）。
rule_cell_order() {
  rule 'セルの位置の順は CellRef の Compare で決める（a.compare(b)、core の外では Compare::compare(a, b)、配列は sort()）。行と列を手で比べない。行だけで並べるなら lint.sh の除く型に足す' \
    '' \
    -e '\.row\.compare\(' -e '\bcompare\(\s*[\w.]+\.row,' -e 'compare\(\(\s*[\w.]+\.row, *[\w.]+\.col\b' -e '\(\s*[\w.]+\.row, *[\w.]+\.col\)\.compare\(' \
    -e 'sort_by_key\(.*[\w.]+\.row, *[\w.]+\.col\b' -e '(\|\||^\s*\()\s*\(?[\w.]+\.row == [\w.]+ && [\w.]+\.col [<>]' \
    -e '=> \(.+, [\w.]+\.row, *[\w.]+\.col\)' \
    src cmd web
}
sample_cell_order() {
  sample cell_order bad web/x.mbt '    let r = a.at.row.compare(b.at.row)'
  sample cell_order bad web/x.mbt '    let r = Compare::compare(a.at.row, b.at.row)'
  sample cell_order bad web/x.mbt '    let r = compare(a.row, b.row)'
  sample cell_order bad src/view/x.mbt '    cells.sort_by((a, b) => compare((a.0.row, a.0.col), (b.0.row, b.0.col)))'
  sample cell_order bad src/view/x.mbt '    (a.row, a.col).compare((b.row, b.col))'
  sample cell_order bad src/view/x.mbt '        all.sort_by_key(fn(r) { (r.row, r.col) })'
  sample cell_order bad src/core/x.mbt '      (r.start.row == best.row && r.start.col < best.col) {'
  sample cell_order bad web/x.mbt '    h.row > from.0 || (h.row == from.0 && h.col > from.1)'
  sample cell_order bad web/x.mbt '    h.row < from.row || (h.row == from.row && h.col < from.col)'
  sample cell_order good web/x.mbt '  a.row == r.start.row && a.col < r.end.col'
  sample cell_order good web/x.mbt '  if a.row == b.row && a.col < b.col {'
  sample cell_order good web/x.mbt '    guard a.row == r.start.row && a.col < r.end.col else {'
  sample cell_order bad src/calc/x.mbt '  k => (order.search(k.sheet).unwrap_or(0), k.at.row, k.at.col)'
  sample cell_order good web/x.mbt '  if r.start.row > r.end.row || r.start.col > r.end.col || r.start == r.end {'
  sample cell_order good src/view/x.mbt '        seen.set((at.row, at.col), true)'
  sample cell_order good src/calc/x.mbt '        None => (rr.start.row, rr.start.col)'
  sample cell_order good src/core/x.mbt '        let rows = a.start.row == b.start.row && a.end.row == b.end.row'
}

# 行と列の隠れは Calc::set_hidden だけを通す。Sheet の口を直に呼ぶと、SUBTOTAL と AGGREGATE が古い値のまま残る。
# オートフィルターも Calc::set_auto_filter だけを通す（フィルターの範囲で、隠れた行の数え方が変わる）
rule_hidden() {
  rule '行と列の隠れとオートフィルターは Calc::set_hidden と Calc::set_auto_filter を通す（Sheet の口を直に呼んでいる）' \
    '(^|[^A-Za-z_])(calc\.|Calc::)set_auto_filter\($' \
    -o -e '[A-Za-z_.@:]*(\.|::)(set_row_hidden|set_column_hidden|set_auto_filter)\(' cmd web
}
sample_hidden() {
  sample hidden bad cmd/xcel-serve/x.mbt '  sheet.set_row_hidden(1, 2, true)'
  sample hidden bad web/x.mbt '  sheet.set_auto_filter(f)'
  sample hidden bad cmd/xcel-serve/x.mbt '  @core.Sheet::set_row_hidden(sheet, 1, 2, true)'
  sample hidden bad cmd/xcel-serve/x.mbt '  recalc.set_auto_filter(name, f)'
  sample hidden bad cmd/xcel-serve/x.mbt '  state.calc.set_auto_filter(name, f); sheet.set_row_hidden(1, 2, true)'
  sample hidden excepted cmd/xcel-serve/x.mbt '  state.calc.set_auto_filter(name, f)'
  sample hidden excepted cmd/xcel-serve/x.mbt '  @calc.Calc::set_auto_filter(calc, name, f)'
}

# SSE の event の名前と文は SseEvent（src/view/route.mbt）が持ち、SseEvent::frame で組む。event: を直に組むと、
# 画面が SseEvent::parse で読めない名前を送っても型検査は通る。版を上げる event は change_event が frame を呼ぶ。
# 直に組んでよいのは、SseEvent に無い、つないだ直後の hello と、チャネルへ届ける feedback だけ。名前を連結で組む
# 書き方も止めるため、"event: の字面で拾う
rule_event() {
  rule '画面の /api/events に流す event は SseEvent に足して SseEvent::frame（src/view/route.mbt）で組む。版を上げるものは change_event で組む。つないだ直後とチャネルの流れの event だけは、lint.sh の rule_event の除く型に足す' \
    '"event: (hello|feedback)\\n' \
    -e '"event: ' cmd/xcel-serve
}
sample_event() {
  sample event bad cmd/xcel-serve/x.mbt '  "event: moved\n"'
  sample event bad cmd/xcel-serve/x.mbt '  "event: saved\n"'
  sample event bad cmd/xcel-serve/x.mbt '  "event: comment\n"'
  sample event bad cmd/xcel-serve/x.mbt '  "event: agent-seen\n"'
  sample event bad cmd/xcel-serve/x.mbt '  "event: " + name + "\n"'
  sample event excepted cmd/xcel-serve/x.mbt '  "event: hello\n"'
  sample event excepted cmd/xcel-serve/x.mbt '  "event: feedback\n"'
  sample event good cmd/xcel-serve/x.mbt '  @view.SseEvent::Saved.frame(data)'
}

# 口の path は Route（src/view/route.mbt）だけが持つ。CLI、サーバー、画面が "/api/…" を直に書くと、口の名前を変えた
# ときに片方だけが古い path を呼び、型検査は通る
rule_api() {
  rule '口の path は @view.Route（src/view/route.mbt）で書く。"/api/…" を直に書かない' \
    '^src/view/route\.mbt:' \
    -e '"/api/' src cmd web
}
sample_api() {
  sample api bad web/x.mbt '  let url = "/api/cell?name=" + name'
  sample api bad cmd/xcel/x.mbt '  post(port, "/api/set", body)'
  sample api bad cmd/xcel-serve/x.mbt '    ("POST", "/api/sort") => sort(req)'
  sample api excepted src/view/route.mbt '    Cell => "/api/cell"'
  sample api good web/x.mbt '  fetch_text(@view.Route::Cell, query, app.token, done)'
}

# RowWriter はファイルを読む間だけ使う（作った後に行を消すと、シートから外れた行に書く）
rule_row_writer() {
  rule 'Sheet::row_writer はファイルを読む所（src/xlsx/sheet.mbt）だけで使う。書式だけのセルは Sheet::set(at, sheet.blank(style)) で置く' \
    '^src/xlsx/sheet\.mbt:|^src/core/sheet\.mbt:[0-9]+:pub fn Sheet::row_writer\(' \
    -e '(\.|::)row_writer\(' src cmd web
}
sample_row_writer() {
  sample row_writer bad src/view/x.mbt '  let w = sheet.row_writer()'
  sample row_writer bad src/view/x.mbt '  let w = @core.Sheet::row_writer(sheet)'
  sample row_writer excepted src/core/sheet.mbt 'pub fn Sheet::row_writer(self : Sheet, row : Int32) -> RowWriter {'
  sample row_writer excepted src/xlsx/sheet.mbt '  let w = sheet.row_writer()'
}

# run_rule <規則> <ディレクトリ> <LINT_NO_EXCEPT>: ディレクトリで規則を当て、立った failed（0 か 1）を出す。rg が失敗したら空
run_rule() {
  (
    cd "$2"
    # 無視のファイルが下のディレクトリを外し、rg の設定のファイルが何も出さない形でも、規則が見ることを確かめる。
    # 規則の --glob '*.mbt' は無視のファイルの「ファイルの名前」の行より強いので、ディレクトリの行で確かめる
    export RIPGREP_CONFIG_PATH="$2/rgrc"
    export LINT_NO_EXCEPT="$3"
    failed=0
    "rule_$1" 2>/dev/null
    echo "$failed"
  )
}

# sample <規則> <bad|good|excepted> <パス> <綴り>
# 空のディレクトリに、パスのファイルを綴り 1 行で置き、規則を当てる。bad は落ち、good は通るはず。excepted は通り、
# 除く型を外すと落ちるはず（除く型を確かめる見本が、型を書き換えた後に何も確かめなくなるのを防ぐ）。
# rule の rg は --no-config と --no-ignore で、RIPGREP_CONFIG_PATH と .gitignore に左右されない
sample() {
  if [ "$1" != "$current_rule" ]; then
    echo "lint.sh --self-test: sample_$current_rule に $1 の見本がある: $3: $4" >&2
    self_failed=1
    return
  fi
  if [ "$2" = bad ]; then
    bad_count=$((bad_count + 1))
  fi
  dir=$(mktemp -d)
  mkdir -p "$dir/src/formula" "$dir/cmd/xcel-serve" "$dir/web" "$dir/$(dirname "$3")"
  printf '%s\n' "$4" > "$dir/$3"
  for d in src cmd web src/formula cmd/xcel-serve; do
    printf '*/\n' > "$dir/$d/.ignore"
  done
  printf -- '--max-count=0\n' > "$dir/rgrc"
  got=$(run_rule "$1" "$dir" 0 || true)
  if [ "$2" = excepted ]; then
    got="$got/$(run_rule "$1" "$dir" 1 || true)"
  fi
  rm -rf "$dir"
  case "$2:$got" in
    bad:1 | good:0 | excepted:0/1) ;;
    bad:0) echo "lint.sh --self-test: $1 が落ちない: $3: $4" >&2; self_failed=1 ;;
    good:1 | excepted:1/*) echo "lint.sh --self-test: $1 が通らない: $3: $4" >&2; self_failed=1 ;;
    excepted:0/0) echo "lint.sh --self-test: $1 の型に当たらない（除く型を確かめていない）: $3: $4" >&2; self_failed=1 ;;
    *) echo "lint.sh --self-test: $1 を当てられない（rg が失敗した）: $3: $4" >&2; self_failed=1 ;;
  esac
}

if [ "${1:-}" = "--self-test" ]; then
  self_failed=0
  # 決めた形でない rule_ と sample_ の定義（空白、大文字、字下げ、空の名前、function の形、{ の後ろの注記）は、一覧から
  # 黙って外れるので落とす
  set +e
  all_defs=$(rg --no-config -n -e '^\s*(function\s+)?(rule|sample)_\w*\s*(\(\s*\))?\s*(\{.*)?$' "$self")
  status=$?
  if [ "$status" -lt 2 ]; then
    odd=$(printf '%s\n' "$all_defs" | rg --no-config -v -e "^[0-9]+:(rule|sample)_${DEF_NAME}\\(\\) \\{\$")
    status=$?
  fi
  set -e
  if [ "$status" -ge 2 ]; then
    echo "lint.sh --self-test: rg が失敗した（定義の形を確かめる）" >&2
    exit 2
  fi
  if [ -n "$odd" ]; then
    echo "lint.sh --self-test: 決めた形（行頭の rule_<名前>() {）でない定義がある:" >&2
    echo "$odd" >&2
    self_failed=1
  fi
  for r in $SAMPLES; do
    case " $(echo $RULES) " in
      *" $r "*) ;;
      *) echo "lint.sh --self-test: sample_$r に当たる rule_$r が無い" >&2; self_failed=1 ;;
    esac
  done
  for r in $RULES; do
    bad_count=0
    current_rule=$r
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
