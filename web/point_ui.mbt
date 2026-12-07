///|
/// 式を打っている途中に、矢印キーか格子を押して参照を差し込む（Excel の「参照」の入力）。Shift を押しながらか
/// ドラッグで範囲にし、F4 で caret の参照の `$` を回す。差し込める位置かと `$` の回し方は src/view/formula_edit.mbt。
/// FIXME: 別のシートのタブを押して、ほかのシートのセルを指すことは、まだできない

///|
/// 差し込んでいる参照。start と end は式の文字の中の位置（UTF-16）で、anchor は範囲の起点、corner は動かす角。
// derive はテストの assert_eq だけが使う（本体のビルドでは使わないと出る）
#warnings("-unused_value")
#derive(Eq, Debug)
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
/// 式 text の start から end を、anchor から corner の範囲の参照に置き換えた式と、差し込んだ参照。caret は参照の後ろ（end）。
fn splice_point(
  text : String,
  start : Int32,
  end : Int32,
  anchor : (Int32, Int32),
  corner : (Int32, Int32),
) -> (String, PointEdit) {
  let addr = point_address(anchor, corner)
  (
    text.exact_view(end=start).to_owned() +
    addr +
    text.exact_view(start=end).to_owned(),
    { start, end: start + addr.length(), anchor, corner, },
  )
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
  let (next, point) = splice_point(input_text_now(), start, end, anchor, corner)
  put_typed(app, next, point.end)
  app.point = Some(point)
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
    put_typed(app, next, at)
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
  guard arrow_point(
      app.point_keys,
      app.point,
      text,
      caret,
      // FIXME: 差し込みの起点と角（PointEdit）が CellRef になったら、この変換を消す
      (app.sel.cursor.row, app.sel.cursor.col),
      shift,
      p => (step_index(sv.rows, p.0, dr), step_index(sv.cols, p.1, dc)),
    )
    is Some((start, end, anchor, corner)) else {
    return false
  }
  place_point(app, sv, start, end, anchor, corner)
  true
}

///|
/// 編集中の矢印で差し込む (置き換える始まり, 終わり, 起点, 角)。矢印で差し込むのは、セルに打って始めた編集
/// （point_keys。F2 とダブルクリックと数式バーでは、矢印は caret を動かす）で、差し込める位置（point_at）のときだけ。
/// ほかは None（矢印はブラウザの既定の動きに任せる）。
fn arrow_point(
  point_keys : Bool,
  point : PointEdit?,
  text : String,
  caret : Int32,
  cursor : (Int32, Int32),
  shift : Bool,
  step : ((Int32, Int32)) -> (Int32, Int32),
) -> (Int32, Int32, (Int32, Int32), (Int32, Int32))? {
  guard point_keys && point_at(point, text, caret) is Some((start, end, cur)) else {
    return None
  }
  let (anchor, corner) = next_point(cur, cursor, shift, step)
  Some((start, end, anchor, corner))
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
  guard press_point(app.point, input_text_now(), input_caret(), r, c, widen~)
    is Some((start, end, anchor)) else {
    return false
  }
  place_point(app, sv, start, end, anchor, (r, c))
  true
}

///|
/// 編集中にセル (r, c) を押したときに差し込む (置き換える始まり, 終わり, 起点)。角は (r, c)。
/// widen（Shift かドラッグ）は、差し込んでいる参照の起点を残して広げ、差し込んでいる参照が無ければ None。
/// 差し込めない位置（point_at）も None。
fn press_point(
  point : PointEdit?,
  text : String,
  caret : Int32,
  r : Int32,
  c : Int32,
  widen~ : Bool,
) -> (Int32, Int32, (Int32, Int32))? {
  guard point_at(point, text, caret) is Some((start, end, cur)) else {
    return None
  }
  match cur {
    Some(p) if widen => Some((start, end, p.anchor))
    None if widen => None
    _ => Some((start, end, (r, c)))
  }
}
