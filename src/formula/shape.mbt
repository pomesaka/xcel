///|
/// 式の形。式の相対の参照（`$` の無い行と列）を、式のセルからのずれで持つ。Excel が式を R1C1 で持つのと同じ考えで、
/// 下へ写した式のように同じ形の式は、セルが違っても等しい形になる。絶対の参照、名前、構造化参照は書かれたまま持つ。
/// 形のままでは評価できないので、`at` でセルの位置の式に戻してから使う。
///
/// WHY: 実際のブックで 6,091 の式が 13 の形にまとまり、式ごとに木を持つと約 5.5MB だった（2026-12-06）。
/// 形を 1 つずつ共有すれば、式のセルは（形, 位置）だけを持てばよい。
///
/// ずれは負にもなる（上の行を指す式）。Expr::shift と違い、シートの外へ出ても #REF! にしない。
/// 正しく読めた式を、読んだ位置で of にしてから同じ位置で at に戻すと、元の式と等しい。
pub struct FormulaShape {
  priv relative : Expr
  /// 戻した式を綴りに直して読み直すと、同じ木になるか（ShapeTable::guess が最初の 1 回だけ確かめる）
  priv mut reprint : Reprint
}

///|
/// 戻した式を綴りに直して読み直したときの木。
priv enum Reprint {
  /// まだ確かめていない
  Unchecked
  /// 戻した式と同じ木になった
  Same
  /// 違う木になった。この形では、綴りが同じでも読むのを省かない
  Differs
}

///|
/// at のセルに書かれた式 e の形。
pub fn FormulaShape::of(e : Expr, at : @core.CellRef) -> FormulaShape {
  { relative: offset_refs(e, -at.row, -at.col), reprint: Unchecked, }
}

///|
/// at のセルに置いた式。
pub fn FormulaShape::at(self : FormulaShape, at : @core.CellRef) -> Expr {
  offset_refs(self.relative, at.row, at.col)
}

///|
/// 式の形の置き場。同じ形を 1 つにまとめる。
/// WHY 形の木を作ってから引かない: 引くたびに式ごとに形の木を作ると、Calc::new が約 10% 遅くなった（calc-bench、
/// 2026-12-06）。ここでは、セルの式の木を、ずれを足しながらハッシュして比べ、無いときだけ形の木を作る。
pub struct ShapeTable {
  priv buckets : Map[Int32, Array[FormulaShape]]
  /// 列ごとに、最後に引いた形。下へ写した式は、同じ列の上のセルと同じ形なので、ハッシュする前に比べる
  priv last_in_col : Array[FormulaShape?]
}

///|
pub fn ShapeTable::new() -> ShapeTable {
  { buckets: Map([]), last_in_col: [], }
}

///|
/// 式を読まずに、at のセルの綴り text の式と形を当てる。同じ列で最後に引いた形を at に戻し、綴りに直して text と同じなら
/// それを返す。当たらなければ None（呼ぶ側が読んで intern する）。
/// WHY: 下へ写した式は同じ列の上のセルと同じ形で、戻して綴りに直すほうが読むより軽い。実際のブックの共有の式の組の残り
/// 5,518 セルで、読むのが 16.9ms、戻して綴りに直して比べるのが 5.0ms だった（2026-12-06）。
/// 綴りが同じでも、読み直した木が戻した木と同じとは限らないので、形ごとに最初の 1 回だけ読んで比べ、違えば
/// その形では当てない（Reprint::Differs）。
/// 当てるのは同じ列の形だけなので、戻した式の列はシートの外へ出ない。行が上へ出た式は綴りが違うので当たらない。
pub fn ShapeTable::guess(
  self : ShapeTable,
  text : String,
  at : @core.CellRef,
) -> (Expr, FormulaShape)? {
  let cols = self.last_in_col
  guard at.col < cols.length() && cols[at.col] is Some(f) else { return None }
  guard !(f.reprint is Differs) else { return None }
  let e = f.at(at)
  guard e.to_formula() == text else { return None }
  if f.reprint is Unchecked {
    let same = (parse(text) catch { _ => Missing }) == e
    f.reprint = if same { Same } else { Differs }
    guard same else { return None }
  }
  Some((e, f))
}

///|
/// at のセルに書かれた式 e の形。置き場に同じ形があればそれを、無ければ作って置いたものを返す。
pub fn ShapeTable::intern(
  self : ShapeTable,
  e : Expr,
  at : @core.CellRef,
) -> FormulaShape {
  let cols = self.last_in_col
  if at.col < cols.length() &&
    cols[at.col] is Some(f) &&
    same_shape(f.relative, e, -at.row, -at.col) {
    return f
  }
  let f = self.find_or_add(e, at)
  while cols.length() <= at.col {
    cols.push(None)
  }
  cols[at.col] = Some(f)
  f
}

