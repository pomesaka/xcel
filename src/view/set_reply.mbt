///|
/// 表の見出しを書いて変わった列の名前。POST /api/set の返事と event: change の renamed の 1 件。
#derive(Eq, Debug)
pub(all) struct TableRename {
  sheet : String
  table : String
  /// 表の範囲。打っているセルがこの中なら、名前を省いた参照（[@列]）もこの表を指す
  range : @core.Range
  from : String
  to : String
}

///|
pub fn TableRename::to_json(self : TableRename) -> Json {
  {
    "sheet": Json::string(self.sheet),
    "table": Json::string(self.table),
    "range": Json::string(self.range.to_a1()),
    "from": Json::string(self.from),
    "to": Json::string(self.to),
  }
}

///|
pub fn TableRename::of_json(j : Json) -> Result[TableRename, String] {
  guard j is Object(o) &&
    o.get("sheet") is Some(String(sheet)) &&
    o.get("table") is Some(String(table)) &&
    o.get("range") is Some(String(r)) &&
    @core.Range::parse(r) is Some(range) &&
    o.get("from") is Some(String(from)) &&
    o.get("to") is Some(String(to)) else {
    return Err("renamed の項目を読めない")
  }
  Ok({ sheet, table, range, from, to, })
}

///|
/// POST /api/set の返事（event: change の値の書き込みの data も同じ形）。サーバーは to_json で書き、画面は of_json で読む。
/// `{"version", "sheet", "written", "skipped", "cells": [{"at", "text"}], "circular", "renamed"?}`
#derive(Eq, Debug)
pub(all) struct SetReply {
  version : Int32
  sheet : String
  written : Array[Written]
  skipped : Array[CellSkip]
  /// 書いて値の変わったセル（書いたセルと再計算で変わった下流）と、その表示の文字。行、列の順
  cells : Array[(@core.CellRef, String)]
  /// circular_json の形
  circular : Json
  renamed : Array[TableRename]
}

///|
pub fn SetReply::to_json(self : SetReply) -> Json {
  let o : Map[String, Json] = {
    "version": Json::number(self.version.to_double()),
    "sheet": Json::string(self.sheet),
    "written": Json::array(self.written.map(w => w.to_json())),
    "skipped": Json::array(self.skipped.map(k => k.to_json())),
    "cells": Json::array(
      self.cells.map(c => {
        "at": Json::string(c.0.to_a1()),
        "text": Json::string(c.1),
      }),
    ),
    "circular": self.circular,
  }
  if !self.renamed.is_empty() {
    o["renamed"] = Json::array(self.renamed.map(r => r.to_json()))
  }
  Json::object(o)
}

///|
/// 欄の並び key を each で読む。欄が無ければ空。
fn[T] list_of(
  o : Map[String, Json],
  key : String,
  each : (Json) -> Result[T, String],
) -> Result[Array[T], String] {
  match o.get(key) {
    None => Ok([])
    Some(Array(list)) => {
      let out : Array[T] = []
      for j in list {
        match each(j) {
          Ok(x) => out.push(x)
          Err(m) => return Err(m)
        }
      }
      Ok(out)
    }
    Some(_) => Err("\{key} が並びでない")
  }
}

///|
pub fn SetReply::of_json(j : Json) -> Result[SetReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  guard o.get("version") is Some(Number(v, ..)) else {
    return Err("version が無い")
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("sheet が無い")
  }
  // to_json は必ず書くので、無ければ版の食い違い
  guard o.get("circular") is Some(circular) else {
    return Err("circular が無い")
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
  let written = match list_of(o, "written", Written::of_json) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let skipped = match list_of(o, "skipped", CellSkip::of_json) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let cells = match list_of(o, "cells", cell) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  let renamed = match list_of(o, "renamed", TableRename::of_json) {
    Ok(l) => l
    Err(m) => return Err(m)
  }
  Ok({ version: v.to_int(), sheet, written, skipped, cells, circular, renamed, })
}
