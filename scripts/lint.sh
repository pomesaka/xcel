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

# セルの書き込み口（src/core/draft.mbt の CellWriter）は 2 種類で、取る所を決めている。Calc の書き込み口は Calc::new
# だけが取る。組み立ての書き込み口はテストだけが使う（demo と計測は SheetDraft で組んでから Calc を作る）。組み立ての書き込み口は型の上では
# どこからでも取れ、Calc が書き込み口を取った後に書くと実行したときに止まるだけなので、本番の口から呼ぶと、その道を通るまで分からない
rule_cell_writer() {
  rule 'セルの書き込み口は Calc::new（src/calc/calc.mbt）だけが claim_writer で取る。setup_writer はテストだけが使う。本番のブックは Calc の口で書く' \
    '^src/calc/calc\.mbt:[0-9]+:\s*writer: book\.claim_writer\(\),$|^src/core/draft\.mbt:[0-9]+:pub fn Workbook::(claim|setup)_writer\(' \
    -e '(\.|::)(claim|setup)_writer\(' src cmd web
}
sample_cell_writer() {
  sample cell_writer bad cmd/xcel-serve/x.mbt '  s.book.setup_writer().set(sheet, at, cell)'
  sample cell_writer bad cmd/xcel-serve/demo.mbt '  wb.setup_writer()'
  sample cell_writer bad src/view/x.mbt '  let w = @core.Workbook::claim_writer(book)'
  sample cell_writer bad src/calc/x.mbt '    writer: book.claim_writer(),'
  sample cell_writer excepted src/calc/calc.mbt '    writer: book.claim_writer(),'
  sample cell_writer excepted src/core/draft.mbt 'pub fn Workbook::setup_writer(self : Workbook) -> CellWriter {'
  sample cell_writer excepted src/core/draft.mbt 'pub fn Workbook::claim_writer(self : Workbook) -> CellWriter {'
  sample cell_writer good src/core/x.mbt '/// Calc の書き込み口（Workbook::claim_writer）: 1 つのブックに 1 つ'
}

# 書き手が読んだ版（base）を確かめた証（cmd/xcel-serve/version の Fresh）を作るのは Version::admit で、それを呼ぶのは
# cmd/xcel-serve/edit.mbt の Edits::admit だけにする。版を上げる（Version::bump）には証が要るので、口が版の確かめを書き忘れると
# 型検査で落ちる。ほかで Version::admit を呼んで偽の same_layout（_ => true）を渡すと、型検査は通り、番地のずれた古い書き込みが通る
rule_admit() {
  rule '読んだ版の確かめ（Version::admit）を呼ぶのは Edits::admit（cmd/xcel-serve/edit.mbt）だけ。口は admit_body で本文を受ける' \
    '^cmd/xcel-serve/edit\.mbt:[0-9]+:\s*\.admit\(base, same_layout=b => self\.same_layout\(b\)\)$|^cmd/xcel-serve/version/version\.mbt:[0-9]+:(pub fn Version::admit\(|\s*same_layout~ : \(Int32\) -> Bool,)$' \
    -e 'same_layout\s*[=~]|Version::admit\(' cmd
}
sample_admit() {
  sample admit bad cmd/xcel-serve/x.mbt '  let fresh = edits.version.admit(req.base, same_layout=_ => true).unwrap()'
  sample admit bad cmd/xcel-serve/x.mbt '  @version.Version::admit(v, None, same_layout=b => edits.same_layout(b))'
  sample admit bad cmd/xcel-serve/x.mbt '  let f = @version.Version::admit(v, None, same_layout~)'
  sample admit bad cmd/xcel-serve/x.mbt '  .admit(base, same_layout=b => self.same_layout(b))'
  sample admit bad cmd/xcel-serve/x.mbt '  e.version.admit(None, same_layout~)'
  sample admit excepted cmd/xcel-serve/edit.mbt '  .admit(base, same_layout=b => self.same_layout(b))'
  sample admit excepted cmd/xcel-serve/version/version.mbt '  same_layout~ : (Int32) -> Bool,'
  sample admit excepted cmd/xcel-serve/version/version.mbt 'pub fn Version::admit('
  sample admit good cmd/xcel-serve/x.mbt '  match edits.admit(base(req)) {'
  sample admit good cmd/xcel-serve/x.mbt '  if edits.admit(b) is Err(r) {'
}

# Sheet の行（RowData）を rows から外すか並びを入れ替えるのは、src/core/sheet.mbt の Sheet::drop_row と Sheet::replace_rows
# だけにする。そこで rows_detached を上げ、前に取った行の書き込み口（RowWriter）が外れた行に書くのを止める。ほかで外すと、
# RowWriter が外れた行に書いてもエラーにならず、セルが消える。2 つの関数の本体の 2 行は字面で除く（本体を変えたら除く型も直す）
rule_detach_rows() {
  rule 'Sheet の行を外すのは Sheet::drop_row、並びを入れ替えるのは Sheet::replace_rows を使う（RowWriter が外れた行に書くのを止めるため）' \
    '^src/core/sheet\.mbt:[0-9]+:\s*self\.rows\.(remove\(row\)|clear\(\))$' \
    -e '\brows\.(remove|clear)\(' src/core
}
sample_detach_rows() {
  sample detach_rows bad src/core/x.mbt '        self.rows.remove(at.row)'
  sample detach_rows bad src/core/undo_lines.mbt '        target.rows.remove(row)'
  sample detach_rows bad src/core/x.mbt '  self.rows.clear()'
  sample detach_rows excepted src/core/sheet.mbt '    self.rows.remove(row)'
  sample detach_rows excepted src/core/sheet.mbt '  self.rows.clear()'
  sample detach_rows good src/core/x.mbt '  self.drop_row(row)'
  sample detach_rows good src/core/x.mbt '  data.cells.remove(c)'
}