///|
fn ShapeTable::find_or_add(
  self : ShapeTable,
  e : Expr,
  at : @core.CellRef,
) -> FormulaShape {
  let h = Hasher()
  hash_expr(e, h, -at.row, -at.col)
  let key = h.finalize()
  let bucket = match self.buckets.get(key) {
    Some(b) => b
    None => {
      let b = []
      self.buckets[key] = b
      b
    }
  }
  for f in bucket {
    if same_shape(f.relative, e, -at.row, -at.col) {
      return f
    }
  }
  let f = FormulaShape::of(e, at)
  bucket.push(f)
  f
}

///|
/// 形の数。
pub fn ShapeTable::length(self : ShapeTable) -> Int32 {
  let mut n = 0
  for _, b in self.buckets {
    n += b.length()
  }
  n
}

///|
/// e の相対の参照を (drow, dcol) ずらした木を混ぜる。配列の定数は大きさだけを混ぜる（等しさは same_shape で確かめるので、
/// ぶつかっても正しい）。
fn hash_expr(e : Expr, h : Hasher, drow : Int32, dcol : Int32) -> Unit {
  let go = (x : Expr) => hash_expr(x, h, drow, dcol)
  match e {
    Number(n) => {
      h.combine_int(1)
      h.combine_double(n)
    }
    Text(s) => {
      h.combine_int(2)
      h.combine_string(s)
    }
    Bool(b) => {
      h.combine_int(3)
      h.combine_bool(b)
    }
    Error(_) => h.combine_int(4)
    Cell(sheet, a) => {
      h.combine_int(5)
      hash_sheet(sheet, h)
      hash_addr(offset_addr(a, drow, dcol), h)
    }
    Area(sheet, area) => {
      h.combine_int(6)
      hash_sheet(sheet, h)
      hash_area(offset_area(area, drow, dcol), h)
    }
    Ref3d(span, area) => {
      h.combine_int(7)
      h.combine_string(span.first)
      h.combine_string(span.last)
      hash_area(offset_area(area, drow, dcol), h)
    }
    Name(n) => {
      h.combine_int(8)
      h.combine_string(n)
    }
    // 外部の参照とシートで絞った名前は、形の中で書かれたまま持つ（offset_refs）
    External(book, _) => {
      h.combine_int(20)
      h.combine_int(book)
    }
    SheetName(sheet, n) => {
      h.combine_int(21)
      h.combine_string(sheet)
      h.combine_string(n)
    }
    Unary(_, x) => {
      h.combine_int(9)
      go(x)
    }
    Percent(x) => {
      h.combine_int(10)
      go(x)
    }
    Binary(_, l, r) => {
      h.combine_int(11)
      go(l)
      go(r)
    }
    Call(name, args) => {
      h.combine_int(12)
      h.combine_string(name)
      args.each(go)
    }
    Apply(f, args) => {
      h.combine_int(13)
      go(f)
      args.each(go)
    }
    ArrayConst(rows) => {
      h.combine_int(14)
      h.combine_int(rows.length())
    }
    Paren(x) => {
      h.combine_int(15)
      go(x)
    }
    Union(xs) => {
      h.combine_int(16)
      xs.each(go)
    }
    OptionalParam(n) => {
      h.combine_int(17)
      h.combine_string(n)
    }
    Missing => h.combine_int(18)
    Structured(s) => {
      h.combine_int(19)
      if s.table is Some(t) {
        h.combine_string(t)
      }
    }
  }
}

///|
/// 形の木 rel が、e の相対の参照を (drow, dcol) ずらした木と等しいか。木を作らずに比べる。
fn same_shape(rel : Expr, e : Expr, drow : Int32, dcol : Int32) -> Bool {
  let go = (x : Expr, y : Expr) => same_shape(x, y, drow, dcol)
  let all = (xs : Array[Expr], ys : Array[Expr]) => {
    if xs.length() != ys.length() {
      return false
    }
    for i in 0..<xs.length() {
      if !go(xs[i], ys[i]) {
        return false
      }
    }
    true
  }
  match (rel, e) {
    (Cell(s1, a1), Cell(s2, a2)) =>
      s1 == s2 && a1 == offset_addr(a2, drow, dcol)
    (Area(s1, r1), Area(s2, r2)) =>
      s1 == s2 && r1 == offset_area(r2, drow, dcol)
    (Ref3d(p1, r1), Ref3d(p2, r2)) =>
      p1 == p2 && r1 == offset_area(r2, drow, dcol)
    (Unary(o1, x1), Unary(o2, x2)) => o1 == o2 && go(x1, x2)
    (Percent(x1), Percent(x2)) => go(x1, x2)
    (Binary(o1, l1, r1), Binary(o2, l2, r2)) =>
      o1 == o2 && go(l1, l2) && go(r1, r2)
    (Call(n1, a1), Call(n2, a2)) => n1 == n2 && all(a1, a2)
    (Apply(f1, a1), Apply(f2, a2)) => go(f1, f2) && all(a1, a2)
    (Paren(x1), Paren(x2)) => go(x1, x2)
    (Union(x1), Union(x2)) => all(x1, x2)
    // ずらす参照を持たない節は、そのまま比べる（外部の参照とシートで絞った名前は、形の中で書かれたまま持つ）
    (
      Number(_)
      | Text(_)
      | Bool(_)
      | Error(_)
      | Name(_)
      | External(_, _)
      | SheetName(_, _)
      | Structured(_)
      | OptionalParam(_)
      | ArrayConst(_)
      | Missing,
      _,
    ) => rel == e
    _ => false
  }
}

