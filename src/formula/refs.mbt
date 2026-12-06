///|
/// 参照が読むシート。
#derive(Eq, Debug)
pub(all) enum RefSheet {
  /// シートを書かない参照。式のあるシート
  Here
  /// `Sheet1!A1` のシート。書かれた綴りのまま
  Named(String)
  /// 3D 参照の並び。間のシートは、使う側がブックの並びから導く（SheetSpan::resolve）
  Span(SheetSpan)
}

///|
/// 式が読む範囲。列全体と行全体はシートの端までの範囲にする。
#derive(Eq, Debug)
pub(all) struct RefUse {
  sheet : RefSheet
  range : @core.Range
}

///|
/// 参照の式のシートの綴り（None は式のあるシート）を RefSheet にする。
fn ref_sheet(sheet : String?) -> RefSheet {
  match sheet {
    None => Here
    Some(s) => Named(s)
  }
}

///|
/// 値が、参照の先のセルのほかに、計算する時点の状態で変わる関数。これを含む式は毎回計算する。
/// INDIRECT は、文字から作る参照の先が式から読めないので入れる（Excel も揮発性として扱う）。
/// CELL は reference を省くと式のあるセルの情報を返すが、Excel に合わせて入れる。
/// OFFSET は Excel では揮発性だが、ここでは入れない。参照の先は引数の値だけで決まるので、
/// 評価で決まった範囲を依存として覚えれば足りる（has_dynamic_refs と Env の dynamic_ref）。
let volatile_functions : Array[String] = [
  "INDIRECT", "TODAY", "NOW", "RAND", "RANDBETWEEN", "RANDARRAY", "CELL", "INFO",
]

