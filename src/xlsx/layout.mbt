///|
/// 元の部品の中の 1 つの要素の位置（文字列の位置、UTF-16）。
/// 空の要素（`<x/>`）は close が None で、tag_end と end が同じ。
priv struct Span {
  start : Int32
  /// 開始タグの終わり（`>` の次）
  tag_end : Int32
  /// 終了タグの始まり
  mut close : Int32?
  /// 要素の終わり（終了タグの次）
  mut end : Int32
}

///|
/// 元の部品の中の `<c>` と、その直下の `<f>` の位置。
priv struct CellSpan {
  at : @core.CellRef
  span : Span
  mut formula : Span?
}

///|
priv struct RowSpan {
  row : Int32
  span : Span
  cells : Array[CellSpan]
}

///|
/// シートの部品の、sheetData と行と `<c>` の位置。read_sheet が読みながら埋める。
/// 書き戻しは、変えたセルの `<c>` だけを差し替え、ほかの文字は元のまま写す。
priv struct SheetLayout {
  mut src : String
  mut bom : Bool
  mut data : Span?
  rows : Array[RowSpan]
}

///|
fn SheetLayout::new() -> SheetLayout {
  { src: "", bom: false, data: None, rows: [], }
}

///|
fn SheetLayout::open_cell(
  self : SheetLayout,
  at : @core.CellRef,
  start : Int32,
  tag_end : Int32,
) -> Unit {
  guard self.rows.last() is Some(row) else { return }
  row.cells.push({
    at,
    span: { start, tag_end, close: None, end: tag_end, },
    formula: None,
  })
}

///|
fn SheetLayout::close_cell(self : SheetLayout, end : Int32) -> Unit {
  guard self.rows.last() is Some(row) && row.cells.last() is Some(c) else {
    return
  }
  c.span.end = end
}

///|
fn SheetLayout::open_formula(
  self : SheetLayout,
  start : Int32,
  tag_end : Int32,
) -> Unit {
  guard self.rows.last() is Some(row) && row.cells.last() is Some(c) else {
    return
  }
  c.formula = Some({ start, tag_end, close: None, end: tag_end, })
}

///|
fn SheetLayout::close_formula(self : SheetLayout, end : Int32) -> Unit {
  guard self.rows.last() is Some(row) &&
    row.cells.last() is Some({ formula: Some(f), .. }) else {
    return
  }
  f.end = end
}

///|
/// 直前の終了タグで、span の要素を閉じる。
fn SheetLayout::close_last(
  _self : SheetLayout,
  span : Span?,
  r : @xml.Reader,
) -> Unit {
  guard span is Some(s) else { return }
  s.close = Some(r.event_start())
  s.end = r.event_end()
}

///|
fn SheetLayout::slice(self : SheetLayout, start : Int32, end : Int32) -> String {
  self.src.unsafe_substring(start~, end~)
}
