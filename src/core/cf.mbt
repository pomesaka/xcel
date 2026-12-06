///|
/// 条件付き書式の評価。式の評価は呼ぶ側から CfEvaluator で受け取る（数式は src/formula が持ち、
/// core はそれに依存しない）。ここが決めるのは、セルごとに「どの規則を、どの順に、どのセルを
/// 基準に評価するか」と、当たった規則の書式の重ね方、行ごとの棒へのまとめ方。

///|
/// 式を 1 つ評価する関数。
/// - formula: `=` の付かない式。相対参照は origin のセルに書かれた式として読む
/// - origin: 式が書かれた基準のセル（規則の範囲の左上）
/// - at: 評価するセル。相対参照は at - origin だけずらして読む
///
/// 評価できない（未実装の関数など）ときは Err に理由を入れる。Excel のエラー値（#N/A など）は
/// 評価できた結果なので Ok(Error(_)) で返す。2 つを分けるのは、評価できなかった規則を
/// 「当たらなかった」と見せないため。
pub(all) struct CfEvaluator {
  eval : (String, CellRef, CellRef) -> Result[Value, String]
}

///|
/// 規則の式の基準のセル。sqref の範囲の並びの左上（top_left）。
pub fn ConditionalFormat::origin(self : ConditionalFormat) -> CellRef {
  top_left(self.ranges)
}

///|
/// 評価できなかった規則と、その理由。
#derive(Eq, Debug)
pub(all) struct CfFailure {
  priority : Int32
  reason : String
}

///|
/// 1 つのセルの評価の結果。
#derive(Eq, Debug)
pub(all) struct CfOutcome {
  /// 当たった規則の書式を重ねた結果。項目ごとに、priority が小さい規則の指定を使う。
  format : DiffFormat
  /// 当たった規則の priority（小さい順）。
  matched : Array[Int32]
  /// format.fill を決めた規則の priority。塗りが無ければ None。
  fill_priority : Int32?
  /// 評価できなかった規則。
  failures : Array[CfFailure]
}

///|
/// シートの条件付き書式を、priority の順に並べた表。セルごとに並べ直さないために 1 度だけ作る。
pub struct CfPlan {
  priv entries : Array[(ConditionalFormat, CfRule)]
  /// duplicateValues と uniqueValues の規則（entries の位置）ごとの、範囲の値の数。初めて要るときに数える。
  priv counts : Map[Int32, Map[String, Int32]]
}

///|
pub fn CfPlan::new(sheet : Sheet) -> CfPlan {
  let numbered : Array[(Int32, Int32, ConditionalFormat, CfRule)] = []
  for cf in sheet.conditional_formats {
    if cf.ranges.length() == 0 {
      continue
    }
    for rule in cf.rules {
      numbered.push((rule.priority, numbered.length(), cf, rule))
    }
  }
  // priority が同じなら、書かれた順。
  numbered.sort_by_key(fn(e) { (e.0, e.1) })
  { entries: numbered.map(fn(e) { (e.2, e.3) }), counts: Map([]), }
}

///|
/// セルに掛かる規則を、評価する順に返す。
pub fn CfPlan::rules_at(
  self : CfPlan,
  at : CellRef,
) -> Array[(ConditionalFormat, CfRule)] {
  self.entries.filter(fn(e) { covers(e.0.ranges, at) })
}

///|
/// ranges のどれかが at を含むか。範囲のセルの数だけ呼ぶので、クロージャを作らずにたどる。
fn covers(ranges : Array[Range], at : CellRef) -> Bool {
  for r in ranges {
    if r.contains(at) {
      return true
    }
  }
  false
}

