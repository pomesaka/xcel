///|
/// 式を打っている途中に、矢印キーか格子を押して参照を差し込む（Excel の「参照」の入力）。Shift を押しながらか
/// ドラッグで範囲にし、F4 で caret の参照の `$` を回す。差し込める位置かと `$` の回し方は src/view/formula_edit.mbt。
/// FIXME: 別のシートのタブを押して、ほかのシートのセルを指すことは、まだできない
// PointEdit と PointPlace の derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出るので #warnings で止める）

///|
/// 差し込んでいる参照。start と end は式の文字の中の位置（UTF-16）で、anchor は範囲の起点、corner は動かす角。
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct PointEdit {
  start : Int32
  end : Int32
  anchor : @core.CellRef
  corner : @core.CellRef
}

///|
/// 次に差し込むもの。式の start から end を、anchor から corner の範囲の参照で置き換える。
/// PointEdit と違い、end は置き換える前の式の位置。
#warnings("-unused_value")
#derive(Eq, Debug)
priv struct PointPlace {
  start : Int32
  end : Int32
  anchor : @core.CellRef
  corner : @core.CellRef
}

///|
/// 差し込む参照の綴り。1 つのセルなら `B3`、範囲なら左上と右下の `B3:C5`。
fn point_address(anchor : @core.CellRef, corner : @core.CellRef) -> String {
  @core.Range::spanning(anchor, corner).to_a1()
}

///|
/// 差し込みを続けるか、新しく始めるときの位置。続けるのは、前に差し込んだ参照のすぐ後ろに caret があるとき。
/// 新しく始めるのは、caret が参照を差し込める位置（@view.ref_insert_point）にあるとき。どちらでもなければ None。
fn point_at(
  point : PointEdit?,
  text : String,
  caret : Int32,
) -> (Int32, Int32, PointEdit?)? {
  match point {
    Some(p) if p.end == caret => Some((p.start, p.end, Some(p)))
    _ if @view.ref_insert_point(text, caret) => Some((caret, caret, None))
    _ => None
  }
}

///|
/// 式 text を place のとおりに置き換えた式と、差し込んだ参照。caret は参照の後ろ（end）。
fn splice_point(text : String, place : PointPlace) -> (String, PointEdit) {
  let { start, end, anchor, corner, } = place
  let addr = point_address(anchor, corner)
  (
    text.exact_view(end=start).to_owned() +
    addr +
    text.exact_view(start=end).to_owned(),
    { start, end: start + addr.length(), anchor, corner, },
  )
}

///|
/// place のとおりに式を置き換え、動かす角を見せる。
fn place_point(app : App, sv : SheetView, place : PointPlace) -> Unit {
  let (next, point) = splice_point(input_text_now(), place)
  put_typed(app, next, point.end)
  app.update_typing(t => t.pointed(Some(point)))
  show_cell(app, sv, place.corner)
  schedule(app)
}

///|
/// 編集中のキー。矢印で参照を差し込むか動かし（Shift で範囲を広げる）、F4 で caret の参照の `$` を回す。
/// 受けたら true。
fn point_key(app : App, sv : SheetView, key : String, shift : Bool) -> Bool {
  let text = input_text_now()
  let caret = input_caret()
  if key == "F4" {
    guard @view.cycle_absolute(text, caret) is Some((next, at)) else {
      return false
    }
    put_typed(app, next, at)
    app.update_typing(t => t.pointed(None))
    schedule(app)
    return true
  }
  let (dr, dc) = match key {
    "ArrowUp" => (-1, 0)
    "ArrowDown" => (1, 0)
    "ArrowLeft" => (0, -1)
    "ArrowRight" => (0, 1)
    _ => return false
  }
  guard app.typing() is Some(t) &&
    arrow_point(
      t.place is Cell(arrows=Point),
      t.point,
      text,
      caret,
      app.sel.cursor,
      shift,
      p => step_cell(sv.rows, sv.cols, p, dr, dc),
    )
    is Some(place) else {
    return false
  }
  place_point(app, sv, place)
  true
}

///|
/// 矢印で差し込む参照のセル p を、(dr, dc) の向きへ 1 つ動かした先。非表示の行と列は飛ばし、端の外へは出ない（step_index）。
fn step_cell(
  rows : Axis,
  cols : Axis,
  p : @core.CellRef,
  dr : Int32,
  dc : Int32,
) -> @core.CellRef {
  { row: step_index(rows, p.row, dr), col: step_index(cols, p.col, dc), }
}

///|
/// 編集中の矢印で差し込むもの。矢印で差し込むのは、セルに打って始めた編集
/// （point_keys。F2 とダブルクリックと数式バーでは、矢印は caret を動かす）で、差し込める位置（point_at）のときだけ。
/// ほかは None（矢印はブラウザの既定の動きに任せる）。
fn arrow_point(
  point_keys : Bool,
  point : PointEdit?,
  text : String,
  caret : Int32,
  cursor : @core.CellRef,
  shift : Bool,
  step : (@core.CellRef) -> @core.CellRef,
) -> PointPlace? {
  guard point_keys && point_at(point, text, caret) is Some((start, end, cur)) else {
    return None
  }
  Some(next_point(start, end, cur, cursor, shift, step))
}

///|
/// 矢印で動かした後に、式の start から end を置き換えて差し込むもの。差し込みを始めるときは打っているセル cursor から動かし、続けるときは前の角から
/// 動かす。Shift なら続けている参照の起点を残して範囲にし、そうでなければ 1 つのセルにする。step は 1 つ動かす。
fn next_point(
  start : Int32,
  end : Int32,
  cur : PointEdit?,
  cursor : @core.CellRef,
  shift : Bool,
  step : (@core.CellRef) -> @core.CellRef,
) -> PointPlace {
  let corner = step(cur.map(p => p.corner).unwrap_or(cursor))
  let anchor = match cur {
    Some(p) if shift => p.anchor
    _ => corner
  }
  { start, end, anchor, corner, }
}

///|
/// 編集中に格子のセル (r, c) を押した。widen（Shift かドラッグ）なら差し込んでいる参照の範囲を広げ、
/// そうでなければ (r, c) を差し込む。差し込めない位置なら false（呼ぶ側は確定する）。
fn point_press(
  app : App,
  sv : SheetView,
  r : Int32,
  c : Int32,
  widen~ : Bool,
) -> Bool {
  guard app.typing() is Some(t) &&
    press_point(t.point, input_text_now(), input_caret(), r, c, widen~)
    is Some(place) else {
    return false
  }
  place_point(app, sv, place)
  true
}

///|
/// 編集中にセル (r, c) を押したときに差し込むもの。角は (r, c)。
/// widen（Shift かドラッグ）は、差し込んでいる参照の起点を残して広げ、差し込んでいる参照が無ければ None。
/// 差し込めない位置（point_at）も None。
fn press_point(
  point : PointEdit?,
  text : String,
  caret : Int32,
  r : Int32,
  c : Int32,
  widen~ : Bool,
) -> PointPlace? {
  guard point_at(point, text, caret) is Some((start, end, cur)) else {
    return None
  }
  let corner : @core.CellRef = { row: r, col: c, }
  match cur {
    Some(p) if widen => Some({ start, end, anchor: p.anchor, corner, })
    None if widen => None
    _ => Some({ start, end, anchor: corner, corner, })
  }
}
