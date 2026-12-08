///|
/// 書き込みの返事の skipped（書かなかったセル）。サーバーは to_json か fields で書き、画面は *_of_reply で読む。
/// 値の書き込み（POST /api/set と event: change）は CellSkip、書式（POST /api/format）は StyleSkip。同じ "skipped" でも、
/// now の中身（セルの中身か書式の番号）が口で違うので型を分ける。
/// 移動と並べ替えの restored.skipped は、CellSkip の欄に sheet を足した項目と、シートや部品の項目が混ざるので、
/// まだ型で読まない（FIXME: 書き込みの返事の型を作る段で、sheet と部品の項目を持つ型にする）。

///|
/// 値の書き込みでセルを書かなかった理由。JSON の why は Changed と StyleChanged が "changed"、Merged が "merged"、
/// InArray が "array"、Rejected が "invalid"。
#derive(Eq, Debug)
pub(all) enum SkipReason {
  /// 本文の expect と今の中身が違う（読んだ後にほかが書いた）
  Changed
  /// 元に戻す書式の style_expect と今の書式が違う。style_now は今の書式の番号
  StyleChanged(style_now~ : Int32)
  /// 結合の左上でないセルに、空でない値か式を書こうとした。merge は結合の範囲
  Merged(merge~ : @core.Range)
  /// 配列数式の範囲のセル。owner は配列数式を持つ左上のセル
  InArray(owner~ : @core.CellRef)
  /// 書式の番号か表示の形式が使えない、か、モデルが断った。message はその理由
  Rejected(message~ : String)
}

///|
/// 値の書き込み（POST /api/set、event: change）で書かなかったセル。now はそのセルの、人から見た今の中身。
/// `{"at", "why", "now", "style_now"?, "merge"?, "owner"?, "message"?}`
#derive(Eq, Debug)
pub(all) struct CellSkip {
  at : @core.CellRef
  now : Entry
  why : SkipReason
}

///|
/// JSON の欄。移動と並べ替えの restored は、ここに sheet を足して書く。
pub fn CellSkip::fields(self : CellSkip) -> Map[String, Json] {
  let why = match self.why {
    Changed | StyleChanged(..) => "changed"
    Merged(..) => "merged"
    InArray(..) => "array"
    Rejected(..) => "invalid"
  }
  let o : Map[String, Json] = {
    "at": Json::string(self.at.to_a1()),
    "why": Json::string(why),
    "now": self.now.to_json(),
  }
  match self.why {
    Changed => ()
    StyleChanged(style_now~) =>
      o["style_now"] = Json::number(style_now.to_double())
    Merged(merge~) => o["merge"] = Json::string(merge.to_a1())
    InArray(owner~) => o["owner"] = Json::string(owner.to_a1())
    Rejected(message~) => o["message"] = Json::string(message)
  }
  o
}

///|
pub fn CellSkip::to_json(self : CellSkip) -> Json {
  Json::object(self.fields())
}

///|
pub fn CellSkip::of_json(j : Json) -> Result[CellSkip, String] {
  guard j is Object(o) else {
    return Err("skipped の項目がオブジェクトでない")
  }
  guard o.get("at") is Some(String(a)) && @core.CellRef::parse(a) is Some(at) else {
    return Err("skipped の at が番地でない")
  }
  let now = match o.get("now") {
    Some(n) =>
      match entry_of_json(n) {
        Ok(e) => e
        Err(m) => return Err("skipped の now: " + m)
      }
    None => return Err("skipped に now が無い")
  }
  let why = match (o.get("why"), o.get("style_now")) {
    (Some(String("changed")), None) => SkipReason::Changed
    (Some(String("changed")), Some(Number(n, ..))) =>
      StyleChanged(style_now=n.to_int())
    (Some(String("changed")), Some(_)) =>
      return Err("skipped の style_now が書式の番号でない")
    (Some(String("merged")), _) =>
      match o.get("merge") {
        Some(String(m)) if @core.Range::parse(m) is Some(merge) =>
          Merged(merge~)
        _ => return Err("skipped の merge が範囲でない")
      }
    (Some(String("array")), _) =>
      match o.get("owner") {
        Some(String(w)) if @core.CellRef::parse(w) is Some(owner) =>
          InArray(owner~)
        _ => return Err("skipped の owner が番地でない")
      }
    (Some(String("invalid")), _) =>
      match o.get("message") {
        Some(String(message)) => Rejected(message~)
        _ => return Err("skipped の message が無い")
      }
    _ => return Err("skipped の why を読めない")
  }
  Ok({ at, now, why, })
}

///|
/// 書式の書き込みで、元に戻す書式の expect と今の書式が違って書かなかったセル。style_now は今の書式の番号。
/// `{"at", "why": "changed", "now": 書式の番号}`
#derive(Eq, Debug)
pub(all) struct StyleSkip {
  at : @core.CellRef
  style_now : Int32
}

///|
pub fn StyleSkip::to_json(self : StyleSkip) -> Json {
  {
    "at": Json::string(self.at.to_a1()),
    "why": "changed",
    "now": Json::number(self.style_now.to_double()),
  }
}

///|
pub fn StyleSkip::of_json(j : Json) -> Result[StyleSkip, String] {
  guard j is Object(o) &&
    o.get("at") is Some(String(a)) &&
    @core.CellRef::parse(a) is Some(at) &&
    o.get("why") is Some(String("changed")) &&
    o.get("now") is Some(Number(n, ..)) else {
    return Err("書式の skipped の項目を読めない")
  }
  Ok({ at, style_now: n.to_int(), })
}

///|
/// 返事の skipped を each で読む。欄が無ければ空、返事がオブジェクトでないか、並びでないか、読めない項目があれば Err。
fn[T] skips_of_reply(
  reply : Json,
  each : (Json) -> Result[T, String],
) -> Result[Array[T], String] {
  match reply {
    Object(o) =>
      match o.get("skipped") {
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
        Some(_) => Err("skipped が並びでない")
      }
    _ => Err("返事がオブジェクトでない")
  }
}

///|
/// 値の書き込みの返事（POST /api/set、event: change）の skipped。
pub fn cell_skips_of_reply(reply : Json) -> Result[Array[CellSkip], String] {
  skips_of_reply(reply, CellSkip::of_json)
}

///|
/// 書式の書き込みの返事（POST /api/format）の skipped。
pub fn style_skips_of_reply(reply : Json) -> Result[Array[StyleSkip], String] {
  skips_of_reply(reply, StyleSkip::of_json)
}