# 名前（シート、表、定義された名前、表の列、LET と LAMBDA の名前）は、src/core/names.mbt の name_key と same_name だけで比べる。
# .to_lower() で比べると、比べ方が散らばり、Excel に合わせて畳み方を変えるとき（ASCII の外の文字）に片方だけが古いまま残る。
# 名前を扱わず、値の文字だけを小文字にするファイル（値の文字の比較、表示の形式、拡張子と URI）は、ファイルごとに除く。
# 名前も扱うファイル（式の字句、構造化参照、関数の引数、表示の式、列の見出しの語）は、名前でない行だけを字面で除く
rule_names() {
  rule '名前（シート、表、定義された名前、表の列、LET と LAMBDA の名前）は @core.name_key か @core.same_name（src/core/names.mbt）で比べる。.to_lower() で比べない。名前でない文字なら lint.sh の rule_names の除く型に足す' \
    '^(src/core/(cf|filter|names|numfmt|validation)|src/formula/(coerce|criteria|lookup_table|regex|text|textsplit)|src/view/link|src/xlsx/(book|metadata)|web/(fill|filter))\.mbt:|^cmd/xcel-serve/place\.mbt:[0-9]+:\s*(let lower = name\.to_lower\(\)|if to\.to_lower\(\) == path\.to_lower\(\) \{)$|^src/view/suggest_sheet\.mbt:[0-9]+:\s*let l = label\.to_lower\(\)$|^src/formula/parse\.mbt:[0-9]+:.*w\.to_lower\(\)\.(has|strip)_prefix\("_xl(op|pm)\."\)|^src/formula/structured\.mbt:[0-9]+:\s*match String::from_array\(self\.src\[from:self\.pos\]\)\.to_lower\(\) \{$|^src/formula/refs\.mbt:[0-9]+:.*t\.to_lower\(\) == "contents"|^src/formula/(funcs|refinfo)\.mbt:[0-9]+:.*text_arg\(args, 0, ctx\)\.to_lower\(\)|^src/formula/display\.mbt:[0-9]+:\s*(let lower = text|let l = w|while hidden_prefixes\.search_by\(h => w)\.to_lower\(\)|^src/formula/limits\.mbt:[0-9]+:\s*let word = String::from_array\(src\[i:i \+ 6\]\)\.to_lower\(\)$|^cmd/xcel/command\.mbt:[0-9]+:\s*guard file\.length\(\) > 5 && path\.to_lower\(\)\.has_suffix\("\.xlsx"\) else \{$' \
    -e '\.to_lower\(' src cmd web
}
sample_names() {
  sample names bad cmd/xcel-serve/x.mbt '  if key.sheet.to_lower() != lower {'
  sample names bad src/formula/sheets.mbt '  sheets.search_by(n => n.to_lower() == lower)'
  sample names bad web/x.mbt '  let used = all.map(s => s.to_lower())'
  sample names bad src/core/table.mbt '  let lower = name.to_lower()'
  sample names bad src/view/suggest_sheet.mbt '  let lower = name.to_lower()'
  sample names excepted src/core/names.mbt '  name.to_lower()'
  sample names excepted src/core/filter.mbt '        let t = text.to_lower()'
  sample names excepted src/formula/funcs.mbt '      Scalar(Text(text_arg(args, 0, ctx).to_lower()))'
  sample names excepted web/fill.mbt '      let low = t.to_lower()'
  sample names excepted src/view/suggest_sheet.mbt '  let l = label.to_lower()'
  sample names excepted src/formula/parse.mbt '  if w.to_lower().has_prefix("_xlop.") {'
  sample names excepted src/formula/refs.mbt '      i == 1 && !(args.get(0) is Some(Text(t)) && t.to_lower() == "contents")'
  sample names bad src/formula/structured.mbt '  if table.to_lower() == lower {'
  sample names bad src/formula/parse.mbt '  if name.to_lower() == other.to_lower() {'
  sample names good src/formula/x.mbt '  if @core.same_name(a, b) {'
  sample names excepted cmd/xcel/command.mbt '      guard file.length() > 5 && path.to_lower().has_suffix(".xlsx") else {'
  # ファイルのパスの拡張子と、大文字小文字だけ違うパスの比べ方（名前でない）
  sample names excepted cmd/xcel-serve/place.mbt '  if to.to_lower() == path.to_lower() {'
  sample names excepted cmd/xcel-serve/place.mbt '  let lower = name.to_lower()'
  sample names bad cmd/xcel-serve/place.mbt '  if sheet.to_lower() == other.to_lower() {'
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
