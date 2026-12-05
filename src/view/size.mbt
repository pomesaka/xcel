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
/// 1 回に大きさを替えられる行か列の数。列は全部（16,384 本）が収まる。
pub let size_line_limit : Int32 = 65536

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
  guard j is Object(o) else {
    return Err("本文は JSON のオブジェクトで書く")
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("sheet にシートの名前を書く")
  }
  let count = match o.get("count") {
    None => Some(1)
    Some(_) => int_field(o, "count")
  }
  guard int_field(o, "at") is Some(at) && count is Some(count) && count >= 1 else {
    return Err(
      "at に 0 以上の整数、count に 1 以上の整数を書く",
    )
  }
  let (lines, label) = match axis {
    Rows => (@core.MAX_ROWS, "行")
    Cols => (@core.MAX_COLS, "列")
  }
  guard at.to_int64() + count.to_int64() <= lines.to_int64() else {
    return Err(
      "範囲がシートの外に出る（\{label}は \{lines} 本まで）",
    )
  }
  // 行ごとに行の情報を作るので、シート全体の行（約 100 万本）を 1 回で替えさせない
  guard count <= size_line_limit else {
    return Err(
      "\{label}は 1 回に \{size_line_limit} 本まで（\{count} 本ある）",
    )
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
  let base = match o.get("base") {
    None | Some(Null) => None
    Some(_) =>
      match int_field(o, "base") {
        Some(b) => Some(b)
        None =>
          return Err("base に読んだ版（0 以上の整数）を書く")
      }
  }
  Ok({ sheet, axis, at, count, size, base, })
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
