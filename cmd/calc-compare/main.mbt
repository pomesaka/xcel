///|
/// 手元の確かめ。xlsx に保存された式の値と、src/calc で計算し直した値を、式の全部のセルで比べる。
/// 取引先のブックを使うので、セルの値、シート名、式は出さず、件数と関数の名前だけを出す。
///
/// `moon run cmd/calc-compare --target native --release -- <xlsx> [today]`
/// 公開のブックで食い違いを読むときだけ、環境変数 XCEL_COMPARE_DETAIL=1 で、根の食い違いのセルを
/// 1 行ずつ（シート、番地、式、保存の値、計算の値）出し、読めない式を 1 行ずつ（「読めない」、番地、式、理由）出す。
/// 取引先のブックでは付けない。
/// xlsx を省くと環境変数 XCEL_CAPABILITY_XLSX を読む。today は Excel の日付のシリアル値で、
/// 省くと今日（UTC）にする。TODAY を使う式は、保存した日と違えば食い違う。
async fn main {
  let args = @env.args()
  let path = if args.length() >= 2 {
    args[1]
  } else {
    match @env.get_env_var("XCEL_CAPABILITY_XLSX") {
      Some(p) => p
      None => {
        println(
          "usage: calc-compare <xlsx> [today]  (or set XCEL_CAPABILITY_XLSX)",
        )
        @env.exit(2)
      }
    }
  }
  let today = if args.length() >= 3 {
    @string.parse_int(args[2]) catch {
      _ => {
        println("today はシリアル値の整数で渡す")
        @env.exit(2)
      }
    }
  } else {
    // 1970-01-01 はシリアル値 25569
    25569 + (@env.now() / 86_400_000UL).to_int()
  }
  let book = @xlsx.Book::open(@fs.read_binary(path)) catch {
    e => {
      println("読めない: \{e}")
      @env.exit(1)
    }
  }
  let wb = book.workbook
  // 保存された値を控える（calc はブックの値を書き換える）
  let saved : Array[(@calc.CellKey, @core.Value, String)] = []
  for s in wb.sheets() {
    for e in s.cells() {
      if e.1.formula is Some(f) {
        saved.push(({ sheet: s.name(), at: e.0, }, e.1.value, f.text))
      }
    }
  }
  let t0 = @bench.monotonic_clock_start()
  let calc = @calc.Calc::new(wb, today~)
  let t_new = @bench.monotonic_clock_end(t0) / 1000.0
  let t1 = @bench.monotonic_clock_start()
  let report = calc.recalc_all()
  let t_full = @bench.monotonic_clock_end(t1) / 1000.0
  let skipped : @hashset.HashSet[@calc.CellKey] = @hashset.HashSet([])
  let unimplemented : Map[String, Int32] = Map([])
  let mut unparsable = 0
  // 読めない式の番地と理由。XCEL_COMPARE_DETAIL のときだけ出す（理由に式の綴りが入る）
  let unparsed : Array[(@calc.CellKey, String)] = []
  let mut unreadable_names = 0
  for e in report.skipped {
    skipped.insert(e.0)
    match e.1 {
      Unimplemented(names) =>
        for n in names {
          bump(unimplemented, n)
        }
      Unparsable(why) => {
        unparsable += 1
        unparsed.push((e.0, why))
      }
      // 名前はブックの値なので出さず、数だけを数える
      UnreadableName(_) => unreadable_names += 1
    }
  }
  let circular : @hashset.HashSet[@calc.CellKey] = @hashset.HashSet([])
  for k in report.circular {
    circular.insert(k)
  }
  let mismatched : Array[(@calc.CellKey, String)] = []
  let kinds : Map[String, Int32] = Map([])
  let mut matched = 0
  for e in saved {
    let (key, old, text) = e
    if skipped.contains(key) || circular.contains(key) {
      continue
    }
    let now = match wb.sheet(key.sheet) {
      Some(s) => s.get(key.at).map(c => c.value).unwrap_or(Empty)
      None => Empty
    }
    if same(old, now) {
      matched += 1
    } else {
      mismatched.push((key, text))
      bump(kinds, kind_of(old) + " → " + kind_of(now))
    }
  }
  // 食い違いの根: 読むセルに食い違いが無いもの。下流へ伝わった食い違いを、関数の数に混ぜないため
  let bad : @hashset.HashSet[@calc.CellKey] = @hashset.HashSet([])
  for m in mismatched {
    bad.insert(m.0)
  }
  let by_function : Map[String, Int32] = Map([])
  let origins : Map[String, Int32] = Map([])
  let saved_map : Map[@calc.CellKey, @core.Value] = Map([])
  for e in saved {
    saved_map[e.0] = e.1
  }
  let shapes : Map[String, Int32] = Map([])
  let ev = (key : @calc.CellKey, text : String) => {
    (calc.cf_evaluator(key.sheet).eval)(text, key.at, key.at)
  }
  let detail = @env.get_env_var("XCEL_COMPARE_DETAIL") == Some("1")
  if detail {
    for u in unparsed {
      let text = wb
        .sheet(u.0.sheet)
        .bind(s => s.get(u.0.at))
        .bind(c => c.formula)
        .map(f => f.text)
        .unwrap_or("")
      println("読めない\t\{u.0.sheet}!\{u.0.at.to_a1()}\t=\{text}\t\{u.1}")
    }
  }
  let mut roots = 0
  for m in mismatched {
    let (key, text) = m
    let expr = @formula.parse(text) catch { _ => continue }
    let reads_bad = expr
      .references()
      .iter()
      .any(r => {
        let sheets = ref_sheets(r, key.sheet, wb).map(n => @core.name_key(n))
        mismatched
        .iter()
        .any(o => {
          o.0 != key &&
          sheets.contains(@core.name_key(o.0.sheet)) &&
          r.range.contains(o.0.at)
        })
      })
    if reads_bad {
      continue
    }
    roots += 1
    if detail {
      let now = wb
        .sheet(key.sheet)
        .bind(s => s.get(key.at))
        .map(c => c.value)
        .unwrap_or(Empty)
      let old = saved_map.get(key).unwrap_or(Empty)
      println(
        "根\t\{key.sheet}!\{key.at.to_a1()}\t=\{text}\t\{show_value(old)}\t\{show_value(now)}",
      )
    }
    bump(
      origins,
      first_error(expr, key, ev, saved_map).unwrap_or(
        "(エラーの出どころ無し)",
      ),
    )
    bump(shapes, shape(expr))
    let names = expr.function_names()
    if names.is_empty() {
      bump(by_function, "(関数なし)")
    }
    for n in names {
      bump(by_function, n)
    }
  }
  // 式が読む値のセルのうち、読む式のいちばん多いものを書く（値は変えず、同じ値を書き直す）
  let readers : Map[@calc.CellKey, Int32] = Map([])
  for e in saved {
    let expr = @formula.parse(e.2) catch { _ => continue }
    for r in expr.references() {
      if r.range.start == r.range.end {
        for sheet in ref_sheets(r, e.0.sheet, wb) {
          let k : @calc.CellKey = { sheet, at: r.range.start, }
          if !saved_map.contains(k) {
            readers[k] = readers.get(k).unwrap_or(0) + 1
          }
        }
      }
    }
  }
  let mut target : (@calc.CellKey, Int32)? = None
  for e in readers {
    match target {
      Some((_, c)) if c >= e.1 => ()
      _ => target = Some(e)
    }
  }
  let t2 = @bench.monotonic_clock_start()
  let one = match target {
    Some((k, _)) => {
      let cell = wb
        .sheet(k.sheet)
        .bind(s => s.get(k.at))
        .unwrap_or(@core.Cell::new(Empty))
      calc
      .set_cell(k.sheet, k.at, cell)
      .map(r => r.changed.length())
      .unwrap_or(-1)
    }
    None => 0
  }
  let t_one = @bench.monotonic_clock_end(t2) / 1000.0
  // 式が読む値のセルを、最大 200 個、偏らないように選んで 1 つずつ書く（同じ値を書き直す）。
  // 書くセルによって下流の大きさが違うので、中央値と 90 パーセンタイルも出す
  let cells = readers.keys().collect()
  cells.sort()
  let step = @cmp.maximum(1, cells.length() / 200)
  let times : Array[Double] = []
  for i = 0; i < cells.length(); i = i + step {
    let k = cells[i]
    let cell = wb
      .sheet(k.sheet)
      .bind(s => s.get(k.at))
      .unwrap_or(@core.Cell::new(Empty))
    let t = @bench.monotonic_clock_start()
    let r = calc.set_cell(k.sheet, k.at, cell)
    let dt = @bench.monotonic_clock_end(t) / 1000.0
    if r is Ok(_) {
      times.push(dt)
    }
  }
  times.sort()
  let pick = (q : Double) => {
    if times.is_empty() {
      0.0
    } else {
      times[((times.length() - 1).to_double() * q).to_int()]
    }
  }
  // 開いたときの計算（保存された値を信じ、値の無い式だけを計算する）の時間。別に開き直して測る
  let fresh = @xlsx.Book::open(@fs.read_binary(path)) catch {
    e => {
      println("読めない: \{e}")
      @env.exit(1)
    }
  }
  let t3 = @bench.monotonic_clock_start()
  let calc_missing = @calc.Calc::new(fresh.workbook, today~)
  let missing = calc_missing.recalc_missing()
  let t_missing = @bench.monotonic_clock_end(t3) / 1000.0
  // 開いたときの計算で、保存された値から変わった式
  let mut open_changed = 0
  for e in saved {
    let now = match fresh.workbook.sheet(e.0.sheet) {
      Some(s) => s.get(e.0.at).map(c => c.value).unwrap_or(Empty)
      None => Empty
    }
    if !same(e.1, now) {
      open_changed += 1
    }
  }
  println("式のセル: \{saved.length()}")
  println("一致: \{matched}")
  println("食い違い: \{mismatched.length()}（うち根 \{roots}）")
  println(
    "評価しなかった: \{skipped.length()}（読めない \{unparsable}、読めない名前を使う \{unreadable_names}）",
  )
  println("循環: \{circular.length()}")
  print_counts("食い違いの根の関数", by_function)
  print_counts("食い違いの種類（保存 → 計算）", kinds)
  print_counts(
    "根の食い違いで、最初にエラーを返す関数（引数の値の種類）",
    origins,
  )
  print_counts("根の食い違いの式の形", shapes)
  print_counts("実装していない関数", unimplemented)
  println(
    "時間: Calc::new \{t_new} ms、recalc_all \{t_full} ms、1 セルの書き換え \{t_one} ms（読む式のいちばん多いセル。値の変わった式 \{one}）",
  )
  println(
    "開いたときの計算: Calc::new と recalc_missing で \{t_missing} ms（計算し直して値の入った式 \{missing.changed.length()}、保存された値から変わった式 \{open_changed}）",
  )
  println(
    "値のセルの書き換え \{times.length()} 回: 中央値 \{pick(0.5)} ms、90% \{pick(0.9)} ms、最大 \{pick(1.0)} ms",
  )
}

