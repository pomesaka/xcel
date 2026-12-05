///|
/// 結合か解除か。口で決まる。
#derive(Eq, Debug)
pub(all) enum MergeOp {
  /// 範囲を 1 つの結合にする
  Merge
  /// 範囲に掛かる結合を全部外す
  Unmerge
}

///|
/// POST /api/merge と /api/unmerge の本文。`{"sheet", "range": "B2:D4", "base"?: 読んだ版}`。結合か解除かは口で決まる。
#derive(Eq, Debug)
pub(all) struct MergeBody {
  sheet : String
  range : @core.Range
  base : Int32?
}

///|
/// 口の path。CLI が送る先と、サーバーが受ける口を merge_route と対にして 1 か所で決める。
pub fn merge_path(op : MergeOp) -> String {
  match op {
    Merge => "/api/merge"
    Unmerge => "/api/unmerge"
  }
}

///|
/// path が結合の口なら、その操作。
pub fn merge_route(path : String) -> MergeOp? {
  if path == merge_path(Merge) {
    Some(Merge)
  } else if path == merge_path(Unmerge) {
    Some(Unmerge)
  } else {
    None
  }
}

///|
/// 返事と SSE に書く操作の名前。
pub fn merge_op_name(op : MergeOp) -> String {
  match op {
    Merge => "merge"
    Unmerge => "unmerge"
  }
}

///|
pub fn parse_merge_body(j : Json, op : MergeOp) -> Result[MergeBody, String] {
  guard j is Object(o) else {
    return Err("本文は JSON のオブジェクトで書く")
  }
  guard o.get("sheet") is Some(String(sheet)) else {
    return Err("sheet にシートの名前を書く")
  }
  guard o.get("range") is Some(String(r)) &&
    @core.Range::parse(r) is Some(range) else {
    return Err("range に範囲（B2:D4）を書く")
  }
  // 1 セルの結合は表示に影響せず、Excel も作らない
  if op is Merge && range.start == range.end {
    return Err("結合する range は 2 セル以上にする")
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
  Ok({ sheet, range, base, })
}

///|
pub fn MergeBody::to_json(self : MergeBody) -> Json {
  let o : Map[String, Json] = {
    "sheet": Json::string(self.sheet),
    "range": Json::string(self.range.to_a1()),
  }
  if self.base is Some(b) {
    o["base"] = Json::number(b.to_double())
  }
  Json::object(o)
}
