///|
/// POST /api/rows/hidden と /api/cols/hidden の本文。
/// `{"sheet", "at": 0 から数えた行か列, "count"?: 数（既定 1）, "hidden": 真偽値, "expect"?: 真偽値, "base"?: 読んだ版}`。
/// 行か列かは口で決まる。expect は、元に戻すときに返事の before が付ける、書いた後の隠れ。今の隠れが違う行か列は
/// 書かずに飛ばす（大きさの expect と同じ）。省けば全部を書く。
#derive(Eq, Debug)
pub(all) struct HiddenBody {
  sheet : String
  axis : @core.Axis
  at : Int32
  count : Int32
  hidden : Bool
  expect : Bool?
  base : Int32?
}

///|
pub fn parse_hidden_body(
  j : Json,
  axis : @core.Axis,
) -> Result[HiddenBody, String] {
  let (o, span) = match parse_line_span(j, axis) {
    Ok(r) => r
    Err(m) => return Err(m)
  }
  let hidden = match o.get("hidden") {
    Some(True) => true
    Some(False) => false
    _ =>
      return Err("hidden に true（隠す）か false（見せる）を書く")
  }
  let expect = match o.get("expect") {
    None => None
    Some(True) => Some(true)
    Some(False) => Some(false)
    Some(_) => return Err("expect は書いた後の隠れ（真偽値）")
  }
  Ok({
    sheet: span.sheet,
    axis,
    at: span.at,
    count: span.count,
    hidden,
    expect,
    base: span.base,
  })
}

///|
pub fn HiddenBody::to_json(self : HiddenBody) -> Json {
  let o : Map[String, Json] = {
    "sheet": Json::string(self.sheet),
    "at": Json::number(self.at.to_double()),
    "count": Json::number(self.count.to_double()),
    "hidden": Json::boolean(self.hidden),
  }
  if self.expect is Some(e) {
    o["expect"] = Json::boolean(e)
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  Json::object(o)
}

///|
/// シートの隠れた行か列を、続く範囲ごとの名前（行は`"5:9"`、`"12"`、列は`"B:D"`、`"F"`。1 から数える行と列の名前）にする。
/// within を渡せば、その範囲に掛かる行か列だけ（範囲で切る）。`xcel read` の hidden_rows と hidden_cols。
pub fn hidden_lines(
  sheet : @core.Sheet,
  axis : @core.Axis,
  within? : @core.Range,
) -> Array[String] {
  span_names(hidden_spans(sheet, axis, within?, by_hand=false), axis)
}

///|
/// シートの隠れた行か列の、続く範囲（最初と最後、0 から数える）。within を渡せばその範囲で切る。by_hand が真なら、条件の
/// あるオートフィルターで隠れた行（@core.Sheet::filtered_row）を除く（xcel check の hidden-lines の「手で隠した」）。
fn hidden_spans(
  sheet : @core.Sheet,
  axis : @core.Axis,
  within? : @core.Range,
  by_hand~ : Bool,
) -> Array[(Int32, Int32)] {
  let spans : Array[(Int32, Int32)] = match axis {
    Rows =>
      sheet
      .rows_with_info()
      .filter(p => p.1.hidden && !(by_hand && sheet.filtered_row(p.0)))
      .map(p => (p.0, p.0))
    Cols => sheet.columns().filter(c => c.hidden).map(c => (c.min, c.max))
  }
  let (lo, hi) = match (within, axis) {
    (Some(r), Rows) => (r.start.row, r.end.row)
    (Some(r), Cols) => (r.start.col, r.end.col)
    (None, Rows) => (0, @core.MAX_ROWS - 1)
    (None, Cols) => (0, @core.MAX_COLS - 1)
  }
  // 続く範囲をまとめる（行は 1 本ずつ並ぶ）
  let merged : Array[(Int32, Int32)] = []
  for s in spans {
    let first = @cmp.maximum(s.0, lo)
    let last = @cmp.minimum(s.1, hi)
    if first > last {
      continue
    }
    match merged.last() {
      Some((a, b)) if b + 1 == first => merged[merged.length() - 1] = (a, last)
      _ => merged.push((first, last))
    }
  }
  merged
}

///|
/// 続く範囲の名前。行は 1 から数えた番号、列は文字。
fn span_names(
  spans : Array[(Int32, Int32)],
  axis : @core.Axis,
) -> Array[String] {
  let name = (i : Int32) => {
    match axis {
      Rows => (i + 1).to_string()
      Cols => @core.col_to_letters(i)
    }
  }
  spans.map(m => {
    if m.0 == m.1 {
      name(m.0)
    } else {
      "\{name(m.0)}:\{name(m.1)}"
    }
  })
}
