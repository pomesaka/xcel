///|
/// POST /api/autofilter の返事。サーバーは to_json で書き、画面は of_json で読む。
/// `{"version", "sheet", "filter": filter_to_json の形 | null, "rows": rows_json の形, "before": {"filter", "rows"},
/// "changed", "circular"}`。rows は隠れを変えた行の今の隠れ、before.rows はその行の前の隠れ。
/// filter と before.filter は JSON のまま持つ。解釈しない条件の列（kept）は、読むのにサーバーの今のフィルターが要り、
/// 画面は読まずに送り直すだけなので（undo_body）。
#derive(Eq, Debug)
pub(all) struct FilterReply {
  version : Int32
  sheet : String
  filter : Json
  /// (最初の行, 最後の行, 隠すか)。行は 0 から数える
  rows : Array[(Int32, Int32, Bool)]
  /// 前のフィルター。解釈しない条件の XML も持つ（filter_to_json の with_xml）
  before_filter : Json
  before_rows : Array[(Int32, Int32, Bool)]
  changed : Int32
  circular : Json
}

///|
pub fn FilterReply::to_json(self : FilterReply) -> Json {
  {
    "version": Json::number(self.version.to_double()),
    "sheet": Json::string(self.sheet),
    "filter": self.filter,
    "rows": rows_json(self.rows),
    "before": {
      "filter": self.before_filter,
      "rows": rows_json(self.before_rows),
    },
    "changed": Json::number(self.changed.to_double()),
    "circular": self.circular,
  }
}

///|
pub fn FilterReply::of_json(j : Json) -> Result[FilterReply, String] {
  guard j is Object(o) else {
    return Err("返事がオブジェクトでない")
  }
  guard o.get("filter") is Some(filter) else { return Err("filter が無い") }
  guard o.get("before") is Some(Object(b)) &&
    b.get("filter") is Some(before_filter) else {
    return Err("before.filter が無い")
  }
  guard o.get("circular") is Some(circular) else {
    return Err("circular が無い")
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
  let rows = match o.get("rows").map(rows_of_json) {
    Some(Ok(r)) => r
    Some(Err(m)) => return Err(m)
    None => return Err("rows が無い")
  }
  let before_rows = match b.get("rows").map(rows_of_json) {
    Some(Ok(r)) => r
    Some(Err(m)) => return Err("before: " + m)
    None => return Err("before.rows が無い")
  }
  Ok({
    version,
    sheet,
    filter,
    rows,
    before_filter,
    before_rows,
    changed,
    circular,
  })
}

///|
/// 何も変えなかった返事か（条件も行の隠れも同じ）。元に戻す歩を積まない。
pub fn FilterReply::unchanged(self : FilterReply) -> Bool {
  self.rows.is_empty() && self.filter == self.before_filter
}

///|
/// 元に戻す本文（POST /api/autofilter の形）。前のフィルターと、前の行の隠れを置く。
pub fn FilterReply::undo_body(self : FilterReply) -> Json {
  {
    "sheet": Json::string(self.sheet),
    "filter": self.before_filter,
    "rows": rows_json(self.before_rows),
  }
}
