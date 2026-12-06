///|
/// 式を打っている途中に、矢印キーか格子を押して参照を差し込む（Excel の「参照」の入力）。Shift を押しながらか
/// ドラッグで範囲にし、F4 で caret の参照の `$` を回す。差し込める位置かと `$` の回し方は src/view/formula_edit.mbt。
/// FIXME: 別のシートのタブを押して、ほかのシートのセルを指すことは、まだできない

///|
/// 差し込んでいる参照。start と end は式の文字の中の位置（UTF-16）で、anchor は範囲の起点、corner は動かす角。
priv struct PointEdit {
  start : Int32
  end : Int32
  anchor : (Int32, Int32)
  corner : (Int32, Int32)
}

///|
/// 差し込む参照の綴り。1 つのセルなら `B3`、範囲なら左上と右下の `B3:C5`。
fn point_address(anchor : (Int32, Int32), corner : (Int32, Int32)) -> String {
  let r0 = @cmp.minimum(anchor.0, corner.0)
  let c0 = @cmp.minimum(anchor.1, corner.1)
  let r1 = @cmp.maximum(anchor.0, corner.0)
  let c1 = @cmp.maximum(anchor.1, corner.1)
  if r0 == r1 && c0 == c1 {
    address(r0, c0)
  } else {
    address(r0, c0) + ":" + address(r1, c1)
  }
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
/// 参照を anchor から corner の範囲にして、式の start から end を置き換える。
fn place_point(
  app : App,
  sv : SheetView,
  start : Int32,
  end : Int32,
  anchor : (Int32, Int32),
  corner : (Int32, Int32),
) -> Unit {
  let text = input_text_now()
  let addr = point_address(anchor, corner)
  let next = text.view(end_offset=start).to_string() +
    addr +
    text.view(start_offset=end).to_string()
  set_input_text_caret(next, start + addr.length())
  app.point = Some({ start, end: start + addr.length(), anchor, corner, })
  show_cell(app, sv, corner.0, corner.1)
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
    set_input_text_caret(next, at)
    app.point = None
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
  guard app.point_keys &&
    point_at(app.point, text, caret) is Some((start, end, cur)) else {
    return false
  }
  let (anchor, corner) = next_point(cur, app.sel.cursor, shift, p => {
    (step_index(sv.rows, p.0, dr), step_index(sv.cols, p.1, dc))
  })
  place_point(app, sv, start, end, anchor, corner)
  true
}

///|
/// 矢印で動かした後の (起点, 角)。差し込みを始めるときは打っているセル cursor から動かし、続けるときは前の角から
/// 動かす。Shift なら続けている参照の起点を残して範囲にし、そうでなければ 1 つのセルにする。step は 1 つ動かす。
fn next_point(
  cur : PointEdit?,
  cursor : (Int32, Int32),
  shift : Bool,
  step : ((Int32, Int32)) -> (Int32, Int32),
) -> ((Int32, Int32), (Int32, Int32)) {
  let corner = step(cur.map(p => p.corner).unwrap_or(cursor))
  let anchor = match cur {
    Some(p) if shift => p.anchor
    _ => corner
  }
  (anchor, corner)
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
  let text = input_text_now()
  guard point_at(app.point, text, input_caret()) is Some((start, end, cur)) else {
    return false
  }
  let anchor = match cur {
    Some(p) if widen => p.anchor
    _ => (r, c)
  }
  if widen && cur is None {
    return false
  }
  place_point(app, sv, start, end, anchor, (r, c))
  true
}
