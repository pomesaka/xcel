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
  if self.width() == 1 {
    Some((self.column(0), true))
  } else if self.height() == 1 {
    Some((self.row(0), false))
  } else {
    None
  }
}
