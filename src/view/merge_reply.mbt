///|
/// 結合か解除で変えたもの。
#derive(Eq, Debug)
pub(all) enum MergeChange {
  /// 結合した範囲
  Merged(@core.Range)
  /// 解除した結合（範囲に掛かる結合が無ければ空）
  Removed(Array[@core.Range])
}

///|
/// 結合か解除か。
pub fn MergeChange::op(self : MergeChange) -> MergeOp {
  match self {
    Merged(_) => Merge
    Removed(_) => Unmerge
  }
}

///|
/// POST /api/merge と /api/unmerge の返事。サーバーは to_json で書き、画面は of_json で読む。
/// 結合は `{"version", "sheet", "merged": "B2:D4", "changed"}`、解除は `{"version", "sheet", "removed": ["B2:D4", ...], "changed"}`。
/// changed は計算し直して値の変わったセルの数。
#derive(Eq, Debug)
pub(all) struct MergeReply {
  version : Int32
  sheet : String
  change : MergeChange
  changed : Int32
}

///|
pub fn MergeReply::to_json(self : MergeReply) -> Json {
  let o : Map[String, Json] = {
    "version": Json::number(self.version.to_double()),
    "sheet": Json::string(self.sheet),
    "changed": Json::number(self.changed.to_double()),
  }
  match self.change {
    Merged(r) => o["merged"] = Json::string(r.to_a1())
    Removed(list) =>
      o["removed"] = Json::array(list.map(r => Json::string(r.to_a1())))
  }
  Json::object(o)
}

///|
pub fn MergeReply::of_json(j : Json) -> Result[MergeReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  let range = (r : Json) => {
    match r {
      String(a) if @core.Range::parse(a) is Some(r) => Ok(r)
      _ => Err("結合の範囲を読めない")
    }
  }
  let change = match (o.get("merged"), o.get("removed")) {
    (Some(m), None) =>
      match range(m) {
        Ok(r) => MergeChange::Merged(r)
        Err(e) => return Err(e)
      }
    (None, Some(_)) =>
      match list_of(o, "removed", range) {
        Ok(l) => MergeChange::Removed(l)
        Err(e) => return Err(e)
      }
    _ => return Err("merged か removed のどちらか 1 つが無い")
  }
  let version = match reply_int(o, "version") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  let sheet = match reply_text(o, "sheet") {
    Ok(s) => s
    Err(m) => return Err(m)
  }
  let changed = match reply_int(o, "changed") {
    Ok(v) => v
    Err(m) => return Err(m)
  }
  Ok({ version, sheet, change, changed, })
}
