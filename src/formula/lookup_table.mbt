///|
/// 検索の関数（VLOOKUP、HLOOKUP、LOOKUP、MATCH、XLOOKUP、XMATCH）が範囲を読む形。参照は丸ごと値の並びにせず、
/// 探す 1 列か 1 行と、見つけたセルだけを読む。同じ表を引く式が多いブックで、引くたびに表の全部を読まないため
/// （POI の StructuredRefs-lots-with-lookups.xlsx は 3799 行 × 14 列の表を 3264 回引き、計算の 9 割を表を並びに
/// することに使っていた）。形は materialize と同じ（shaped_range）で、列全体はシートの大きさで切る。
/// 持ち上げの最中（ctx.grids が Some）は、同じ範囲を何度も引くので、1 回だけ並びにして控える materialize を使う。
priv enum Table {
  /// 参照。シート、形にした範囲、シートの大きさ
  SheetCells(Ctx, String, @core.Range, Extent)
  /// 配列か、並びにした範囲
  Grid(Array[Array[@core.Value]])
}

///|
/// 検索の関数の範囲の引数。
fn table_arg(args : Array[Expr], i : Int32, ctx : Ctx) -> Table raise Fail {
  table_of(eval(args[i], ctx), ctx)
}

///|
fn table_of(v : Val, ctx : Ctx) -> Table raise Fail {
  match v {
    Ref(s, r) if ctx.grids is None =>
      SheetCells(
        ctx,
        s,
        shaped_range(ctx, s, r),
        (ctx.env.sheet_extent)(s).unwrap_or({ rows: 0, cols: 0, }),
      )
    v => Grid(grid(v, ctx))
  }
}

///|
fn Table::height(self : Table) -> Int32 {
  match self {
    SheetCells(_, _, r, _) => r.end.row - r.start.row + 1
    Grid(rows) => rows.length()
  }
}

///|
fn Table::width(self : Table) -> Int32 {
  match self {
    SheetCells(_, _, r, _) => r.end.col - r.start.col + 1
    Grid(rows) => rows[0].length()
  }
}

///|
/// 左上から 0 で数えた i 行 j 列の値。
fn Table::at(self : Table, i : Int32, j : Int32) -> @core.Value {
  match self {
    SheetCells(ctx, s, r, ext) =>
      shaped_value(ctx, s, ext, { row: r.start.row + i, col: r.start.col + j, })
    Grid(rows) => rows[i][j]
  }
}

///|
/// j 列目の値の並び。
fn Table::column(self : Table, j : Int32) -> Array[@core.Value] {
  Array::makei(self.height(), i => self.at(i, j))
}

///|
/// i 行目の値の並び。
fn Table::row(self : Table, i : Int32) -> Array[@core.Value] {
  Array::makei(self.width(), j => self.at(i, j))
}

///|
/// 1 行か 1 列なら、値の並びと向き（縦なら true。1 つのセルは縦）。2 次元なら None（vector_of と同じ決まり）。
fn Table::vector(self : Table) -> (Array[@core.Value], Bool)? {
  self
  .orientation()
  .map(vertical => {
    (if vertical { self.column(0) } else { self.row(0) }, vertical)
  })
}

///|
/// 1 列なら true（1 つのセルも）、1 行なら false、2 次元なら None。並びにせずに vector の向きを決める。
fn Table::orientation(self : Table) -> Bool? {
  if self.width() == 1 {
    Some(true)
  } else if self.height() == 1 {
    Some(false)
  } else {
    None
  }
}

///|
/// 完全一致で探す 1 列か 1 行の索引。値から、その値が最初に現れた位置（0 から）を引く。lookup_index の mode 0 と
/// 同じ答えを、並びをなめずに返す。数値は 15 桁に丸め、文字列は小文字にして比べる（compare と text_compare と同じ）。
/// 空のセルとエラーは載せない（mode 0 では一致しない）。
/// 1 回の計算の間だけ、計算する側（Env::column_index）が範囲ごとに控える。
pub struct ColumnIndex {
  priv first : Map[IndexKey, Int32]
}

///|
#derive(Eq, Hash)
priv enum IndexKey {
  Num(Double)
  Txt(String)
  Boo(Bool)
}

///|
fn index_key(v : @core.Value) -> IndexKey? {
  match v {
    // -0 と 0 を同じキーにする
    Number(x) => Some(Num(@core.round15(x) + 0.0))
    Text(t) => Some(Txt(t.to_lower()))
    Bool(b) => Some(Boo(b))
    Empty | Error(_) => None
  }
}

///|
fn ColumnIndex::of(items : Array[@core.Value]) -> ColumnIndex {
  let first = Map([])
  for i, v in items {
    if index_key(v) is Some(k) && !first.contains(k) {
      first[k] = i
    }
  }
  { first, }
}

///|
/// lookup の位置。ワイルドカードの文字（* ? ~）を含む文字列は引けないので、呼ぶ側が並びをなめる。
fn ColumnIndex::find(self : ColumnIndex, lookup : @core.Value) -> Int32? {
  index_key(lookup).bind(k => self.first.get(k))
}

///|
/// 1 行目か 1 列目（vertical なら列）で、lookup と完全一致する最初の位置を索引で引く。検索の関数が完全一致で探す
/// ときは、どれもここを通す。表がシートの範囲で、計算する側が索引を控える（Env::column_index）なら Some(位置か None)、
/// 引けないなら None を返し、呼ぶ側が並びをなめる。wildcards が真なら文字列のワイルドカード（* ? ~）を効かせる
/// 探し方（MATCH、VLOOKUP）で、その文字を含む文字列は索引で引けない。
fn Table::indexed_exact(
  self : Table,
  vertical : Bool,
  lookup : @core.Value,
  wildcards~ : Bool,
) -> Int32?? {
  guard self is SheetCells(ctx, s, r, _) &&
    ctx.env.column_index is Some(memo) &&
    !(wildcards && lookup is Text(p) && p.contains_any(chars="*?~")) else {
    return None
  }
  let end : @core.CellRef = if vertical {
    { row: r.end.row, col: r.start.col, }
  } else {
    { row: r.start.row, col: r.end.col, }
  }
  let keys = () => if vertical { self.column(0) } else { self.row(0) }
  Some(
    memo(s, { start: r.start, end, }, () => ColumnIndex::of(keys())).find(
      lookup,
    ),
  )
}

///|
/// 1 行目か 1 列目（vertical なら列）で lookup を探す。mode は lookup_index と同じ。
fn Table::find_key(
  self : Table,
  vertical : Bool,
  lookup : @core.Value,
  mode : Int32,
) -> Int32? {
  if mode == 0 &&
    self.indexed_exact(vertical, lookup, wildcards=true) is Some(found) {
    return found
  }
  lookup_index(
    lookup,
    if vertical {
      self.column(0)
    } else {
      self.row(0)
    },
    mode,
  )
}