///|
/// どれかの規則が掛かるセルをすべて含む、最も小さい矩形。規則が無ければ None。
fn CfPlan::bounds(self : CfPlan) -> Range? {
  let mut out : Range? = None
  for e in self.entries {
    for r in e.0.ranges {
      out = Some(
        match out {
          None => r
          Some(b) =>
            {
              start: {
                row: @cmp.minimum(b.start.row, r.start.row),
                col: @cmp.minimum(b.start.col, r.start.col),
              },
              end: {
                row: @cmp.maximum(b.end.row, r.end.row),
                col: @cmp.maximum(b.end.col, r.end.col),
              },
            }
        },
      )
    }
  }
  out
}

///|
/// 範囲のどれかに、規則の掛かるセルがあるか。無ければ評価を飛ばせる。
pub fn CfPlan::is_empty(self : CfPlan) -> Bool {
  self.entries.length() == 0
}

///|
fn empty_diff() -> DiffFormat {
  { num_fmt: None, bold: None, italic: None, font_color: None, fill: None, }
}

///|
fn[T] first_some(a : T?, b : T?) -> T? {
  match a {
    Some(_) => a
    None => b
  }
}

///|
/// 先に当たった規則の指定を残し、まだ決まっていない項目だけを後の規則の指定で埋める。
fn merge_diff(base : DiffFormat, next : DiffFormat) -> DiffFormat {
  {
    num_fmt: first_some(base.num_fmt, next.num_fmt),
    bold: first_some(base.bold, next.bold),
    italic: first_some(base.italic, next.italic),
    font_color: first_some(base.font_color, next.font_color),
    fill: first_some(base.fill, next.fill),
  }
}

///|
/// Excel が式の結果を真とみなすか。数は 0 でなければ真、真偽値はそのまま、文字とエラーと空は偽。
fn is_truthy(v : Value) -> Bool {
  match v {
    Number(x) => x != 0.0
    Bool(b) => b
    _ => false
  }
}

///|
/// cellIs の比べ方。数どうしは数で、文字どうしは大文字小文字を区別せずに比べる。
/// 空のセルは、相手が数なら 0、文字なら空の文字として比べる。種類が違えば比べられず None。
fn compare_values(a : Value, b : Value) -> Int32? {
  match (a, b) {
    (Number(x), Number(y)) => Some(x.compare(y))
    (Empty, Number(y)) => Some(0.0.compare(y))
    (Number(x), Empty) => Some(x.compare(0.0))
    (Text(x), Text(y)) => Some(x.to_lower().compare(y.to_lower()))
    (Empty, Text(y)) => Some("".compare(y.to_lower()))
    (Text(x), Empty) => Some(x.to_lower().compare(""))
    (Bool(x), Bool(y)) => Some(x.compare(y))
    (Empty, Empty) => Some(0)
    _ => None
  }
}

///|
/// 値 subject が比べる式の条件に合うか。cellIs と入力規則が使う。
/// eval は比べる式を評価する関数で、評価できなければ Err を返す（そのまま返す）。
/// 式がエラー値になったときと、値の種類が違って比べられないときは、合わない。
fn eval_comparison(
  cmp : Comparison,
  subject : Value,
  eval : (String) -> Result[Value, String],
) -> Result[Bool, String] {
  let one = fn(f : String) -> Result[Int32?, String] {
    match eval(f) {
      Ok(Error(_)) => Ok(None)
      Ok(v) => Ok(compare_values(subject, v))
      Err(e) => Err(e)
    }
  }
  let test1 = fn(f : String, pred : (Int32) -> Bool) -> Result[Bool, String] {
    match one(f) {
      Ok(Some(c)) => Ok(pred(c))
      Ok(None) => Ok(false)
      Err(e) => Err(e)
    }
  }
  match cmp {
    Equal(f) => test1(f, fn(c) { c == 0 })
    NotEqual(f) => test1(f, fn(c) { c != 0 })
    GreaterThan(f) => test1(f, fn(c) { c > 0 })
    GreaterThanOrEqual(f) => test1(f, fn(c) { c >= 0 })
    LessThan(f) => test1(f, fn(c) { c < 0 })
    LessThanOrEqual(f) => test1(f, fn(c) { c <= 0 })
    Between(lo, hi) | NotBetween(lo, hi) => {
      // 下限と上限が逆に書かれていても、間として扱う（Excel の振る舞いは未検証）。
      let a = match one(lo) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let b = match one(hi) {
        Ok(x) => x
        Err(e) => return Err(e)
      }
      let inside = match (a, b) {
        (Some(ca), Some(cb)) => (ca >= 0 && cb <= 0) || (ca <= 0 && cb >= 0)
        _ => false
      }
      Ok(if cmp is Between(_, _) { inside } else { !inside })
    }
  }
}