///|
fn hash_sheet(sheet : String?, h : Hasher) -> Unit {
  match sheet {
    Some(s) => h.combine_string(s)
    None => h.combine_unit()
  }
}

///|
fn hash_addr(a : CellAddr, h : Hasher) -> Unit {
  h.combine_int(a.row)
  h.combine_int(a.col)
  h.combine_bool(a.row_abs)
  h.combine_bool(a.col_abs)
}

///|
fn hash_area(area : AreaRef, h : Hasher) -> Unit {
  match area {
    Cells(a, b) => {
      h.combine_int(0)
      hash_addr(a, h)
      hash_addr(b, h)
    }
    Cols(a, b) => {
      h.combine_int(1)
      hash_line(a, h)
      hash_line(b, h)
    }
    Rows(a, b) => {
      h.combine_int(2)
      hash_line(a, h)
      hash_line(b, h)
    }
  }
}

///|
fn hash_line(l : LineRef, h : Hasher) -> Unit {
  h.combine_int(l.index)
  h.combine_bool(l.abs)
}

///|
/// 相対の行を drow、列を dcol ずらす。範囲の外へ出ても #REF! にしない（FormulaShape だけが使う）。
/// 外部の参照は、相対の番地を持っていてもずらさず、書かれたまま持つ。形が同じになるのは綴りまで同じ式だけになるが、
/// 戻した式は元と同じになる（外部の参照を使う式は少ない）
fn offset_refs(e : Expr, drow : Int32, dcol : Int32) -> Expr {
  if drow == 0 && dcol == 0 {
    return e
  }
  let go = (x : Expr) => offset_refs(x, drow, dcol)
  // 相対の参照を含まない部分木は写さずに返す（作る木を小さくする）
  let same = (x : Expr, y : Expr) => physical_equal(x, y)
  let all_same = (xs : Array[Expr], ys : Array[Expr]) => {
    for i in 0..<xs.length() {
      if !same(xs[i], ys[i]) {
        return false
      }
    }
    true
  }
  match e {
    Cell(sheet, a) =>
      if (a.row_abs || drow == 0) && (a.col_abs || dcol == 0) {
        e
      } else {
        Cell(sheet, offset_addr(a, drow, dcol))
      }
    Area(sheet, area) => Area(sheet, offset_area(area, drow, dcol))
    Ref3d(span, area) => Ref3d(span, offset_area(area, drow, dcol))
    Unary(op, x) => {
      let y = go(x)
      if same(x, y) {
        e
      } else {
        Unary(op, y)
      }
    }
    Percent(x) => {
      let y = go(x)
      if same(x, y) {
        e
      } else {
        Percent(y)
      }
    }
    Binary(op, l, r) => {
      let (l2, r2) = (go(l), go(r))
      if same(l, l2) && same(r, r2) {
        e
      } else {
        Binary(op, l2, r2)
      }
    }
    Call(name, args) => {
      let args2 = args.map(go)
      if all_same(args, args2) {
        e
      } else {
        Call(name, args2)
      }
    }
    Apply(f, args) => {
      let (f2, args2) = (go(f), args.map(go))
      if same(f, f2) && all_same(args, args2) {
        e
      } else {
        Apply(f2, args2)
      }
    }
    Paren(x) => {
      let y = go(x)
      if same(x, y) {
        e
      } else {
        Paren(y)
      }
    }
    Union(xs) => {
      let ys = xs.map(go)
      if all_same(xs, ys) {
        e
      } else {
        Union(ys)
      }
    }
    Number(_)
    | Text(_)
    | Bool(_)
    | Error(_)
    | Name(_)
    | External(_, _)
    | SheetName(_, _)
    | Structured(_)
    | OptionalParam(_)
    | ArrayConst(_)
    | Missing => e
  }
}

///|
fn offset_addr(a : CellAddr, drow : Int32, dcol : Int32) -> CellAddr {
  {
    ..a,
    row: if a.row_abs {
      a.row
    } else {
      a.row + drow
    },
    col: if a.col_abs {
      a.col
    } else {
      a.col + dcol
    },
  }
}

///|
fn offset_area(area : AreaRef, drow : Int32, dcol : Int32) -> AreaRef {
  match area {
    Cells(a, b) => Cells(offset_addr(a, drow, dcol), offset_addr(b, drow, dcol))
    Cols(a, b) => Cols(offset_line(a, dcol), offset_line(b, dcol))
    Rows(a, b) => Rows(offset_line(a, drow), offset_line(b, drow))
  }
}

///|
fn offset_line(l : LineRef, d : Int32) -> LineRef {
  if l.abs {
    l
  } else {
    { ..l, index: l.index + d, }
  }
}
