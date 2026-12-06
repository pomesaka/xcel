///|
/// POST /api/rows/height と /api/cols/width の本文。
/// `{"sheet", "at": 0 から数えた行か列, "count"?: 数（既定 1）, "height" か "width": 数 | null, "expect"?: 数 | null,
/// "base"?: 読んだ版}`。null はシートの既定の大きさに戻す。行か列かは口で決まる。
/// expect は、元に戻すときに返事の before が付ける、書いた後の大きさ。今の大きさが違う行か列は書かずに飛ばす
/// （書いた後にほかで変えた大きさを、元に戻すが上書きしないため）。省けば全部を書く。
/// fit は行の高さだけが持つ。true なら中身に合わせた高さ（@core.RowHeight::Fitted、xlsx の customHeight の無い ht）として書き、
/// expect が無ければ手で決めた高さ（Custom）の行を書かない。画面が改行に合わせて行を伸ばすときに送る。省けば手で決めた高さ。
#derive(Eq, Debug)
pub(all) struct SizeBody {
  sheet : String
  axis : @core.Axis
  at : Int32
  count : Int32
  size : Double?
  /// None は比べない。Some(None) は「既定の大きさ」のはず
  expect : Double??
  /// 中身に合わせた高さとして書くか。列では false
  fit : Bool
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
  Ok({
    sheet: span.sheet,
    axis,
    at: span.at,
    count: span.count,
    size,
    expect,
    fit,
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
  o[size_key(self.axis)] = size_json(self.size)
  if self.expect is Some(e) {
    o["expect"] = size_json(e)
  }
  if self.fit {
    o["fit"] = Json::boolean(true)
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  Json::object(o)
}

///|
/// 大きさの JSON。null は既定の大きさ。
pub fn size_json(s : Double?) -> Json {
  match s {
    Some(n) => Json::number(n)
    None => Json::null()
  }
}
