///|
/// POST /api/rows/height と /api/cols/width の本文。形は 2 つある。
/// 1 つの範囲: `{"sheet", "at": 0 から数えた行か列, "count"?: 数（既定 1）, "height" か "width": 数 | null, "expect"?: 数 | null,
/// "fit"?: bool, "base"?: 読んだ版}`。
/// 範囲の並び: `{"sheet", "heights" か "widths": [{"at", "count"?, "height" か "width", "expect"?, "fit"?}], "base"?}`。
/// 項目の欄は 1 つの範囲の形と同じ。並びの範囲が重なるもの、空の並び、両方の形の欄を書いた本文は断る。
/// null はシートの既定の大きさに戻す。行か列かは口で決まる。
/// expect は、元に戻すときに返事の before が付ける、書いた後の大きさ。今の大きさが違う行か列は書かずに飛ばす
/// （書いた後にほかで変えた大きさを、元に戻すが上書きしないため）。省けば全部を書く。
/// fit は行の高さだけが持つ。true なら中身に合わせた高さ（@core.RowHeight::Fitted、xlsx の customHeight の無い ht）として書き、
/// expect が無ければ手で決めた高さ（Custom）の行を書かない。画面が改行に合わせて行を伸ばすときに送る。省けば手で決めた高さ。
#derive(Eq, Debug)
pub(all) struct SizeBody {
  sheet : String
  axis : @core.Axis
  /// 重ならず、1 つ以上ある
  spans : Array[SizeSpan]
  base : Int32?
}

///|
/// 本文の 1 つの範囲。
#derive(Eq, Debug)
pub(all) struct SizeSpan {
  at : Int32
  count : Int32
  size : Double?
  /// None は比べない。Some(None) は「既定の大きさ」のはず
  expect : Double??
  /// 中身に合わせた高さとして書くか。列では false
  fit : Bool
}

///|
/// 1 つの範囲の本文。
pub fn SizeBody::single(
  sheet : String,
  axis : @core.Axis,
  span : SizeSpan,
  base : Int32?,
) -> SizeBody {
  { sheet, axis, spans: [span], base, }
}

///|
/// 行の高さ（ポイント）と列の幅（文字の幅）の上限。Excel が受ける上限に合わせる。
pub fn size_limit(axis : @core.Axis) -> Double {
  match axis {
    Rows => 409.0
    Cols => 255.0
  }
}

///|
/// 大きさの欄の名前（`height` か `width`）。本文と、返事の before と skipped の項目が使う。
pub fn size_key(axis : @core.Axis) -> String {
  match axis {
    Rows => "height"
    Cols => "width"
  }
}

///|
/// 大きさを受ける口の path。CLI が送る先と、サーバーが受ける口を size_route と対にして 1 か所で決める。
pub fn size_path(axis : @core.Axis) -> String {
  match axis {
    Rows => "/api/rows/height"
    Cols => "/api/cols/width"
  }
}

///|
/// path が大きさの口なら、その軸。
pub fn size_route(path : String) -> @core.Axis? {
  if path == size_path(Rows) {
    Some(Rows)
  } else if path == size_path(Cols) {
    Some(Cols)
  } else {
    None
  }
}

///|
/// 範囲の並びの欄の名前（`heights` か `widths`）。
pub fn size_list_key(axis : @core.Axis) -> String {
  size_key(axis) + "s"
}