///|
/// 1 つのセルに条件付き書式を当てる。stop_if_true の規則が当たったら、後の規則は評価しない。
pub fn CfPlan::evaluate(
  self : CfPlan,
  sheet : Sheet,
  dxfs : Array[DiffFormat],
  at : CellRef,
  ev : CfEvaluator,
) -> CfOutcome {
  let mut format = empty_diff()
  let mut fill_priority = None
  let matched = []
  let failures = []
  // セル自身の値は、cellIs と重複の規則だけが読む。式の規則だけのシートで、セルの数だけ引かないよう、初めて要るときに引く
  let mut own : Value? = None
  for i, e in self.entries {
    let (cf, rule) = e
    if !covers(cf.ranges, at) {
      continue
    }
    let origin = cf.origin()
    let result : Result[Bool, String] = match rule.kind {
      Expression(f) =>
        match (ev.eval)(f, origin, at) {
          Ok(v) => Ok(is_truthy(v))
          Err(reason) => Err(reason)
        }
      CellIs(cmp) => {
        let v = own_value(own, sheet, at)
        own = Some(v)
        eval_comparison(cmp, v, fn(f) { (ev.eval)(f, origin, at) })
      }
      DuplicateValues | UniqueValues => {
        let v = own_value(own, sheet, at)
        own = Some(v)
        match duplicate_key(v) {
          None => Ok(false)
          Some(k) => {
            let n = self.value_counts(i, sheet).get(k).unwrap_or(0)
            Ok(if rule.kind is DuplicateValues { n >= 2 } else { n == 1 })
          }
        }
      }
      Unsupported(kind) => Err("未対応の規則の種類 " + kind)
    }
    match result {
      Err(reason) => failures.push({ priority: rule.priority, reason, })
      Ok(false) => ()
      Ok(true) => {
        matched.push(rule.priority)
        match rule.dxf {
          Some(i) =>
            match dxfs.get(i) {
              Some(d) => {
                if format.fill is None && d.fill is Some(_) {
                  fill_priority = Some(rule.priority)
                }
                format = merge_diff(format, d)
              }
              None =>
                failures.push({
                  priority: rule.priority,
                  reason: "dxf \{i} が dxfs に無い",
                })
            }
          None => ()
        }
        if rule.stop_if_true {
          break
        }
      }
    }
  }
  { format, matched, fill_priority, failures, }
}

///|
/// at のセルの値。既に引いた値（known）があればそれを返す。
fn own_value(known : Value?, sheet : Sheet, at : CellRef) -> Value {
  match known {
    Some(v) => v
    None =>
      match sheet.get(at) {
        Some(c) => c.value
        None => Empty
      }
  }
}

///|
/// duplicateValues と uniqueValues で同じ値とみなすための文字。空のセルと空の文字列は数えない（None）。
/// 文字は大文字と小文字を区別しない。数と、数に見える文字は別の値とする（Excel の振る舞いは未検証）。
fn duplicate_key(v : Value) -> String? {
  match v {
    Empty | Text("") => None
    Number(x) => Some("n" + x.to_string())
    Text(s) => Some("t" + s.to_lower())
    Bool(b) => Some(if b { "b1" } else { "b0" })
    Error(e) => Some("e" + e.to_excel())
  }
}

