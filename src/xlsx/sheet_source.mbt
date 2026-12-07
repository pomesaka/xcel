///|
/// 元の部品の中の 1 つの要素の位置（Src のバイトの位置）。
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
  /// 書き戻す位置。行と列の編集を当て直した後の位置で、列の編集で消えるセルは None（書き戻さない）
  to : @core.CellRef?
  span : Span
  mut formula : Span?
  /// 元の `<c>` が r を持つか。r の無い `<c>` の列は直前の `<c>` の次の列なので、前のセルを消すとずれる
  has_ref : Bool
}

///|
priv struct RowSpan {
  /// 書き戻す位置の行。行の編集を当て直すと、部品の中の行（from）と違う
  row : Int32
  /// 部品の中の行
  from : Int32
  span : Span
}

///|
/// シートの部品の、sheetData と行の位置。read_sheet が読みながら埋める。`<c>` の位置は row_cells で行ごとに取る。
/// 書き戻しは、変えたセルの `<c>` だけを差し替え、ほかの文字は元のまま写す。
priv struct SheetSource {
  mut src : Src
  mut bom : Bool
  /// 根の要素の名前の接頭辞（`x:worksheet` なら `x:`）。足す要素にも同じ接頭辞を付ける
  mut prefix : String
  mut data : Span?
  /// `<dimension>`
  mut dimension : Span?
  rows : Array[RowSpan]
  /// 書き戻す列を決める列の編集（当てた順）。セルの列が動かなければ空
  col_moves : Array[@core.LineEdit]
  /// 元の部品の根の直下の子。SheetSource::top が初めて要るときに 1 回だけ読む
  mut top : TopLevel?
}

///|
fn SheetSource::new() -> SheetSource {
  {
    src: { bytes: b"", },
    bom: false,
    prefix: "",
    data: None,
    dimension: None,
    rows: [],
    col_moves: [],
    top: None,
  }
}

///|
/// 元の部品の根の直下の子の位置。セルの外の書き直し（列、結合、オートフィルター、規則）がそれぞれ読み直さないよう、
/// 初めて要るときに 1 回だけ読む。src は set_src でだけ替え、そこで覚えた top も捨てる
fn SheetSource::top(
  self : SheetSource,
  part : String,
) -> TopLevel raise XlsxError {
  match self.top {
    Some(t) => t
    None => {
      let t = top_level(part, self.src)
      self.top = Some(t)
      t
    }
  }
}

///|
/// 部品の文字を替える。src と bom はここでだけ替え、覚えた top はここで捨てる（top は src から導いた値。埋めるのは top()）
fn SheetSource::set_src(
  self : SheetSource,
  bom : Bool,
  body : BytesView,
) -> Unit {
  self.src = { bytes: body, }
  self.bom = bom
  self.top = None
}

///|
/// 行の中の `<c>` と、その直下の `<f>` の位置。行の文字だけを読み直して取る。
/// WHY 読むときに全部のセルの位置を持たない: 書き換えるのは変わったセルを持つ行だけで、
/// 実際のブック（`<c>` が 42 万）では、全部のセルの位置が保存の最大常駐の半分ほどを占めていた。
fn SheetSource::row_cells(
  self : SheetSource,
  part : String,
  rs : RowSpan,
) -> Array[CellSpan] raise XlsxError {
  let out : Array[CellSpan] = []
  if rs.span.close is None {
    return out
  }
  let base = rs.span.start
  let r = self.src.sub(rs.span.start, rs.span.end).reader()
  let mut col = -1
  while true {
    let ev = r.next() catch { e => raise fail(part, "\{e}") }
    guard ev is Some(ev) else { break }
    let depth = r.depth()
    let start = base + r.event_start()
    let end = base + r.event_end()
    match ev {
      StartTag(tag) if parent_depth(tag, depth) == 1 &&
        tag_local(tag.name) == b"c" => {
        // r は部品の中の行（rs.from）と列を指す。行と列の編集を当て直したセルは、書き戻す位置に置く
        let orig = cell_ref(part, tag, rs.from, col)
        col = orig.col
        let to_col = if self.col_moves.is_empty() {
          Some(orig.col)
        } else {
          @core.whole_index_after(self.col_moves[:], Cols, orig.col)
        }
        out.push({
          to: to_col.map(c => { row: rs.row, col: c, }),
          span: { start, tag_end: end, close: None, end, },
          formula: None,
          has_ref: raw_attr(tag, b"r") is Some(_),
        })
      }
      StartTag(tag) if parent_depth(tag, depth) == 2 &&
        tag_local(tag.name) == b"f" =>
        if out.last() is Some(c) {
          c.formula = Some({ start, tag_end: end, close: None, end, })
        }
      EndTag(name~, ..) if depth == 1 && tag_local(name) == b"c" =>
        if out.last() is Some(c) {
          c.span.close = Some(start)
          c.span.end = end
        }
      EndTag(name~, ..) if depth == 2 && tag_local(name) == b"f" =>
        if out.last() is Some({ formula: Some(f), .. }) {
          f.close = Some(start)
          f.end = end
        }
      _ => ()
    }
  }
  out
}

///|
/// 直前の終了タグで、span の要素を閉じる。
fn close_span(span : Span?, r : @xml.Reader) -> Unit {
  guard span is Some(s) else { return }
  s.close = Some(r.event_start())
  s.end = r.event_end()
}

///|
fn SheetSource::slice(self : SheetSource, start : Int32, end : Int32) -> String {
  self.src.slice(start, end)
}
