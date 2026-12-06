///|
/// 1 つのセルから並べ替えるときに推す範囲（Excel の「アクティブ セル領域」）と、1 行目が見出しか。
/// 画面は読み込んだ塊のセルしか持たないので、サーバーが GET /api/region で返す。

///|
/// セルに値か式があるか。式の結果が空の文字でも、値のあるセルと数える（Excel と同じ）。
fn filled(sheet : @core.Sheet, row : Int32, col : Int32) -> Bool {
  if row < 0 || col < 0 || row >= @core.MAX_ROWS || col >= @core.MAX_COLS {
    return false
  }
  match sheet.get({ row, col, }) {
    Some(c) => c.formula is Some(_) || !(c.value is Empty)
    None => false
  }
}

///|
/// at を含み、空の行と列で囲まれた範囲。斜めに接するセルもつなぐ（Excel と同じ）。
/// at の周りに値が無ければ at だけ。
pub fn current_region(sheet : @core.Sheet, at : @core.CellRef) -> @core.Range {
  let mut r0 = at.row
  let mut c0 = at.col
  let mut r1 = at.row
  let mut c1 = at.col
  let row_has = fn(r : Int32, c0 : Int32, c1 : Int32) {
    for c in c0..<=c1 {
      if filled(sheet, r, c) {
        return true
      }
    }
    false
  }
  let col_has = fn(c : Int32, r0 : Int32, r1 : Int32) {
    for r in r0..<=r1 {
      if filled(sheet, r, c) {
        return true
      }
    }
    false
  }
  let mut grew = true
  while grew {
    grew = false
    // 隣の行と列を、斜めの角まで含めて見る
    if r0 > 0 && row_has(r0 - 1, c0 - 1, c1 + 1) {
      r0 -= 1
      grew = true
    }
    if r1 < @core.MAX_ROWS - 1 && row_has(r1 + 1, c0 - 1, c1 + 1) {
      r1 += 1
      grew = true
    }
    if c0 > 0 && col_has(c0 - 1, r0 - 1, r1 + 1) {
      c0 -= 1
      grew = true
    }
    if c1 < @core.MAX_COLS - 1 && col_has(c1 + 1, r0 - 1, r1 + 1) {
      c1 += 1
      grew = true
    }
  }
  { start: { row: r0, col: c0, }, end: { row: r1, col: c1, }, }
}

///|
/// 範囲 r の 1 行目を見出しとして推すか。2 行以上あり、1 行目のセルが全部、文字だけ（式でない）で埋まっていて、
/// どれかの列で 2 行目が文字でない値（数、真偽値、エラー）か、2 行目と書式が違えば見出しとする。
/// Excel も、1 行目と 2 行目の値の種類と書式の違いで推す。
pub fn guess_header(sheet : @core.Sheet, r : @core.Range) -> Bool {
  if r.start.row >= r.end.row {
    return false
  }
  let mut differs = false
  for c in r.start.col..<=r.end.col {
    guard sheet.get({ row: r.start.row, col: c, })
      is Some({ value: Text(_), formula: None, style: head_style, .. }) else {
      return false
    }
    // 2 行目の空のセルは比べない
    if sheet.get({ row: r.start.row + 1, col: c, }) is Some(b) &&
      filled(sheet, r.start.row + 1, c) &&
      (!(b.value is Text(_)) || b.style != head_style) {
      differs = true
    }
  }
  differs
}
