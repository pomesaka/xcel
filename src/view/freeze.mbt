///|
/// POST /api/freeze の本文。`{"sheet", "freeze": {"rows", "cols"} | null, "expect"?: {"rows", "cols"} | null, "base"?}`。
/// freeze は上から何行、左から何列を固定するか（Excel の ySplit と xSplit と同じ数）で、null は外す。
/// expect は読んだときの固定で、今と違えばサーバーが断る。
#derive(Eq, Debug)
pub(all) struct FreezeBody {
  sheet : String
  freeze : @core.Freeze?
  /// None は比べない。Some(None) は「固定が無い」のはず
  expect : @core.Freeze??
  base : Int32?
}

///|
/// 固定の JSON。`{"rows", "cols"}` か null。
pub fn freeze_json(f : @core.Freeze?) -> Json {
  match f {
    Some(f) =>
      {
        "rows": Json::number(f.rows.to_double()),
        "cols": Json::number(f.cols.to_double()),
      }
    None => Json::null()
  }
}

///|
/// freeze_json の形を読む。rows と cols は 0 以上の整数で、両方 0 は断る（外すなら null）。
pub fn freeze_of_json(j : Json) -> Result[@core.Freeze?, String] {
  match j {
    Null => Ok(None)
    Object(o) =>
      match (int_field(o, "rows"), int_field(o, "cols")) {
        (Some(0), Some(0)) =>
          Err(
            "rows と cols が両方 0。固定を外すなら null を書く",
          )
        (Some(rows), Some(cols)) => Ok(Some({ rows, cols, }))
        _ => Err("rows と cols に 0 以上の整数を書く")
      }
    _ => Err("{\"rows\", \"cols\"} か null（外す）を書く")
  }
}

///|
pub fn parse_freeze_body(j : Json) -> Result[FreezeBody, String] {
  guard j is Object(o) else {
    return Err("本文は JSON のオブジェクトで書く")
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("sheet にシートの名前を書く")
  }
  guard o.get("freeze") is Some(fj) else {
    return Err("freeze に {\"rows\", \"cols\"} か null（外す）を書く")
  }
  let freeze = match freeze_of_json(fj) {
    Ok(f) => f
    Err(m) => return Err("freeze: " + m)
  }
  let expect = match o.get("expect") {
    None => None
    Some(ej) =>
      match freeze_of_json(ej) {
        Ok(f) => Some(f)
        Err(m) => return Err("expect: " + m)
      }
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
  Ok({ sheet, freeze, expect, base, })
}

///|
/// 本文の JSON。CLI が送る形。
pub fn FreezeBody::to_json(self : FreezeBody) -> Json {
  let o : Map[String, Json] = {
    "sheet": Json::string(self.sheet),
    "freeze": freeze_json(self.freeze),
  }
  if self.expect is Some(e) {
    o["expect"] = freeze_json(e)
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  Json::object(o)
}

///|
/// POST /api/freeze の返事。サーバーは to_json で書き、画面は of_json で読む。
/// `{"version", "sheet", "freeze", "before", "undo"}`。freeze と before は freeze_json の形。
/// undo は同じ口へ送ると前の固定に戻る本文（undo_body）。
#derive(Eq, Debug)
pub(all) struct FreezeReply {
  version : Int32
  sheet : String
  freeze : @core.Freeze?
  before : @core.Freeze?
}

///|
/// 元に戻す本文。前の固定を置き、今の固定を expect にする（戻すまでにほかで変わっていれば断らせる）。
pub fn FreezeReply::undo_body(self : FreezeReply) -> FreezeBody {
  {
    sheet: self.sheet,
    freeze: self.before,
    expect: Some(self.freeze),
    base: None,
  }
}

///|
pub fn FreezeReply::to_json(self : FreezeReply) -> Json {
  {
    "version": Json::number(self.version.to_double()),
    "sheet": Json::string(self.sheet),
    "freeze": freeze_json(self.freeze),
    "before": freeze_json(self.before),
    "undo": self.undo_body().to_json(),
  }
}

///|
pub fn FreezeReply::of_json(j : Json) -> Result[FreezeReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  let version = match reply_int(o, "version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let sheet = match reply_text(o, "sheet") {
    Ok(s) => s
    Err(m) => return Err(m)
  }
  let freeze = match o.get("freeze").map(freeze_of_json) {
    Some(Ok(f)) => f
    Some(Err(m)) => return Err("freeze: " + m)
    None => return Err("freeze が無い")
  }
  let before = match o.get("before").map(freeze_of_json) {
    Some(Ok(f)) => f
    Some(Err(m)) => return Err("before: " + m)
    None => return Err("before が無い")
  }
  Ok({ version, sheet, freeze, before, })
}