///|
/// entries の i 番目の規則の範囲にある値の数。範囲が重なっていても、セルは 1 回だけ数える。
fn CfPlan::value_counts(
  self : CfPlan,
  i : Int32,
  sheet : Sheet,
) -> Map[String, Int32] {
  match self.counts.get(i) {
    Some(m) => return m
    None => ()
  }
  let m : Map[String, Int32] = Map([])
  let seen : Map[CellRef, Bool] = Map([])
  for r in self.entries[i].0.ranges {
    for p in sheet.content_cells() {
      let (at, cell) = p
      if r.contains(at) && !seen.contains(at) {
        seen.set(at, true)
        if duplicate_key(cell.value) is Some(k) {
          m.set(k, m.get(k).unwrap_or(0) + 1)
        }
      }
    }
  }
  self.counts.set(i, m)
  m
}

///|
/// 行の中で、同じ塗りが続くセルを 1 つにまとめたもの。ガントの棒。
#derive(Eq, Debug)
pub(all) struct CfBar {
  row : Int32
  from : CellRef
  to : CellRef
  /// その列の見出しの値（ガントなら日付）。見出しの無い列は None。
  from_header : String?
  to_header : String?
  /// #RRGGBB。
  fill : String
  /// 塗りを決めた規則の priority。
  priority : Int32
}

///|
/// 範囲の評価の結果。棒と、評価できなかった規則（priority ごとに、最初のセルと理由）。
#derive(Eq, Debug)
pub(all) struct CfReport {
  bars : Array[CfBar]
  failures : Array[(Int32, CellRef, String)]
  /// 規則（priority）ごとの、評価した範囲の中で規則の範囲が掛かる行の数。帯にできるかを決めるのに使う。
  rule_rows : Map[Int32, Int32]
}

///|
/// 範囲の条件付き書式を評価して、塗りを行ごとの棒にまとめる。
/// header は列の番号から見出しの値を返す関数で、見出しの行をどれにするかは呼ぶ側が決める。
/// 棒にするのは条件付き書式の塗りだけで、セルにもともと付いた塗りは含めない。
pub fn cf_bars(
  sheet : Sheet,
  styles : StyleTable,
  range : Range,
  ev : CfEvaluator,
  colors : ColorContext,
  header : (Int32) -> String?,
) -> CfReport {
  let plan = CfPlan::new(sheet)
  let bars = []
  let failures : Array[(Int32, CellRef, String)] = []
  let seen_failure : Map[Int32, Bool] = Map([])
  // 規則の掛からないセルは塗られず、棒も評価できない規則も出ない。たどるのは、規則の範囲を囲む矩形と range の
  // 交わりだけにする（範囲を省いた問いは、シートの使っている範囲を渡す。遠くのセルに 1 つ書くと、それが広がる）
  guard plan.bounds() is Some(b) && b.intersect(range) is Some(area) else {
    return { bars, failures, rule_rows: Map([]), }
  }
  for row in area.start.row..<=area.end.row {
    // 続いている棒の (始まりの列, (塗り, priority))。
    let mut open : (Int32, (String, Int32))? = None
    let close = fn(start : Int32, end : Int32, paint : (String, Int32)) {
      bars.push({
        row,
        from: { row, col: start, },
        to: { row, col: end, },
        from_header: header(start),
        to_header: header(end),
        fill: paint.0,
        priority: paint.1,
      })
    }
    for col in area.start.col..<=area.end.col {
      let at : CellRef = { row, col, }
      let out = plan.evaluate(sheet, styles.dxfs, at, ev)
      for f in out.failures {
        if seen_failure.get(f.priority) is None {
          seen_failure.set(f.priority, true)
          failures.push((f.priority, at, f.reason))
        }
      }
      let fill = match (out.format.fill, out.fill_priority) {
        (Some(Solid(c)), Some(p)) => c.to_hex(colors).map(hex => (hex, p))
        _ => None
      }
      match (open, fill) {
        (Some((_, f0)), Some(f1)) if f0 == f1 => ()
        (Some((s, f0)), _) => {
          close(s, col - 1, f0)
          open = match fill {
            Some(f1) => Some((col, f1))
            None => None
          }
        }
        (None, Some(f1)) => open = Some((col, f1))
        (None, None) => ()
      }
    }
    match open {
      Some((s, f0)) => close(s, area.end.col, f0)
      None => ()
    }
  }
  { bars, failures, rule_rows: plan.rule_rows(range), }
}

