///|
/// set の返事の hints。書き込みは変えず、終了コードも変えない知らせ。
/// 表の最後の行の下に set で行を書くと、上の行の書式（罫線、塗り、折り返し、揃え）が付かない。エージェントは書式を
/// 推して手で引き直しがちなので、書いたその場で insert-rows で写す手を知らせる。
/// `{"range": "A12:D12", "above": "A11:D11", "text"}`
#derive(Eq, Debug)
pub(all) struct SetHint {
  /// 書いた行の、書いたセルの左端から右端
  range : @core.Range
  /// すぐ上の行の同じ列
  above : @core.Range
  text : String
}

///|
pub fn SetHint::to_json(self : SetHint) -> Json {
  {
    "range": Json::string(self.range.to_a1()),
    "above": Json::string(self.above.to_a1()),
    "text": Json::string(self.text),
  }
}

///|
pub fn SetHint::of_json(j : Json) -> Result[SetHint, String] {
  guard j is Object(o) &&
    o.get("range") is Some(String(r)) &&
    @core.Range::parse(r) is Some(range) &&
    o.get("above") is Some(String(a)) &&
    @core.Range::parse(a) is Some(above) &&
    o.get("text") is Some(String(text)) else {
    return Err("hints の項目を読めない")
  }
  Ok({ range, above, text, })
}

///|
/// 書いたセル written（set の返事の written）から、上の行の書式が付いていない新しい行を拾う。行 r は、次の全部で当たる。
/// - r が 1 行目でない
/// - r に書いたセルは、どれも書く前に空で、書いた後に空でない
/// - r に書いたセルは、どれも書く前の書式が 0（本文で style や num_fmt を決めて書いても知らせる。表示の形式だけでは
///   上の行の罫線と塗りは付かない）
/// - r - 1 の、書いた左端から右端の列のどれかのセルに、罫線、塗り、折り返し、標準でない横か縦の揃えのどれかがある
pub fn set_hints(
  wb : @core.Workbook,
  sheet : @core.Sheet,
  written : Array[Written],
) -> Array[SetHint] {
  let rows : Map[Int32, Array[Written]] = Map([])
  for w in written {
    rows.get_or_init(w.at.row, () => []).push(w)
  }
  let style_at = (at : @core.CellRef) => {
    match sheet.get(at) {
      Some(c) => c.style
      None => 0
    }
  }
  let out : Array[SetHint] = []
  for row, ws in rows {
    guard row >= 1 else { continue }
    guard ws
      .iter()
      .all(w => w.before == Value(Empty) && w.after != Value(Empty)) else {
      continue
    }
    // 書く前の書式で見る。set は打った形（`30%`、改行）で書式を足すので、書いた後の書式では見分けられない
    guard ws.iter().all(w => w.style_before.unwrap_or(style_at(w.at)) == 0) else {
      continue
    }
    let first = ws.fold(init=@core.MAX_COLS, (m, w) => {
      if w.at.col < m {
        w.at.col
      } else {
        m
      }
    })
    let last = ws.fold(init=0, (m, w) => if w.at.col > m { w.at.col } else { m })
    let formatted = (0)
      .until(last - first + 1)
      .any(i => {
        let l = look_of(wb.styles, style_at({ row: row - 1, col: first + i, }))
        l.border != @core.Border::none() ||
        !(l.fill is NoFill) ||
        l.wrap ||
        l.horizontal != General ||
        l.vertical != Bottom
      })
    guard formatted else { continue }
    let range : @core.Range = {
      start: { row, col: first, },
      end: { row, col: last, },
    }
    let above : @core.Range = {
      start: { row: row - 1, col: first, },
      end: { row: row - 1, col: last, },
    }
    out.push({
      range,
      above,
      text: "\{range.to_a1()} は書式が無く、すぐ上の \{above.to_a1()} には書式（罫線、塗り、折り返し、揃え）がある。表の続きなら、書いた値を消してから insert-rows --sheet \{sheet.name()} \{row + 1} で上の行の書式を写して書き直し、check --rule doubled-bottom-border で閉じの線を確かめる",
    })
  }
  out.sort_by_key(h => h.range.start.row)
  out
}
