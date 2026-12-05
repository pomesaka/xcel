///|
/// POST /api/set の本文の形。画面、CLI、サーバー（とそのテスト）が、ここの関数で作って読む。
/// 本文の JSON: {"sheet": 名前, "cells": [{"at": "B3", Entry の JSON の欄, "expect"?: Entry}], "client"?: 文字, "base"?: 版}

///|
/// 1 つのセルへの書き込み。expect があれば、今の中身が expect のときだけ書く（元に戻すが、ほかで変わったセルを上書きしないため）。
#derive(Eq, Debug)
pub(all) struct CellWrite {
  at : @core.CellRef
  entry : Entry
  expect : Entry?
}

///|
/// 本文。client が空でなければ人（画面）の書き込み。base は書き手が読んだときのブックの版。
#derive(Eq, Debug)
pub(all) struct SetBody {
  sheet : String
  cells : Array[CellWrite]
  client : String
  base : Int32?
}

///|
pub fn SetBody::to_json(self : SetBody) -> Json {
  let cells = self.cells.map(w => {
    let o : Map[String, Json] = Map([])
    o["at"] = Json::string(w.at.to_a1())
    if w.entry.to_json() is Object(e) {
      for k, v in e {
        o[k] = v
      }
    }
    if w.expect is Some(x) {
      o["expect"] = x.to_json()
    }
    Json::object(o)
  })
  let o : Map[String, Json] = Map([])
  o["sheet"] = Json::string(self.sheet)
  o["cells"] = Json::array(cells)
  if self.client != "" {
    o["client"] = Json::string(self.client)
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  Json::object(o)
}

///|
/// 本文を読む。番地と中身の形までを確かめる（式が読めるかとシートの有無は、サーバーが書くときに見る）。
pub fn parse_set_body(j : Json) -> Result[SetBody, String] {
  guard j is Object(o) else {
    return Err("本文は JSON のオブジェクトで書く")
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("sheet にシートの名前を書く")
  }
  guard o.get("cells") is Some(Array(list)) && !list.is_empty() else {
    return Err("cells に書くセルを 1 つ以上並べる")
  }
  let cells : Array[CellWrite] = []
  for item in list {
    guard item is Object(c) else {
      return Err(
        "cells の要素は {\"at\": …, \"value\" か \"formula\": …}",
      )
    }
    // 番地は Excel と同じく小文字でも受ける
    guard c.get("at") is Some(String(a1)) &&
      @core.CellRef::parse(a1.to_upper()) is Some(at) else {
      return Err("at にセルの番地（B3 など）を書く")
    }
    let body : Map[String, Json] = Map([])
    for k, v in c {
      if k != "at" && k != "expect" {
        body[k] = v
      }
    }
    let entry = match entry_of_json(Json::object(body)) {
      Ok(e) => e
      Err(m) => return Err(a1 + ": " + m)
    }
    let expect = match c.get("expect") {
      None => None
      Some(e) =>
        match entry_of_json(e) {
          Ok(e) => Some(e)
          Err(m) => return Err(a1 + ": expect: " + m)
        }
    }
    cells.push({ at, entry, expect, })
  }
  let client = match o.get("client") {
    Some(String(c)) => c
    None => ""
    Some(_) => return Err("client は文字で書く")
  }
  let base = match o.get("base") {
    None => None
    Some(Number(n, ..)) if n >= 0.0 && n == n.floor() => Some(n.to_int())
    Some(_) =>
      return Err("base は読んだときの版（0 以上の整数）")
  }
  Ok({ sheet, cells, client, base, })
}

///|
/// 書いたセル 1 つ（返事の written の要素）。
#derive(Eq, Debug)
pub(all) struct Written {
  at : @core.CellRef
  before : Entry
  after : Entry
}

///|
pub fn Written::to_json(self : Written) -> Json {
  {
    "at": Json::string(self.at.to_a1()),
    "before": self.before.to_json(),
    "after": self.after.to_json(),
  }
}

///|
/// 返事の sheet と written を読む。形の合わない要素は飛ばす。
pub fn written_of_reply(reply : Json) -> (String, Array[Written]) {
  guard reply is Object(o) &&
    o.get("sheet") is Some(String(sheet)) &&
    o.get("written") is Some(Array(list)) else {
    return ("", [])
  }
  let out = []
  for w in list {
    guard w is Object(wo) &&
      wo.get("at") is Some(String(a1)) &&
      @core.CellRef::parse(a1) is Some(at) &&
      wo.get("before") is Some(b) &&
      wo.get("after") is Some(a) &&
      entry_of_json(b) is Ok(before) &&
      entry_of_json(a) is Ok(after) else {
      continue
    }
    out.push({ at, before, after, })
  }
  (sheet, out)
}

///|
/// 書いたセルを、書く前の中身に戻す本文。書いた後の中身を expect に付けるので、
/// その後にほかで変わったセルは、サーバーが書かずに skipped で返す。
/// 元に戻した返事の written を渡すと、やり直しになる。
pub fn revert_body(
  sheet : String,
  written : Array[Written],
  client : String,
) -> SetBody {
  {
    sheet,
    cells: written.map(w => {
      at: w.at,
      entry: w.before,
      expect: Some(w.after),
    }),
    client,
    base: None,
  }
}
