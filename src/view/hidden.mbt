///|
/// POST /api/rows/hidden と /api/cols/hidden の本文。
/// `{"sheet", "at": 0 から数えた行か列, "count"?: 数（既定 1）, "hidden": 真偽値, "base"?: 読んだ版}`。
/// 行か列かは口で決まる。
#derive(Eq, Debug)
pub(all) struct HiddenBody {
  sheet : String
  axis : @core.Axis
  at : Int32
  count : Int32
  hidden : Bool
  base : Int32?
}

///|
/// 隠れを受ける口の path。CLI が送る先と、サーバーが受ける口を hidden_route と対にして 1 か所で決める。
pub fn hidden_path(axis : @core.Axis) -> String {
  match axis {
    Rows => "/api/rows/hidden"
    Cols => "/api/cols/hidden"
  }
}

///|
/// path が隠れの口なら、その軸。
pub fn hidden_route(path : String) -> @core.Axis? {
  if path == hidden_path(Rows) {
    Some(Rows)
  } else if path == hidden_path(Cols) {
    Some(Cols)
  } else {
    None
  }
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
  Ok({
    sheet: span.sheet,
    axis,
    at: span.at,
    count: span.count,
    hidden,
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
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  Json::object(o)
}