///|
fn bump(m : Map[String, Int32], k : String) -> Unit {
  m[k] = m.get(k).unwrap_or(0) + 1
}

///|
fn print_counts(title : String, m : Map[String, Int32]) -> Unit {
  if m.is_empty() {
    return
  }
  println(title + ":")
  let xs = m.iter().collect()
  xs.sort_by(fn(a, b) {
    if a.1 != b.1 {
      b.1.compare(a.1)
    } else {
      a.0.compare(b.0)
    }
  })
  for x in xs {
    println("  \{x.0}: \{x.1}")
  }
}

///|
/// 値の種類。食い違いの傾向を値を出さずに見るため。エラー値は種類まで出す。
fn kind_of(v : @core.Value) -> String {
  match v {
    Empty => "空"
    Number(_) => "数"
    Text(t) => "文字(" + text_class(t) + ")"
    Bool(_) => "真偽"
    Error(e) => e.to_excel()
  }
}

///|
/// 保存された値と計算した値が同じか。数は相対 1e-12 まで同じとみなす（Excel は 17 桁で保存し、
/// 計算の順の違いで末尾の桁がずれる）。空のセルを読む式は、保存では空文字のことがある。
fn same(a : @core.Value, b : @core.Value) -> Bool {
  match (a, b) {
    (Number(x), Number(y)) => {
      let d = (x - y).abs()
      d <= 1.0e-12 || d <= 1.0e-12 * @cmp.maximum(x.abs(), y.abs())
    }
    (Text(""), Empty) | (Empty, Text("")) => true
    _ => a == b
  }
}

