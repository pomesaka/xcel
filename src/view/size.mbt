///|
/// POST /api/rows/height と /api/cols/width の本文。
/// `{"sheet", "at": 0 から数えた行か列, "count"?: 数（既定 1）, "height" か "width": 数 | null, "base"?: 読んだ版}`。
/// null はシートの既定の大きさに戻す。行か列かは口で決まる。
#derive(Eq, Debug)
pub(all) struct SizeBody {
  sheet : String
  axis : @core.Axis
  at : Int32
  count : Int32
  size : Double?
  base : Int32?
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
/// 大きさの欄の名前（`height` か `width`）。
fn size_key(axis : @core.Axis) -> String {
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
pub fn parse_size_body(j : Json, axis : @core.Axis) -> Result[SizeBody, String] {
  let (o, span) = match parse_line_span(j, axis) {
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
  Ok({
    sheet: span.sheet,
    axis,
    at: span.at,
    count: span.count,
    size,
    base: span.base,
  })
}

///|
pub fn SizeBody::to_json(self : SizeBody) -> Json {
  let o : Map[String, Json] = {
    "sheet": Json::string(self.sheet),
    "at": Json::number(self.at.to_double()),
    "count": Json::number(self.count.to_double()),
  }
  o[size_key(self.axis)] = match self.size {
    Some(n) => Json::number(n)
    None => Json::null()
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  Json::object(o)
}
