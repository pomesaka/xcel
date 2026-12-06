///|
/// 式の限り。構文解析（parse）が当て、超える式を ParseError で断る。書き込みの入口も xlsx の読み込みも parse を通るので、
/// 打った式は断られ、読み込んだ式は評価しない式（skipped）になる。
/// Excel の限りは Microsoft の「Excel specifications and limits」の Calculation specifications and limits の表
/// （https://support.microsoft.com/en-us/office/excel-specifications-and-limits-1672b34d-7043-467e-8e27-269d656771c3 、
/// 2026-12-06 に読んだ）による。

///|
/// 式の長さの限り（文字の数、先頭の `=` を除く）。表の "Length of formula contents" の 8,192 characters。
/// xlsx の綴りの接頭辞（`_xlfn.` など）は、Excel の画面に出ないので数えない。
pub let max_formula_length : Int32 = 8192

///|
/// 関数の入れ子の限り。表の "Nested levels of functions" の 64。関数の値をその場で呼ぶ `(...)` も 1 段と数える。
pub let max_function_nesting : Int32 = 64

///|
/// 1 つの関数の引数の数の限り。表の "Arguments in a function" の 255。
pub let max_arguments : Int32 = 255

///|
/// 式の木の深さの限り（根を 1 段とする）。構文解析、評価、印字、ずらしなど、式の木をたどる処理はどれも再帰で、
/// 深さの分だけスタックを使う。限りは、ブラウザ（js）で式を読んで書き換えられる深さで決めた。
/// 測った結果（2026-12-06、moon test の node と native の debug ビルド）: js では括弧の入れ子 512 段の構文解析と、
/// `1+1+…` の 768 項の評価でスタックが溢れ、256 段はどの処理も通った。native は 4,096 段のどれも通った。
/// Excelと違う所: Excel の表に括弧の入れ子と式の深さの限りは無く、"Size of the operand stack" の 1,024 だけがある。
/// 左から結合する `A1+A2+…` は Excel のスタックを積まないので、Excel は 256 項より長い足し算を読めるが、xcel は断る。
pub let max_expr_depth : Int32 = 256

///|
/// FIXME: 式の限りは、評価が作る配列の大きさを限らない。`SEQUENCE(1048576,16384)` のような式は、
/// 配列を作るのにメモリと時間を使い切りうる。

///|
/// 先頭の `=` と、xlsx の綴りの接頭辞を除いた式の長さ。
fn formula_length(src : Array[Char], start : Int32) -> Int32 {
  let mut n = src.length() - start
  let mut i = start
  while i + 6 <= src.length() {
    if src[i] == '_' && is_prefix_at(src, i) {
      n -= 6
      i += 6
    } else {
      i += 1
    }
  }
  n
}

///|
/// src の i から、`_xlfn.`、`_xlws.`、`_xlpm.` のどれかが続くか（大文字小文字を区別しない）。
fn is_prefix_at(src : Array[Char], i : Int32) -> Bool {
  let word = String::from_array(src[i:i + 6]).to_lower()
  word == "_xlfn." || word == "_xlws." || word == "_xlpm."
}

///|
/// 式の木の深さ。木が深くてもスタックを使わないように、再帰でなく並びでたどる。
fn Expr::depth(self : Expr) -> Int32 {
  let stack : Array[(Expr, Int32)] = [(self, 1)]
  let mut deepest = 0
  while stack.pop() is Some((e, d)) {
    if d > deepest {
      deepest = d
    }
    match e {
      Unary(_, x) | Percent(x) | Paren(x) | Trimmed(_, x) =>
        stack.push((x, d + 1))
      Binary(_, l, r) => {
        stack.push((l, d + 1))
        stack.push((r, d + 1))
      }
      Call(_, args) | Union(args) => args.each(a => stack.push((a, d + 1)))
      Apply(callee, args) => {
        stack.push((callee, d + 1))
        args.each(a => stack.push((a, d + 1)))
      }
      _ => ()
    }
  }
  deepest
}