///|
/// 式の中で、引数にエラーが無いのにエラーを返す、いちばん内側の関数。関数の名前と、エラー値と、
/// 引数の値の種類を返す。式の文字は取引先の資料なので出さない。
/// 参照を返す関数（Expr::may_return_reference）は、1 つの値にすると範囲が #VALUE! になるので、ROWS で包んで確かめる。
fn first_error(
  e : @formula.Expr,
  key : @calc.CellKey,
  ev : (@calc.CellKey, String) -> Result[@core.Value, String],
  saved : Map[@calc.CellKey, @core.Value],
) -> String? {
  let value = (x : @formula.Expr) => {
    let text = if x.may_return_reference() {
      "ROWS(" + x.to_formula() + ")"
    } else {
      x.to_formula()
    }
    ev(key, text).unwrap_or(Error(NA))
  }
  match e {
    Call(name, args) => {
      for a in args {
        if first_error(a, key, ev, saved) is Some(d) {
          return Some(d)
        }
      }
      match value(e) {
        Error(err) => {
          let kinds = args.map(a => {
            match a {
              Cell(_) | Area(_) => "参照"
              Missing => "省略"
              _ => kind_of(value(a))
            }
          })
          Some("\{name} → \{err.to_excel()}（\{kinds.join(", ")}）")
        }
        _ => None
      }
    }
    Unary(_, x) | Percent(x) | Paren(x) => first_error(x, key, ev, saved)
    Binary(op, l, r) =>
      match first_error(l, key, ev, saved) {
        Some(d) => Some(d)
        None =>
          match first_error(r, key, ev, saved) {
            Some(d) => Some(d)
            None => {
              // `:` の範囲は 1 つの値にすると #VALUE! になるので ROWS で確かめる
              let v = match op {
                Range =>
                  ev(key, "ROWS(" + e.to_formula() + ")").unwrap_or(Error(NA))
                _ => value(e)
              }
              match v {
                Error(err) => {
                  let target = if l is Call("OFFSET", _) {
                    let num = (t : String) => {
                      match ev(key, t) {
                        Ok(Number(x)) => x.to_int()
                        _ => -1
                      }
                    }
                    let row = num("ROW(" + l.to_formula() + ")") - 1
                    let col = num("COLUMN(" + l.to_formula() + ")") - 1
                    let tk : @calc.CellKey = {
                      sheet: key.sheet,
                      at: { row, col, },
                    }
                    let has_formula = saved.contains(tk)
                    let old = saved.get(tk).unwrap_or(Empty)
                    " 先: 式\{if has_formula { "あり" } else { "なし" }}, 保存 \{kind_of(old)}, 行のずれ \{row - key.at.row}, 列のずれ \{col - key.at.col}"
                  } else {
                    ""
                  }
                  let kl = kind_of(ev(key, l.to_formula()).unwrap_or(Error(NA))) +
                    target
                  let kr = kind_of(ev(key, r.to_formula()).unwrap_or(Error(NA)))
                  Some(
                    "演算子 \{op_text(op)} → \{err.to_excel()}（\{shape(l)}:\{kl}, \{shape(r)}:\{kr}）",
                  )
                }
                _ => None
              }
            }
          }
      }
    Name(_) | SheetName(_, _) =>
      match value(e) {
        Error(err) => Some("名前 → \{err.to_excel()}")
        _ => None
      }
    _ => None
  }
}

