///|
/// 式が読む範囲。sheet が None なら式のあるシート。列全体と行全体はシートの端までの範囲にする。
#derive(Eq, Debug)
pub(all) struct RefUse {
  sheet : String?
  range : @core.Range
}

///|
/// 値が、参照の先のセルのほかに、計算する時点の状態で変わる関数。これを含む式は毎回計算する。
/// INDIRECT は、文字から作る参照の先が式から読めないので入れる（Excel も揮発性として扱う）。
/// CELL は reference を省くと式のあるセルの情報を返すが、Excel に合わせて入れる。
/// OFFSET は Excel では揮発性だが、ここでは入れない。参照の先は引数の値だけで決まるので、
/// 評価で決まった範囲を依存として覚えれば足りる（has_dynamic_refs と Env の dynamic_ref）。
let volatile_functions : Array[String] = [
  "INDIRECT", "TODAY", "NOW", "RAND", "RANDBETWEEN", "CELL", "INFO",
]

///|
/// 式の部分の式を、前から順に全部たどる。
fn Expr::each_node(self : Expr, f : (Expr) -> Unit) -> Unit {
  f(self)
  match self {
    Call(_, args) => args.each(a => a.each_node(f))
    Unary(_, x) | Percent(x) | Paren(x) => x.each_node(f)
    Binary(_, l, r) => {
      l.each_node(f)
      r.each_node(f)
    }
    _ => ()
  }
}

///|
/// 式が書いている参照（定義された名前の中は含まない）。`A1:B1:A3` のように `:` で
/// 静的な参照をつないだ範囲は、両側を囲む範囲を 1 つ足す。
pub fn Expr::references(self : Expr) -> Array[RefUse] {
  let out : Array[RefUse] = []
  self.each_node(e => {
    match e {
      Cell(_) | Area(_) => out.push(static_ref(e).unwrap())
      Binary(Range, l, r) =>
        match (static_ref(l), static_ref(r)) {
          (Some(a), Some(b)) if a.sheet == b.sheet =>
            out.push({ sheet: a.sheet, range: hull(a.range, b.range), })
          _ => ()
        }
      _ => ()
    }
  })
  out
}

///|
/// 書かれたとおりに決まる参照（セル、範囲、それを `:` でつないだもの）の範囲。関数や名前を含めば None。
fn static_ref(e : Expr) -> RefUse? {
  match e {
    Cell(sheet, a) =>
      Some({ sheet, range: { start: a.to_cell_ref(), end: a.to_cell_ref(), }, })
    Area(sheet, area) => {
      let (s, t) = area_bounds(area)
      Some({ sheet, range: hull({ start: s, end: s, }, { start: t, end: t, }), })
    }
    Paren(x) => static_ref(x)
    Binary(Range, l, r) =>
      match (static_ref(l), static_ref(r)) {
        (Some(a), Some(b)) if a.sheet == b.sheet =>
          Some({ sheet: a.sheet, range: hull(a.range, b.range), })
        _ => None
      }
    _ => None
  }
}

///|
/// 2 つの範囲を囲む範囲。
fn hull(a : @core.Range, b : @core.Range) -> @core.Range {
  {
    start: {
      row: @cmp.minimum(
        @cmp.minimum(a.start.row, a.end.row),
        @cmp.minimum(b.start.row, b.end.row),
      ),
      col: @cmp.minimum(
        @cmp.minimum(a.start.col, a.end.col),
        @cmp.minimum(b.start.col, b.end.col),
      ),
    },
    end: {
      row: @cmp.maximum(
        @cmp.maximum(a.start.row, a.end.row),
        @cmp.maximum(b.start.row, b.end.row),
      ),
      col: @cmp.maximum(
        @cmp.maximum(a.start.col, a.end.col),
        @cmp.maximum(b.start.col, b.end.col),
      ),
    },
  }
}

///|
/// 範囲の両端のセル。列全体と行全体はシートの端まで。
fn area_bounds(area : AreaRef) -> (@core.CellRef, @core.CellRef) {
  match area {
    Cells(a, b) => (a.to_cell_ref(), b.to_cell_ref())
    Cols(a, b) =>
      ({ row: 0, col: a.index, }, { row: @core.MAX_ROWS - 1, col: b.index, })
    Rows(a, b) =>
      ({ row: a.index, col: 0, }, { row: b.index, col: @core.MAX_COLS - 1, })
  }
}

///|
/// 式が使う定義された名前（出た順、重複なし、書かれた綴りのまま）。
pub fn Expr::defined_names(self : Expr) -> Array[String] {
  let out : Array[String] = []
  self.each_node(e => if e is Name(n) && !out.contains(n) { out.push(n) })
  out
}

///|
/// 時計を読む関数。揮発性の関数のうち、値が今の日付と時刻だけで決まるもの。
/// ブックを開いたときに、保存された値を捨てて計算し直す（Calc::recalc_missing）。
let clock_functions : Array[String] = ["TODAY", "NOW"]

///|
/// 式の文字が、時計を読む関数の名前を含みうるか。式を読まずに綴りで粗く見る（大文字小文字を問わない）。
/// 名前やシート名に同じ綴りがあっても true になる。false なら、その式は時計を読まない。
pub fn text_may_read_clock(text : String) -> Bool {
  let t = text.to_upper()
  clock_functions.iter().any(f => t.contains(f))
}

///|
/// 式が時計を読む関数（TODAY、NOW）を含むか。
pub fn Expr::reads_clock(self : Expr) -> Bool {
  let mut v = false
  self.each_node(e => {
    if e is Call(name, _) && clock_functions.contains(name) {
      v = true
    }
  })
  v
}

///|
/// 式が揮発性の関数を含むか。
pub fn Expr::is_volatile(self : Expr) -> Bool {
  let mut v = false
  self.each_node(e => {
    if e is Call(name, _) && volatile_functions.contains(name) {
      v = true
    }
  })
  v
}

///|
/// 式が、評価するまで決まらない参照を作るか。OFFSET と、片側が関数か名前の `:`（`A1:INDEX(B:B,3)`）。
/// 作った範囲は評価のたびに Env の dynamic_ref で知らせる。範囲は引数の値だけで決まるので、
/// 引数の参照（references）と、前の評価で作った範囲を依存にすれば、毎回計算しなくてよい。
pub fn Expr::has_dynamic_refs(self : Expr) -> Bool {
  let mut d = false
  self.each_node(e => if is_dynamic_ref(e) { d = true })
  d
}

///|
fn is_dynamic_ref(e : Expr) -> Bool {
  e is Call("OFFSET", _) || (e is Binary(Range, _, _) && static_ref(e) is None)
}

///|
/// 参照を返しうる関数。単一の値として使うと、範囲は暗黙の交差になり、交わらなければ #VALUE! になる。
let reference_functions : Array[String] = [
  "OFFSET", "INDEX", "INDIRECT", "XLOOKUP", "CHOOSE",
]

///|
/// 式のいちばん外側が、参照を返しうる関数の呼び出しか。
pub fn Expr::may_return_reference(self : Expr) -> Bool {
  self is Call(name, _) && reference_functions.contains(name)
}

///|
/// 式が呼ぶ関数の名前（出た順、重複なし、大文字）。
pub fn Expr::function_names(self : Expr) -> Array[String] {
  let out : Array[String] = []
  self.each_node(e => if e is Call(n, _) && !out.contains(n) { out.push(n) })
  out
}
