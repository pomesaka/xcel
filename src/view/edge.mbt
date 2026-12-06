///|
/// ⌘矢印（Excel の Ctrl+矢印）で動く先。画面は読み込んだ塊のセルしか持たないので、サーバーが GET /api/edge で返す。

///|
/// ⌘矢印の向き。GET /api/edge の dir の文字（name）と、行と列の 1 歩（step）の対応はここだけに置く。
#derive(Eq, Debug)
pub(all) enum EdgeDir {
  Up
  Down
  Left
  Right
}

///|
/// dir の文字（up、down、left、right）から。ほかの文字は None。
pub fn EdgeDir::parse(s : String) -> EdgeDir? {
  match s {
    "up" => Some(Up)
    "down" => Some(Down)
    "left" => Some(Left)
    "right" => Some(Right)
    _ => None
  }
}

///|
/// dir の文字。parse の逆。
pub fn EdgeDir::name(self : EdgeDir) -> String {
  match self {
    Up => "up"
    Down => "down"
    Left => "left"
    Right => "right"
  }
}

///|
/// (行, 列) の 1 歩。
pub fn EdgeDir::step(self : EdgeDir) -> (Int32, Int32) {
  match self {
    Up => (-1, 0)
    Down => (1, 0)
    Left => (0, -1)
    Right => (0, 1)
  }
}

///|
/// at から dir の向きへ、値の端まで動いた先。Excel と同じく、at と隣が両方とも値のあるセルなら
/// 値の続く最後のセルへ、そうでなければ次に値のあるセルへ動き、無ければシートの端へ。非表示の行と列は無いものとして飛ばす。
/// 動けなければ at。結合は左上の値を結合の全部のセルの値とみなし、at が結合の中なら、向きの側の結合の端から探す。
/// 行き先が結合の中なら、そのセルを返す（左上に寄せるのは画面）。
pub fn edge(
  sheet : @core.Sheet,
  at : @core.CellRef,
  dir : EdgeDir,
) -> @core.CellRef {
  let on_rows = dir is (Up | Down)
  let d = match dir.step() {
    (dr, 0) => dr
    (_, dc) => dc
  }
  let n = if on_rows { @core.MAX_ROWS } else { @core.MAX_COLS }
  let hidden = fn(i : Int32) {
    if on_rows {
      sheet.row_hidden(i)
    } else {
      sheet.column_hidden(i)
    }
  }
  // at が結合の中なら、向きの側の端から探す
  let given = at
  let at : @core.CellRef = match sheet.merge_at(at) {
    Some(m) =>
      if on_rows {
        { row: if d > 0 { m.end.row } else { m.start.row }, col: at.col, }
      } else {
        { row: at.row, col: if d > 0 { m.end.col } else { m.start.col }, }
      }
    None => at
  }
  // 探す行か列に掛かる結合だけを先に選んでおく（セルごとに全部の結合を見ると、結合の多いシートで遅い）
  let crossing = sheet
    .merges()
    .filter(m => {
      if on_rows {
        m.start.col <= at.col && at.col <= m.end.col
      } else {
        m.start.row <= at.row && at.row <= m.end.row
      }
    })
  let place = fn(i : Int32) -> @core.CellRef {
    if on_rows {
      { row: i, col: at.col, }
    } else {
      { row: at.row, col: i, }
    }
  }
  let has = fn(i : Int32) {
    let p = place(i)
    let p = match crossing.search_by(m => m.contains(p)) {
      Some(k) => crossing[k].start
      None => p
    }
    filled(sheet, p.row, p.col)
  }
  let next = fn(i : Int32) -> Int32? {
    let mut j = i + d
    while j >= 0 && j < n && hidden(j) {
      j += d
    }
    if j < 0 || j >= n {
      None
    } else {
      Some(j)
    }
  }
  // 値のあるセルが来うる番号の範囲。この外を空のまま 1 つずつ進むと、100 万行を歩くことがある
  let (lo, hi) = match sheet.used_range() {
    Some(r) =>
      if on_rows {
        (r.start.row, r.end.row)
      } else {
        (r.start.col, r.end.col)
      }
    None => (n, -1)
  }
  let from = if on_rows { at.row } else { at.col }
  guard next(from) is Some(first) else { return given }
  if has(from) && has(first) {
    let mut cur = first
    while next(cur) is Some(j) && has(j) {
      cur = j
    }
    return place(cur)
  }
  let mut cur = first
  while !has(cur) {
    if (d > 0 && cur > hi) || (d < 0 && cur < lo) {
      // この先に値は無い。シートの端の、見える最後の番号へ
      let mut j = if d > 0 { n - 1 } else { 0 }
      while j != cur && hidden(j) {
        j -= d
      }
      return place(j)
    }
    match next(cur) {
      Some(j) => cur = j
      None => break
    }
  }
  place(cur)
}