///|
/// 式の部分の形（値と参照の先は出さない）。
fn shape(x : @formula.Expr) -> String {
  match x {
    Number(_) => "数"
    Text(_) => "文字"
    Bool(_) => "真偽"
    Error(_) => "エラー"
    Cell(_) => "セル"
    Area(_) => "範囲"
    Ref3d(_) => "3D 参照"
    External(_, _) => "外部の参照"
    Name(_) | SheetName(_, _) => "名前"
    OptionalParam(_) => "省ける引数"
    Unary(_, y) | Percent(y) | Paren(y) => shape(y)
    Binary(op, l, r) => "(\{shape(l)} \{op_text(op)} \{shape(r)})"
    Call(n, args) => n + "(" + args.map(shape).join(",") + ")"
    Apply(f, args) => shape(f) + "(" + args.map(shape).join(",") + ")"
    ArrayConst(_) => "配列"
    Union(xs) => "(" + xs.map(shape).join(",") + ")"
    Missing => "省略"
    Structured(_) => "構造化参照"
  }
}

///|
fn op_text(op : @formula.BinaryOp) -> String {
  match op {
    Range => ":"
    Intersect => " "
    Pow => "^"
    Mul => "*"
    Div => "/"
    Add => "+"
    Sub => "-"
    Concat => "&"
    Eq => "="
    Ne => "<>"
    Lt => "<"
    Le => "<="
    Gt => ">"
    Ge => ">="
  }
}

