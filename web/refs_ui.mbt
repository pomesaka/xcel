///|
/// 式を打っている間、式の中の参照を色分けし、今のシートを指す参照の範囲を格子に同じ色の枠で描く。
/// 参照の読み方は @view.formula_refs。

///|
/// 参照の色。式の中で違う参照が出た順に回す。白地の editor と数式バーの上で読める濃さにした。
/// 選んだセルの枠（#1f7a4d）と見分けられるよう、緑を入れない。
/// どれも `#rrggbb` で書く（draw_ref_frames が後ろに透明度の 2 桁を足して薄く塗る）。
let ref_colors : Array[String] = [
  "#1a5fd0", "#c62828", "#7b1fa2", "#b45309", "#ad1457", "#0e7490", "#6d4c41",
]

///|
/// 色を付けた参照。color は ref_colors の位置。
priv struct ColoredRef {
  formula_ref : @view.FormulaRef
  color : Int32
}

///|
/// 参照に色を付ける。同じシートと範囲を指す参照は同じ色で、新しい参照は次の色。シート名は大文字小文字を区別しない。
/// FIXME: Excel の色の付け方（同じ範囲を同じ色にするか、`A1` と `Sheet1!A1` を同じと見るか）は実機で確かめていない
fn color_refs(refs : Array[@view.FormulaRef]) -> Array[ColoredRef] {
  let seen : Map[String, Int32] = Map([])
  refs.map(f => {
    let key = f.sheet.map(s => s.to_lower()).unwrap_or("") +
      "!" +
      f.range.to_a1()
    let color = match seen.get(key) {
      Some(k) => k
      None => {
        let k = seen.length() % ref_colors.length()
        seen.set(key, k)
        k
      }
    }
    { formula_ref: f, color, }
  })
}

///|
/// 今打っている式の参照。式を打っていなければ空。
fn editing_refs(app : App) -> Array[ColoredRef] {
  guard app.is_editing() else { return [] }
  let text = input_text_now()
  guard @view.is_formula_text(text) else { return [] }
  color_refs(@view.formula_refs(text))
}

///|
/// 格子に描く参照の枠。今のシートを指す参照（シート名が無いか、今のシートの名前）の範囲を、格子の行と列の数
/// （rows、cols）に切り詰めたもの。格子の外から始まる参照は入れない。(色, r0, c0, r1, c1)。
fn ref_frames(
  refs : Array[ColoredRef],
  sheet : String,
  rows : Int32,
  cols : Int32,
) -> Array[(Int32, Int32, Int32, Int32, Int32)] {
  refs.filter_map(cr => {
    let f = cr.formula_ref
    guard f.sheet.map(s => s.to_lower() == sheet.to_lower()).unwrap_or(true) &&
      f.range.start.row < rows &&
      f.range.start.col < cols else {
      return None
    }
    Some(
      (
        cr.color,
        f.range.start.row,
        f.range.start.col,
        @cmp.minimum(f.range.end.row, rows - 1),
        @cmp.minimum(f.range.end.col, cols - 1),
      ),
    )
  })
}

///|
/// 参照の範囲を格子に色の枠で描く（中は薄く塗る）。draw_selection の後に呼ぶ。
/// FIXME: 固定した行か列をまたぐ範囲は、draw_selection と同じく、固定の側とずれた 1 つの長方形で描く
fn draw_ref_frames(
  app : App,
  sv : SheetView,
  refs : Array[ColoredRef],
  vw : Double,
  vh : Double,
) -> Unit {
  let pos = scroll_pos()
  for fr in ref_frames(refs, sv.name, sv.rows.count(), sv.cols.count()) {
    let (k, r0, c0, r1, c1) = fr
    let x0 = col_x(sv, c0, pos[0])
    let y0 = row_y(sv, r0, pos[1])
    let x1 = col_x(sv, c1 + 1, pos[0])
    let y1 = row_y(sv, r1 + 1, pos[1])
    let color = ref_colors[k]
    let (cx, cy) = clip_origin(sv, r0, c0)
    clip_begin(app.ctx, cx, cy, vw - cx, vh - cy)
    fill_rect(app.ctx, x0, y0, x1 - x0, y1 - y0, color + "1f")
    stroke_rect(
      app.ctx,
      x0 + 1.0,
      y0 + 1.0,
      x1 - x0 - 1.0,
      y1 - y0 - 1.0,
      color,
      2.0,
    )
    clip_end(app.ctx)
  }
}

///|
/// editor と数式バーの文字の参照に色を付ける（式でなければ色を外す）。
fn paint_ref_text(refs : Array[ColoredRef]) -> Unit {
  let spans = Json::array(
    refs.map(cr => {
      Json::array([
        Json::number(cr.formula_ref.start.to_double()),
        Json::number(cr.formula_ref.end.to_double()),
        Json::string(ref_colors[cr.color]),
      ])
    }),
  )
  paint_input_spans(spans.stringify())
}