///|
/// 式の部分の式を、前から順に全部たどる。書かれたとおりに決まる交差（static_intersection）の中には入らない。
/// 中は参照だけなので、関数や名前を探す使い道では何も落ちない。参照を集める使い道では、両側の範囲でなく重なりを
/// 依存にする（`=SUM(A1:C3 B:B)` を B5 に書いても、B5 を読まないので循環にしない）。
fn Expr::each_node(self : Expr, f : (Expr) -> Unit) -> Unit {
  f(self)
  if static_intersection(self) {
    return
  }
  match self {
    Call(_, args) | Union(args) => args.each(a => a.each_node(f))
    Apply(callee, args) => {
      callee.each_node(f)
      args.each(a => a.each_node(f))
    }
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
      Cell(_) | Area(_) | Ref3d(_) => out.push(static_ref(e).unwrap())
      Binary(Intersect, _, _) if static_ref(e) is Some(u) => out.push(u)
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
/// 式が値を読む参照。references から、位置だけを使う引数（値を読まない引数）に直に書かれた参照を除く。
/// 位置だけを使う引数は、OFFSET と INDEX の 1 つ目、ROW、COLUMN、ROWS、COLUMNS、AREAS、SHEETS、ISREF の引数、
/// CELL の 2 つ目（1 つ目が "contents" のときは値を読むので除かない）。書かれた参照の和 `(A1,B2)` も除く。
/// 循環参照の判定に使う（`=OFFSET(A2,-1,0)+1` を A2 に書いても、A2 の値は読まない）。
/// OFFSET が作る範囲と INDEX が切り出したセルは値を読むが、評価で決まるので、ここには入らない。
/// 引数が関数の呼び出し（`ROW(IF(B1,A1,A2))`）なら、中の参照は値を読むものとして残す。
pub fn Expr::value_references(self : Expr) -> Array[RefUse] {
  let out : Array[RefUse] = []
  self.each_value_node(e => {
    match e {
      Cell(_) | Area(_) | Ref3d(_) => out.push(static_ref(e).unwrap())
      Binary(Intersect, _, _) if static_ref(e) is Some(u) => out.push(u)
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
/// each_node と同じく前から順にたどるが、位置だけを使う引数に直に書かれた参照（static_ref）には入らない。
fn Expr::each_value_node(self : Expr, f : (Expr) -> Unit) -> Unit {
  f(self)
  if static_intersection(self) {
    return
  }
  match self {
    Call(name, args) =>
      for i, a in args {
        if position_only(name, args, i) && is_static_reference(a) {
          continue
        }
        a.each_value_node(f)
      }
    Apply(callee, args) => {
      callee.each_value_node(f)
      args.each(a => a.each_value_node(f))
    }
    Unary(_, x) | Percent(x) | Paren(x) => x.each_value_node(f)
    Union(xs) => xs.each(x => x.each_value_node(f))
    Binary(_, l, r) => {
      l.each_value_node(f)
      r.each_value_node(f)
    }
    _ => ()
  }
}

///|
/// 関数 name の i 番目（0 から）の引数が、参照の位置だけを使い、値を読まないか。
fn position_only(name : String, args : Array[Expr], i : Int32) -> Bool {
  match name {
    "OFFSET" | "INDEX" | "ISREF" => i == 0
    "ROW" | "COLUMN" | "ROWS" | "COLUMNS" | "AREAS" | "SHEETS" => true
    "CELL" =>
      i == 1 && !(args.get(0) is Some(Text(t)) && t.to_lower() == "contents")
    _ => false
  }
}

///|
/// 書かれたとおりに決まる参照か、その和（`(A1:B2,C3)`）か。
fn is_static_reference(e : Expr) -> Bool {
  match e {
    Union(xs) => xs.iter().all(is_static_reference)
    Paren(x) => is_static_reference(x)
    _ => static_ref(e) is Some(_)
  }
}

///|
/// 書かれたとおりに決まる参照（セル、範囲、それを `:` でつないだもの）の範囲。関数や名前を含めば None。
fn static_ref(e : Expr) -> RefUse? {
  match e {
    Cell(sheet, a) =>
      Some({
        sheet: ref_sheet(sheet),
        range: { start: a.to_cell_ref(), end: a.to_cell_ref(), },
      })
    Area(sheet, area) => {
      let (s, t) = area_bounds(area)
      Some({
        sheet: ref_sheet(sheet),
        range: hull({ start: s, end: s, }, { start: t, end: t, }),
      })
    }
    Ref3d(span, area) => {
      let (s, t) = area_bounds(area)
      Some({
        sheet: Span(span),
        range: hull({ start: s, end: s, }, { start: t, end: t, }),
      })
    }
    Paren(x) => static_ref(x)
    Binary(Range, l, r) =>
      match (static_ref(l), static_ref(r)) {
        (Some(a), Some(b)) if a.sheet == b.sheet =>
          Some({ sheet: a.sheet, range: hull(a.range, b.range), })
        _ => None
      }
    // 重ならない交差は #NULL! で、参照を作らない
    Binary(Intersect, l, r) =>
      match (static_ref(l), static_ref(r)) {
        (Some(a), Some(b)) if a.sheet == b.sheet =>
          overlap(a.range, b.range).map(o => { sheet: a.sheet, range: o, })
        _ => None
      }
    _ => None
  }
}

///|
/// 両側が同じシートの、書かれたとおりに決まる参照の交差か（重ならなくてもよい）。シートの綴りが違う
/// （`A1 S!B1` を S に書いた）交差は入れない。その中の参照は、each_node が両側とも依存として集める。
fn static_intersection(e : Expr) -> Bool {
  e is Binary(Intersect, l, r) &&
  static_ref(l) is Some(a) &&
  static_ref(r) is Some(b) &&
  a.sheet == b.sheet
}

///|
/// 2 つの範囲の重なり。重ならなければ None。
fn overlap(a : @core.Range, b : @core.Range) -> @core.Range? {
  let (a, b) = (hull(a, a), hull(b, b))
  let start : @core.CellRef = {
    row: @cmp.maximum(a.start.row, b.start.row),
    col: @cmp.maximum(a.start.col, b.start.col),
  }
  let end : @core.CellRef = {
    row: @cmp.minimum(a.end.row, b.end.row),
    col: @cmp.minimum(a.end.col, b.end.col),
  }
  if start.row > end.row || start.col > end.col {
    None
  } else {
    Some({ start, end, })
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
/// 式が使う定義された名前（出た順、重複なし、書かれた綴りのまま）。LET と LAMBDA が束縛した名前は入らない。
/// 名前で呼ぶ関数（名前の管理に置いた LAMBDA の `F(3)`）は入らない。それは unimplemented_functions に入る。
pub fn Expr::defined_names(self : Expr) -> Array[String] {
  // シートで絞った名前（SheetName）は sheet_names で別に返す
  let out : Array[String] = []
  self.each_free_name([], n => if !out.contains(n) { out.push(n) })
  out
}

///|
/// 式の中の、シートで絞った定義された名前 `Sheet1!名前`（シート名, 名前）を、重ねずに前から順に。シート名は書かれた
/// 綴りのまま。束縛した名前はシートで絞れないので、LET と LAMBDA の中でもそのまま返す。
pub fn Expr::sheet_names(self : Expr) -> Array[(String, String)] {
  let out : Array[(String, String)] = []
  fn go(e : Expr) -> Unit {
    match e {
      SheetName(s, n) => if !out.contains((s, n)) { out.push((s, n)) }
      Call(_, args) => args.each(go)
      Apply(f, args) => {
        go(f)
        args.each(go)
      }
      Unary(_, x) | Percent(x) | Paren(x) => go(x)
      Union(xs) => xs.each(go)
      Binary(_, l, r) => {
        go(l)
        go(r)
      }
      Number(_)
      | Text(_)
      | Bool(_)
      | Error(_)
      | Cell(_, _)
      | Area(_, _)
      | Ref3d(_, _)
      | Name(_)
      | External(_, _)
      | OptionalParam(_)
      | ArrayConst(_)
      | Missing
      | Structured(_) => ()
    }
  }
  go(self)
  out
}

///|
/// Excel が揮発性とする関数。Excel と同じく、ブックを開いたときに、保存された値を捨てて計算し直す
/// （Calc::recalc_missing）。volatile_functions に、xcel が評価で決まる参照として依存に覚える OFFSET を足したもの。
/// 根拠: Excel の再計算の文書の「The following Excel functions are volatile」の一覧（NOW、TODAY、RANDBETWEEN、OFFSET、
/// INDIRECT、引数によって INFO、CELL、SUMIF）（https://learn.microsoft.com/en-us/office/client-developer/excel/excel-recalculation 、
/// 2026-12-06 に読んだ）。RAND と RANDARRAY は一覧に無いが、volatile_functions にあるので開いたときも計算し直す。
/// FIXME: SUMIF が引数によって揮発性になる条件は文書に無く、入れていない。INFO と CELL は引数に依らず入れている
let excel_volatile_functions : Array[String] = [..volatile_functions, "OFFSET"]

///|
/// 式の文字が、Excel が揮発性とする関数の名前を含みうるか。式を読まずに綴りで粗く見る（大文字小文字を問わない）。
/// 名前やシート名に同じ綴りがあっても true になる。false なら、その式は Excel が揮発性とする関数を使わない。
pub fn text_may_be_excel_volatile(text : String) -> Bool {
  let t = text.to_upper()
  excel_volatile_functions.iter().any(f => t.contains(f))
}

///|
/// 式が、Excel が揮発性とする関数（excel_volatile_functions）を含むか。
pub fn Expr::is_excel_volatile(self : Expr) -> Bool {
  let mut v = false
  self.each_node(e => {
    if e is Call(name, _) && excel_volatile_functions.contains(name) {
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
/// 式が、評価するまで決まらない参照を作るか。OFFSET、こぼれた範囲の参照（`A1#`）、片側が関数か名前の `:`（`A1:INDEX(B:B,3)`）。
/// 作った範囲は評価のたびに Env の dynamic_ref で知らせる。範囲は引数の値だけで決まるので、
/// 引数の参照（references）と、前の評価で作った範囲を依存にすれば、毎回計算しなくてよい。
pub fn Expr::has_dynamic_refs(self : Expr) -> Bool {
  let mut d = false
  self.each_node(e => if is_dynamic_ref(e) { d = true })
  d
}

///|
fn is_dynamic_ref(e : Expr) -> Bool {
  // 構造化参照の範囲は表の今の形で決まる
  e is (Call("OFFSET" | "ANCHORARRAY", _) | Structured(_)) ||
  (e is Binary(Range, _, _) && static_ref(e) is None)
}

///|
/// 参照を返しうる関数。単一の値として使うと、範囲は暗黙の交差になり、交わらなければ #VALUE! になる。
let reference_functions : Array[String] = [
  "OFFSET", "INDEX", "INDIRECT", "XLOOKUP", "CHOOSE", "ANCHORARRAY",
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