///|
/// 規則ごとの、range の中で規則の範囲が掛かる行の数。同じ priority の規則が何回出ても（ありえないが）足し合わせない。
fn CfPlan::rule_rows(self : CfPlan, range : Range) -> Map[Int32, Int32] {
  let out : Map[Int32, Int32] = Map([])
  for e in self.entries {
    let (cf, rule) = e
    // 範囲ごとの行の区間を range で切り、重なりをまとめて数える
    let spans = cf.ranges
      .filter(r => r.overlaps(range))
      .map(r => {
        (
          if r.start.row > range.start.row {
            r.start.row
          } else {
            range.start.row
          },
          if r.end.row < range.end.row {
            r.end.row
          } else {
            range.end.row
          },
        )
      })
    spans.sort()
    let mut n = 0
    let mut last = -1
    for sp in spans {
      let (a, b) = sp
      let a = if a > last { a } else { last + 1 }
      if b >= a {
        n += b - a + 1
        last = b
      }
    }
    out.set(rule.priority, n)
  }
  out
}

///|
/// 全行で同じ列に出る規則の塗り（ガントの土日や祝日の列）を、行ごとの棒でなく 1 つの帯にまとめたもの。
#derive(Eq, Debug)
pub(all) struct CfBand {
  priority : Int32
  fill : String
  from_col : Int32
  to_col : Int32
  from_header : String?
  to_header : String?
  /// 帯の出る行（0 から数える、小さい順）。
  rows : Array[Int32]
}

///|
/// 棒を、規則ごとに帯と残りの棒に分ける。帯にするのは、評価した範囲の中で規則の範囲が掛かるすべての行
/// （rule_rows、2 行以上）に棒が出て、どの行でも同じ列の並び（始まり、終わり、塗り）の規則だけ。
/// 1 行でも棒の無い行か並びの違う行があれば、どの行に付いたかが要る塗り（期限切れの印、状態の色）なので、
/// 棒のまま返す。棒の順は変えない。
pub fn fold_bands(
  bars : Array[CfBar],
  rule_rows : Map[Int32, Int32],
) -> (Array[CfBar], Array[CfBand]) {
  // priority ごとに、行ごとの並び。
  let by_rule : Map[Int32, Map[Int32, Array[CfBar]]] = Map([])
  let order = []
  for b in bars {
    let rows = match by_rule.get(b.priority) {
      Some(m) => m
      None => {
        let m = Map([])
        by_rule.set(b.priority, m)
        order.push(b.priority)
        m
      }
    }
    match rows.get(b.row) {
      Some(list) => list.push(b)
      None => rows.set(b.row, [b])
    }
  }
  let folded : Map[Int32, Bool] = Map([])
  let bands = []
  for p in order {
    let rows = by_rule.get(p).unwrap()
    if rows.length() < 2 || Some(rows.length()) != rule_rows.get(p) {
      continue
    }
    let shape = (list : Array[CfBar]) => {
      list.map(b => (b.from.col, b.to.col, b.fill))
    }
    let lists = rows.values().collect()
    let first = shape(lists[0])
    if !lists.iter().all(l => shape(l) == first) {
      continue
    }
    folded.set(p, true)
    let row_numbers = rows.keys().collect()
    row_numbers.sort()
    for b in lists[0] {
      bands.push({
        priority: p,
        fill: b.fill,
        from_col: b.from.col,
        to_col: b.to.col,
        from_header: b.from_header,
        to_header: b.to_header,
        rows: row_numbers,
      })
    }
  }
  (bars.filter(b => !folded.contains(b.priority)), bands)
}
