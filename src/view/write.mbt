///|
/// POST /api/set の本文の形。画面、CLI、サーバー（とそのテスト）が、ここの関数で作って読む。
/// 本文の JSON: {"sheet": 名前, "cells": [{"at": "B3", Entry の JSON の欄, "expect"?: Entry, "num_fmt"?: 番号, "style"?: 番号}], "client"?: 文字, "base"?: 版}

///|
/// 1 つのセルへの書き込み。expect があれば、今の中身が expect のときだけ書く（元に戻すが、ほかで変わったセルを上書きしないため）。
#derive(Eq, Debug)
pub(all) struct CellWrite {
  at : @core.CellRef
  entry : Entry
  expect : Entry?
  /// 書くときにセルの書式を変えるか。None なら今の書式のまま
  style : StyleWrite?
}

///|
/// 書き込みでセルの書式をどう変えるか。
#derive(Eq, Debug)
pub(all) enum StyleWrite {
  /// 打った形が表す表示の形式（Input の num_fmt。JSON の "num_fmt"）。今のセルの形式が標準のときだけ当てる
  Typed(Int32)
  /// 書式の番号（cellXfs の位置。JSON の "style"）へ戻す。元に戻すが、書き込みで変えた書式を戻すのに使う
  Restore(Int32)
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
    match w.style {
      Some(Typed(n)) => o["num_fmt"] = Json::number(n.to_double())
      Some(Restore(n)) => o["style"] = Json::number(n.to_double())
      None => ()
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
      if k != "at" && k != "expect" && k != "num_fmt" && k != "style" {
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
    let index = fn(key : String) -> Result[Int32?, String] {
      match c.get(key) {
        None => Ok(None)
        Some(Number(n, ..)) if n >= 0.0 && n == n.floor() && n < 65536.0 =>
          Ok(Some(n.to_int()))
        Some(_) => Err(a1 + ": " + key + " は 0 以上の整数")
      }
    }
    let style = match (index("num_fmt"), index("style")) {
      (Err(m), _) | (_, Err(m)) => return Err(m)
      (Ok(Some(_)), Ok(Some(_))) =>
        return Err(a1 + ": num_fmt と style は片方だけ書く")
      (Ok(Some(n)), _) => Some(Typed(n))
      (_, Ok(Some(n))) => Some(Restore(n))
      _ => None
    }
    cells.push({ at, entry, expect, style, })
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
  /// 書き込みでセルの書式を変えたときの、書く前の書式の番号。変えなければ None
  style_before : Int32?
}

///|
pub fn Written::to_json(self : Written) -> Json {
  let o : Map[String, Json] = {
    "at": Json::string(self.at.to_a1()),
    "before": self.before.to_json(),
    "after": self.after.to_json(),
  }
  if self.style_before is Some(s) {
    o["style_before"] = Json::number(s.to_double())
  }
  Json::object(o)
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
    let style_before = match wo.get("style_before") {
      Some(Number(n, ..)) => Some(n.to_int())
      _ => None
    }
    out.push({ at, before, after, style_before, })
  }
  (sheet, out)
}

///|
/// 書いたセルを、書く前の中身に戻す本文。書いた後の中身を expect に付けるので、
/// その後にほかで変わったセルは、サーバーが書かずに skipped で返す。
/// 書き込みで書式を変えたセルは、書く前の書式に戻す。元に戻した返事の written を渡すと、やり直しになる。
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
      style: w.style_before.map(s => StyleWrite::Restore(s)),
    }),
    client,
    base: None,
  }
}