///|
/// 文字の分類。値を出さずに、数に読めそうな形かを見る。
fn text_class(t : String) -> String {
  if t.is_empty() {
    return "空"
  }
  let mut ascii_digit = false
  let mut wide_digit = false
  let mut sep = false
  let mut other = false
  for c in t {
    if c >= '0' && c <= '9' {
      ascii_digit = true
    } else if c >= '０' && c <= '９' {
      wide_digit = true
    } else if c == '/' ||
      c == '-' ||
      c == '.' ||
      c == ',' ||
      c == ':' ||
      c == ' ' ||
      c == '　' {
      sep = true
    } else {
      other = true
    }
  }
  let parts = []
  if ascii_digit {
    parts.push("数字")
  }
  if wide_digit {
    parts.push("全角数字")
  }
  if sep {
    parts.push("区切り")
  }
  if other {
    parts.push("その他")
  }
  parts.join("+")
}

///|
/// 参照が読むシートの名前。シートを書かない参照は home、3D 参照はブックの並びで両端の間の全部。
fn ref_sheets(
  r : @formula.RefUse,
  home : String,
  wb : @core.Workbook,
) -> Array[String] {
  match r.sheet {
    Here => [home]
    Named(s) => [s]
    Span(span) => span.resolve(wb.sheets().map(x => x.name())).unwrap_or([])
  }
}

///|
/// XCEL_COMPARE_DETAIL で出す値の綴り。
fn show_value(v : @core.Value) -> String {
  match v {
    Empty => "(空)"
    Number(x) => x.to_string()
    Text(t) => "\"" + t + "\""
    Bool(b) => if b { "TRUE" } else { "FALSE" }
    Error(e) => e.to_excel()
  }
}
