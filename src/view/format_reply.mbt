///|
/// 書式を替えた 1 つのセル。before と after は書式の番号（cellXfs の位置）。
#derive(Eq, Debug)
pub(all) struct Restyle {
  at : @core.CellRef
  before : Int32
  after : Int32
}

///|
/// POST /api/format の返事。サーバーは to_json で書き、画面は of_json で読む。
/// `{"version", "sheet", "range"?, "formatted": [{"at", "style_before", "style_after"}], "skipped": [StyleSkip],
/// "cells": [{"at", "text"}]}`。range は範囲に当てた本文（Apply）だけに付ける。cells は表示の文字が変わったセルの今の文字。
#derive(Eq, Debug)
pub(all) struct FormatReply {
  version : Int32
  sheet : String
  range : @core.Range?
  formatted : Array[Restyle]
  skipped : Array[StyleSkip]
  cells : Array[(@core.CellRef, String)]
}

///|
pub fn FormatReply::to_json(self : FormatReply) -> Json {
  let o : Map[String, Json] = {
    "version": Json::number(self.version.to_double()),
    "sheet": Json::string(self.sheet),
    "formatted": Json::array(
      self.formatted.map(r => {
        "at": Json::string(r.at.to_a1()),
        "style_before": Json::number(r.before.to_double()),
        "style_after": Json::number(r.after.to_double()),
      }),
    ),
    "skipped": Json::array(self.skipped.map(k => k.to_json())),
    "cells": Json::array(
      self.cells.map(c => {
        "at": Json::string(c.0.to_a1()),
        "text": Json::string(c.1),
      }),
    ),
  }
  if self.range is Some(r) {
    o["range"] = Json::string(r.to_a1())
  }
  Json::object(o)
}

///|
pub fn FormatReply::of_json(j : Json) -> Result[FormatReply, String] {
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
  let range = match o.get("range") {
    None => None
    Some(String(a)) if @core.Range::parse(a) is Some(r) => Some(r)
    Some(_) => return Err("range が範囲でない")
  }
  let restyle = (f : Json) => {
    match f {
      Object(
        {
          "at": String(a),
          "style_before": Number(b, ..),
          "style_after": Number(af, ..),
          ..
        },
      ) if @core.CellRef::parse(a) is Some(at) =>
        Ok({ at, before: b.to_int(), after: af.to_int(), })
      _ => Err("formatted の項目を読めない")
    }
  }
  let formatted = match list_of(o, "formatted", restyle) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let skipped = match list_of(o, "skipped", StyleSkip::of_json) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let cell = (c : Json) => {
    match c {
      Object({ "at": String(a), "text": String(t), .. }) if @core.CellRef::parse(
          a,
        )
        is Some(at) => Ok((at, t))
      _ => Err("cells の項目を読めない")
    }
  }
  let cells = match list_of(o, "cells", cell) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  Ok({ version, sheet, range, formatted, skipped, cells, })
}