///|
pub fn parse_size_body(j : Json, axis : @core.Axis) -> Result[SizeBody, String] {
  let (o, sheet, base) = match parse_line_head(j) {
    Ok(r) => r
    Err(m) => return Err(m)
  }
  let list_key = size_list_key(axis)
  let spans = match o.get(list_key) {
    None =>
      match parse_size_span(o, axis) {
        Ok(s) => [s]
        Err(m) => return Err(m)
      }
    Some(Array(items)) => {
      for k in ["at", "count", size_key(axis), "expect", "fit"] {
        if o.contains(k) {
          return Err(
            "\{list_key} と \{k} を一緒に書かない（範囲ごとの欄は \{list_key} の項目に書く）",
          )
        }
      }
      if items.is_empty() {
        return Err("\{list_key} に範囲を 1 つ以上書く")
      }
      let out = []
      for it in items {
        guard it is Object(io) else {
          return Err(
            "\{list_key} の項目は JSON のオブジェクトで書く",
          )
        }
        match parse_size_span(io, axis) {
          Ok(s) => out.push(s)
          Err(m) => return Err("\{list_key} の項目: " + m)
        }
      }
      out
    }
    Some(_) => return Err("\{list_key} は範囲の配列で書く")
  }
  let sorted = spans.copy()
  sorted.sort_by_key(s => s.at)
  let mut total = 0
  for i, s in sorted {
    if i > 0 && sorted[i - 1].at + sorted[i - 1].count > s.at {
      return Err("\{list_key} の範囲が重なる（at \{s.at}）")
    }
    total += s.count
  }
  match check_line_limit(axis, total) {
    Some(m) => Err(m)
    None => Ok({ sheet, axis, spans, base, })
  }
}

///|
/// 1 つの範囲の欄（at、count、大きさ、expect、fit）を読む。
fn parse_size_span(
  o : Map[String, Json],
  axis : @core.Axis,
) -> Result[SizeSpan, String] {
  let (at, count) = match parse_line_range(o, axis) {
    Ok(r) => r
    Err(m) => return Err(m)
  }
  let key = size_key(axis)
  let limit = size_limit(axis)
  let size = match o.get(key) {
    Some(Null) => None
    Some(Number(n, ..)) if n > 0.0 && n <= limit => Some(n)
    _ =>
      return Err(
        "\{key} に 0 より大きく \{limit} 以下の数か、既定に戻す null を書く",
      )
  }
  let expect = match o.get("expect") {
    None => None
    Some(Null) => Some(None)
    Some(Number(n, ..)) => Some(Some(n))
    Some(_) => return Err("expect は書いた後の大きさ（数か null）")
  }
  let fit = match (o.get("fit"), axis) {
    (None, _) | (Some(False), _) => false
    (Some(True), Rows) if size is None =>
      return Err(
        "fit には中身に合わせた高さの数を書く（既定の高さに戻すのは fit の無い null）",
      )
    (Some(True), Rows) => true
    (Some(True), Cols) =>
      return Err(
        "fit は行の高さだけに付ける（列の幅は中身に合わせない）",
      )
    (Some(_), _) => return Err("fit は true か false")
  }
  Ok({ at, count, size, expect, fit, })
}

///|
/// 範囲が 1 つなら 1 つの範囲の形、2 つ以上なら範囲の並びの形で書く。
pub fn SizeBody::to_json(self : SizeBody) -> Json {
  let o : Map[String, Json] = { "sheet": Json::string(self.sheet) }
  match self.spans {
    [s] => s.write_into(o, self.axis)
    spans =>
      o[size_list_key(self.axis)] = Json::array(
        spans.map(s => {
          let io : Map[String, Json] = Map([])
          s.write_into(io, self.axis)
          Json::object(io)
        }),
      )
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  Json::object(o)
}

///|
fn SizeSpan::write_into(
  self : SizeSpan,
  o : Map[String, Json],
  axis : @core.Axis,
) -> Unit {
  o["at"] = Json::number(self.at.to_double())
  o["count"] = Json::number(self.count.to_double())
  o[size_key(axis)] = size_json(self.size)
  if self.expect is Some(e) {
    o["expect"] = size_json(e)
  }
  if self.fit {
    o["fit"] = Json::boolean(true)
  }
}

///|
/// 大きさの JSON。null は既定の大きさ。
pub fn size_json(s : Double?) -> Json {
  match s {
    Some(n) => Json::number(n)
    None => Json::null()
  }
}
